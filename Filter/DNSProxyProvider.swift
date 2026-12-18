import FocusCore
import Foundation
import Network
import NetworkExtension
import os

/// システムの名前解決を中継し、集中中はブロック対象の名前に NXDOMAIN を返す DNS プロキシです。
///
/// 通信フィルタだけでは、すでに張られた接続の流用（HTTP/2 の接続共有など）や、
/// SNI が暗号化される ECH を防ぎきれません。名前解決の段階で止めると、そもそも接続が始まりません。
///
/// 判定は ``DNSFilter``（FocusCore、テスト済み）に任せます。UDP の問い合わせだけを判定し、
/// TCP の問い合わせ（大きな応答の再問い合わせなど）は判定せずにそのまま中継します。
final class DNSProxyProvider: NEDNSProxyProvider, NEAppProxyUDPFlowHandling, @unchecked Sendable {
    private let logger = Logger(subsystem: FocusCore.filterExtensionBundleIdentifier, category: "dns-proxy")

    override func startProxy(options: [String: Any]? = nil, completionHandler: @escaping (Error?) -> Void) {
        logger.info("DNS プロキシを開始しました")
        completionHandler(nil)
    }

    override func stopProxy(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        logger.info("DNS プロキシを停止しました（理由: \(reason.rawValue, privacy: .public)）")
        completionHandler()
    }

    func handleNewUDPFlow(_ flow: NEAppProxyUDPFlow, initialRemoteFlowEndpoint remoteEndpoint: NWEndpoint) -> Bool {
        UDPDNSRelay(flow: flow, logger: logger).start()
        return true
    }

    override func handleNewFlow(_ flow: NEAppProxyFlow) -> Bool {
        guard let tcpFlow = flow as? NEAppProxyTCPFlow else { return false }
        TCPRelay(flow: tcpFlow, logger: logger).start()
        return true
    }
}

// MARK: - UDP

/// UDP の DNS 問い合わせを 1 つずつ判定し、応答を返すか本来の DNS サーバーへ転送します。
///
/// 中継のあいだはクロージャがこのオブジェクトを保持し、通信が終わると解放されます。
private final class UDPDNSRelay: @unchecked Sendable {
    private static let upstreamTimeout: DispatchTimeInterval = .seconds(5)

    private let flow: NEAppProxyUDPFlow
    private let logger: Logger
    private let queue = DispatchQueue(label: "io.github.shinyaazuma.focusmode.dns.udp")

    init(flow: NEAppProxyUDPFlow, logger: Logger) {
        self.flow = flow
        self.logger = logger
    }

    func start() {
        flow.open(withLocalFlowEndpoint: nil) { error in
            if let error {
                self.logger.error("UDP の DNS フローを開けません: \(error.localizedDescription, privacy: .public)")
                return
            }
            self.readNext()
        }
    }

    private func readNext() {
        flow.readDatagrams { datagrams, error in
            guard error == nil, let datagrams, !datagrams.isEmpty else {
                self.close()
                return
            }
            for (data, endpoint) in datagrams {
                self.handle(data, from: endpoint)
            }
            self.readNext()
        }
    }

    private func handle(_ query: Data, from endpoint: NWEndpoint) {
        switch DNSFilter.decision(forQuery: query, policy: SharedPolicy.current, at: Date()) {
        case let .respond(response):
            logger.debug("DNS で名前解決を止めました")
            write(Data(response), as: endpoint)
        case .forward:
            forward(query, to: endpoint)
        }
    }

    /// 問い合わせを本来の DNS サーバーへ送り、最初の応答をアプリに返します。
    private func forward(_ query: Data, to endpoint: NWEndpoint) {
        let connection = NWConnection(to: endpoint, using: .udp)
        connection.start(queue: queue)
        connection.send(content: query, completion: .contentProcessed { [logger] error in
            if let error {
                logger.error("DNS の問い合わせを転送できません: \(error.localizedDescription, privacy: .public)")
                connection.cancel()
            }
        })
        connection.receiveMessage { content, _, _, _ in
            if let content {
                self.write(content, as: endpoint)
            }
            connection.cancel()
        }
        queue.asyncAfter(deadline: .now() + Self.upstreamTimeout) {
            connection.cancel()
        }
    }

    private func write(_ datagram: Data, as endpoint: NWEndpoint) {
        flow.writeDatagrams([(datagram, endpoint)]) { [logger] error in
            if let error {
                logger.error("DNS の応答を返せません: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func close() {
        flow.closeReadWithError(nil)
        flow.closeWriteWithError(nil)
    }
}

// MARK: - TCP

/// TCP の DNS 通信を、判定せずにそのまま本来の DNS サーバーへ中継します。
private final class TCPRelay: @unchecked Sendable {
    private static let maxReadLength = 64 * 1024

    private let flow: NEAppProxyTCPFlow
    private let logger: Logger
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "io.github.shinyaazuma.focusmode.dns.tcp")

    init(flow: NEAppProxyTCPFlow, logger: Logger) {
        self.flow = flow
        self.logger = logger
        connection = NWConnection(to: flow.remoteFlowEndpoint, using: .tcp)
    }

    func start() {
        flow.open(withLocalFlowEndpoint: nil) { error in
            if let error {
                self.logger.error("TCP の DNS フローを開けません: \(error.localizedDescription, privacy: .public)")
                return
            }
            self.connection.start(queue: self.queue)
            self.pumpFlowToConnection()
            self.pumpConnectionToFlow()
        }
    }

    /// アプリ → DNS サーバー
    private func pumpFlowToConnection() {
        flow.readData { data, error in
            guard error == nil, let data, !data.isEmpty else {
                self.connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .idempotent)
                return
            }
            self.connection.send(content: data, completion: .contentProcessed { error in
                if error == nil {
                    self.pumpFlowToConnection()
                } else {
                    self.finish()
                }
            })
        }
    }

    /// DNS サーバー → アプリ
    private func pumpConnectionToFlow() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: Self.maxReadLength) { data, _, isComplete, error in
            guard let data, !data.isEmpty else {
                if isComplete || error != nil {
                    self.finish()
                } else {
                    self.pumpConnectionToFlow()
                }
                return
            }
            self.flow.write(data) { writeError in
                if writeError != nil || isComplete || error != nil {
                    self.finish()
                } else {
                    self.pumpConnectionToFlow()
                }
            }
        }
    }

    private func finish() {
        connection.cancel()
        flow.closeReadWithError(nil)
        flow.closeWriteWithError(nil)
    }
}
