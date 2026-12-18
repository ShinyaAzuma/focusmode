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
/// 読み込んだ判定は ``SharedPolicy`` に置き、同じプロセスで動く DNS プロキシと共有します。
/// 可変の状態は、開始・停止のときだけ触る `configurationObservation` のみです。
final class FilterDataProvider: NEFilterDataProvider, @unchecked Sendable {
    private let logger = Logger(subsystem: FocusCore.filterExtensionBundleIdentifier, category: "filter")
    private var configurationObservation: NSKeyValueObservation?
    private let lockStore = LockStore()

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
        guard let socketFlow = flow as? NEFilterSocketFlow, let policy = SharedPolicy.current else {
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
        guard offset == 0, let policy = SharedPolicy.current else { return .allow() }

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

    /// アプリが保存した設定を読み込みます。
    ///
    /// - ロック中は ``LockEnforcer`` を通し、ブロックをゆるめる変更（停止・短縮・ルールの削除）を無視します。
    /// - 設定が壊れている・新しすぎる形式のときは、直前に読めた設定を使い続けます。
    /// - 設定がなければ空の設定として扱います（ロック中ならロックした内容で守ります）。
    private func reloadPolicy() {
        let incoming: FilterConfig
        do {
            incoming = try FilterConfig(vendorConfiguration: filterConfiguration.vendorConfiguration)
        } catch .missing {
            incoming = FilterConfig(rules: [], session: nil)
        } catch {
            logger.error("設定を読み込めないため、直前の設定を使い続けます: \(String(describing: error), privacy: .public)")
            return
        }

        let result = LockEnforcer.enforce(incoming, lock: lockStore.load(), at: Date())
        lockStore.save(result.lock)
        if result.config != incoming {
            logger.notice("ロック中のため、ブロックをゆるめる変更を無視しました")
        }

        SharedPolicy.current = result.config.makePolicy()
        logger.info("設定を読み込みました（ルール \(result.config.rules.count, privacy: .public) 件、集中中: \(result.config.session != nil, privacy: .public)、ロック: \(result.lock != nil, privacy: .public)）")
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
        if case let .hostPort(_, port) = flow.remoteFlowEndpoint {
            return Int(port.rawValue)
        }
        return nil
    }
}
