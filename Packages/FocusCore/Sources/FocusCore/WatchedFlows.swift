import Foundation

/// 集中していないあいだに通した、ブロック対象のホストへの通信の一覧です。
///
/// ブラウザは HTTP/2 や QUIC の接続を長く使い回すため、新しい通信を判定するだけでは、
/// 集中を始める前からある接続を止められません。通信フィルタはこの一覧を持っておき、
/// 集中が始まったら ``removeFlowsToCut(policy:at:)`` で取り出した通信をその場で切ります。
///
/// - Parameter Flow: 通信を表す型です。通信フィルタでは `NEFilterSocketFlow` を入れます。
public struct WatchedFlows<Flow> {
    private var entries: [UUID: (flow: Flow, host: String)] = [:]

    public init() {}

    public var count: Int { entries.count }

    public mutating func watch(_ id: UUID, flow: Flow, host: String) {
        entries[id] = (flow, host)
    }

    public mutating func remove(_ id: UUID) {
        entries[id] = nil
    }

    public func host(of id: UUID) -> String? {
        entries[id]?.host
    }

    /// 今の判定でブロック対象になった通信を一覧から外して返します。
    public mutating func removeFlowsToCut(policy: FilterPolicy, at now: Date) -> [Flow] {
        let ids = entries.filter { policy.shouldBlock(host: $0.value.host, at: now) }.map(\.key)
        return ids.compactMap { entries.removeValue(forKey: $0)?.flow }
    }
}

extension WatchedFlows: Sendable where Flow: Sendable {}
