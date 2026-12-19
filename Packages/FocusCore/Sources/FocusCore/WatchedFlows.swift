import Foundation

/// 集中していないあいだに通した、ブロック対象のホストへの通信の一覧です。
///
/// ブラウザは HTTP/2 や QUIC の接続を長く使い回すため、新しい通信を判定するだけでは、
/// 集中を始める前からある接続を止められません。通信フィルタはこの一覧を持っておき、
/// 集中が始まったら ``removeFlowsToCut(policy:at:)`` で取り出した通信をその場で切ります。
///
/// - Parameter Flow: 通信を表す型です。通信フィルタでは `NEFilterSocketFlow` を入れます。
public struct WatchedFlows<Flow> {
    /// host が nil の通信は、ホスト名がわからないため、集中が始まったら無条件に切ります。
    private var entries: [UUID: (flow: Flow, host: String?)] = [:]

    public init() {}

    public var count: Int { entries.count }

    public mutating func watch(_ id: UUID, flow: Flow, host: String?) {
        entries[id] = (flow, host)
    }

    public mutating func remove(_ id: UUID) {
        entries[id] = nil
    }

    /// 見張っている通信を今切るべきかを返します。見張っていなければ nil です。
    public func shouldCut(_ id: UUID, policy: FilterPolicy, at now: Date) -> Bool? {
        guard let entry = entries[id] else { return nil }
        return Self.shouldCut(host: entry.host, policy: policy, at: now)
    }

    /// 今の判定でブロック対象になった通信を一覧から外して返します。
    public mutating func removeFlowsToCut(policy: FilterPolicy, at now: Date) -> [Flow] {
        let ids = entries.filter { Self.shouldCut(host: $0.value.host, policy: policy, at: now) }.map(\.key)
        return ids.compactMap { entries.removeValue(forKey: $0)?.flow }
    }

    private static func shouldCut(host: String?, policy: FilterPolicy, at now: Date) -> Bool {
        if let host {
            policy.shouldBlock(host: host, at: now)
        } else {
            policy.isActive(at: now)
        }
    }
}

extension WatchedFlows: Sendable where Flow: Sendable {}
