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
/// 可変の状態は、開始・停止のときだけ触る `configurationObservation` と、
/// ロックで守った `watchedFlows` のみです。
final class FilterDataProvider: NEFilterDataProvider, @unchecked Sendable {
    /// 見張っている通信で、次に状態を確かめるまでにまとめて通すバイト数です。
    /// 集中が始まったときは `updateFlow` ですぐ切るため、大きくしても切るのが遅れることはありません。
    private static let watchPassBytes = 1 << 20

    private let logger = Logger(subsystem: FocusCore.filterExtensionBundleIdentifier, category: "filter")
    private var configurationObservation: NSKeyValueObservation?
    private let lockStore = LockStore()
    /// 集中していないあいだに通した、ブロック対象のホストへの通信です。集中が始まったら切ります。
    private let watchedFlows = OSAllocatedUnfairLock(uncheckedState: WatchedFlows<NEFilterSocketFlow>())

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
            // 受信側も通信フィルタを通し、SNI で見張り付きにしたときに切れるようにする
            return .filterDataVerdict(
                withFilterInbound: true,
                peekInboundBytes: 1,
                filterOutbound: true,
                peekOutboundBytes: peekBytes
            )
        case let .watch(host):
            watch(socketFlow, host: host)
            return .filterDataVerdict(
                withFilterInbound: true,
                peekInboundBytes: 1,
                filterOutbound: true,
                peekOutboundBytes: 1
            )
        }
    }

    override func handleOutboundData(
        from flow: NEFilterFlow,
        readBytesStartOffset offset: Int,
        readBytes: Data
    ) -> NEFilterDataVerdict {
        if let verdict = watchedVerdict(for: flow, readBytes: readBytes) {
            return verdict
        }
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
        case let .watch(host):
            if let socketFlow = flow as? NEFilterSocketFlow {
                watch(socketFlow, host: host)
            }
            return Self.passAndWatch(readBytes)
        }
    }

    override func handleInboundData(
        from flow: NEFilterFlow,
        readBytesStartOffset offset: Int,
        readBytes: Data
    ) -> NEFilterDataVerdict {
        watchedVerdict(for: flow, readBytes: readBytes) ?? .allow()
    }

    override func handleOutboundDataComplete(for flow: NEFilterFlow) -> NEFilterDataVerdict {
        unwatch(flow)
        return .allow()
    }

    override func handleInboundDataComplete(for flow: NEFilterFlow) -> NEFilterDataVerdict {
        unwatch(flow)
        return .allow()
    }

    // MARK: - 見張っている通信

    private func watch(_ flow: NEFilterSocketFlow, host: String?) {
        watchedFlows.withLockUnchecked { $0.watch(flow.identifier, flow: flow, host: host) }
    }

    private func unwatch(_ flow: NEFilterFlow) {
        watchedFlows.withLockUnchecked { $0.remove(flow.identifier) }
    }

    /// 見張っている通信なら、集中中は切り、そうでなければまとめて通します。見張っていなければ nil です。
    private func watchedVerdict(for flow: NEFilterFlow, readBytes: Data) -> NEFilterDataVerdict? {
        guard let policy = SharedPolicy.current,
              let shouldCut = watchedFlows.withLockUnchecked({ $0.shouldCut(flow.identifier, policy: policy, at: Date()) })
        else { return nil }
        if shouldCut {
            unwatch(flow)
            logger.debug("見張っていた通信を遮断しました")
            return .drop()
        }
        return Self.passAndWatch(readBytes)
    }

    /// 覗いたデータと、その先の一定量をまとめて通し、また覗けるようにします。
    private static func passAndWatch(_ readBytes: Data) -> NEFilterDataVerdict {
        NEFilterDataVerdict(passBytes: readBytes.count + watchPassBytes, peekBytes: 1)
    }

    /// 集中が始まったら、見張っている通信のうちブロック対象のものをその場で切ります。
    private func cutWatchedFlows(policy: FilterPolicy) {
        let flows = watchedFlows.withLockUnchecked { $0.removeFlowsToCut(policy: policy, at: Date()) }
        guard !flows.isEmpty else { return }
        for flow in flows {
            update(flow, using: .drop(), for: .any)
        }
        logger.info("集中を始める前からあった通信を \(flows.count, privacy: .public) 件切りました")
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

        let policy = result.config.makePolicy()
        SharedPolicy.current = policy
        cutWatchedFlows(policy: policy)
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
