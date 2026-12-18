import FocusCore
import Foundation
import Network
import NetworkExtension
import os

/// Mac 全体の通信を判定する通信フィルタです。
///
/// 判定そのものは ``FilterPolicy``（FocusCore、テスト済み）に任せ、ここでは
/// NetworkExtension の型との変換と、設定の読み込みだけを行います。
///
/// 可変の状態は、ロックで守る `policy` と、開始・停止のときだけ触る `configurationObservation` のみです。
final class FilterDataProvider: NEFilterDataProvider, @unchecked Sendable {
    private let logger = Logger(subsystem: FocusCore.filterExtensionBundleIdentifier, category: "filter")
    /// 通信ごとの判定は任意のスレッドから呼ばれるため、ロックで守る
    private let policy = OSAllocatedUnfairLock<FilterPolicy?>(initialState: nil)
    private var configurationObservation: NSKeyValueObservation?

    // MARK: - 開始・停止

    override func startFilter(completionHandler: @escaping (Error?) -> Void) {
        reloadPolicy()
        // アプリが設定を保存するたびに filterConfiguration が更新される
        configurationObservation = observe(\.filterConfiguration, options: [.new]) { [weak self] _, _ in
            self?.reloadPolicy()
        }

        // すべての通信を handleNewFlow で判定する
        let settings = NEFilterSettings(rules: [], defaultAction: .filterData)
        nonisolated(unsafe) let completionHandler = completionHandler
        apply(settings) { [logger] error in
            if let error {
                logger.error("フィルタ設定の適用に失敗しました: \(error.localizedDescription, privacy: .public)")
            } else {
                logger.info("フィルタを開始しました")
            }
            completionHandler(error)
        }
    }

    override func stopFilter(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        configurationObservation = nil
        logger.info("フィルタを停止しました（理由: \(reason.rawValue, privacy: .public)）")
        completionHandler()
    }

    // MARK: - 通信の判定

    override func handleNewFlow(_ flow: NEFilterFlow) -> NEFilterNewFlowVerdict {
        guard let socketFlow = flow as? NEFilterSocketFlow, let policy = currentPolicy() else {
            return .allow()
        }

        let description = FlowDescription(
            hostname: socketFlow.remoteHostname,
            transport: Self.transport(of: socketFlow),
            remotePort: Self.remotePort(of: socketFlow)
        )

        switch policy.decision(for: description, at: Date()) {
        case .allow:
            return .allow()
        case .drop:
            logger.debug("通信を遮断しました: \(description.hostname ?? "（ホスト名なし）", privacy: .public)")
            return .drop()
        case let .inspectOutboundData(peekBytes):
            return .filterDataVerdict(
                withFilterInbound: false,
                peekInboundBytes: 0,
                filterOutbound: true,
                peekOutboundBytes: peekBytes
            )
        }
    }

    override func handleOutboundData(
        from flow: NEFilterFlow,
        readBytesStartOffset offset: Int,
        readBytes: Data
    ) -> NEFilterDataVerdict {
        // 判定は通信の先頭からのデータで行う。先頭以外が来るのは想定外なので通す
        guard offset == 0, let policy = currentPolicy() else { return .allow() }

        switch policy.decision(forOutboundData: readBytes, at: Date()) {
        case .allow:
            return .allow()
        case .drop:
            logger.debug("SNI で通信を遮断しました")
            return .drop()
        case let .needMoreData(peekBytes):
            // まだ何も通さずに、もっと覗く
            return NEFilterDataVerdict(passBytes: 0, peekBytes: peekBytes)
        }
    }

    override func handleOutboundDataComplete(for flow: NEFilterFlow) -> NEFilterDataVerdict {
        .allow()
    }

    // MARK: - 設定

    private func currentPolicy() -> FilterPolicy? {
        policy.withLock { $0 }
    }

    /// アプリが保存した設定を読み込みます。
    ///
    /// 設定が壊れている・新しすぎる形式のときは、直前に読めた設定を使い続けます。
    /// 一度も読めていなければ、何もブロックしません。
    private func reloadPolicy() {
        do {
            let config = try FilterConfig(vendorConfiguration: filterConfiguration.vendorConfiguration)
            policy.withLock { $0 = config.makePolicy() }
            logger.info("設定を読み込みました（ルール \(config.rules.count, privacy: .public) 件、集中中: \(config.session != nil, privacy: .public)）")
        } catch .missing {
            policy.withLock { $0 = nil }
            logger.info("設定がないため、何もブロックしません")
        } catch {
            logger.error("設定を読み込めないため、直前の設定を使い続けます: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: - NetworkExtension の型からの変換

    private static func transport(of flow: NEFilterSocketFlow) -> FlowTransport {
        switch flow.socketProtocol {
        case IPPROTO_TCP: .tcp
        case IPPROTO_UDP: .udp
        default: .other
        }
    }

    private static func remotePort(of flow: NEFilterSocketFlow) -> Int? {
        if #available(macOS 15.0, *) {
            if case let .hostPort(_, port) = flow.remoteFlowEndpoint {
                return Int(port.rawValue)
            }
            return nil
        } else {
            // macOS 14 では remoteEndpoint（NWHostEndpoint）を使う。新しい SDK の Swift からは
            // 直接参照できないため、Objective-C のプロパティとして読む
            let endpoint = flow.value(forKey: "remoteEndpoint") as? NSObject
            return (endpoint?.value(forKey: "port") as? String).flatMap { Int($0) }
        }
    }
}
