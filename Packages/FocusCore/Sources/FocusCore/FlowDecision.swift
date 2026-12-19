import Foundation

/// 通信の種類です。
public enum FlowTransport: Sendable {
    case tcp
    case udp
    case other
}

/// 通信フィルタが新しい通信について知っていることです。
public struct FlowDescription: Sendable {
    /// アプリがホスト名で接続した場合のホスト名です。IP アドレスで直接接続した場合は nil です。
    public var hostname: String?
    public var transport: FlowTransport
    public var remotePort: Int?

    public init(hostname: String?, transport: FlowTransport, remotePort: Int?) {
        self.hostname = hostname
        self.transport = transport
        self.remotePort = remotePort
    }
}

/// 新しい通信をどう扱うかです。
public enum NewFlowDecision: Equatable, Sendable {
    case allow
    case drop
    /// 送信データの先頭を指定したバイト数まで覗いてから判定します。
    case inspectOutboundData(peekBytes: Int)
}

/// 覗いた送信データからの判定です。
public enum OutboundDataDecision: Equatable, Sendable {
    case allow
    case drop
    /// まだ判定できないため、指定したバイト数まで覗きます。
    case needMoreData(peekBytes: Int)
}

extension FilterPolicy {
    /// 最初に覗くバイト数です。多くの ClientHello はこれに収まります。
    public static let initialPeekBytes = 2048
    /// 覗くバイト数の上限です。これを超えても判定できなければ通します。
    public static let maxPeekBytes = 32 * 1024

    private static let quicPort = 443
    private static let dnsPort = 53

    /// 新しい通信をどう扱うかを決めます。
    ///
    /// - DNS（ポート 53）は判定せずに通します。名前解決の判定は DNS プロキシが行います。
    ///   macOS は名前解決の通信に引こうとしている名前を付けて渡すため、ここで落とすと
    ///   DNS プロキシに届かず、その通り道がセッション後も止まったまま残ります。
    /// - ホスト名がわかれば、ルールで判定します。
    /// - ホスト名がわからない UDP 443（QUIC）は落とします。ブラウザは TCP に切り替えるため、SNI で判定できるようになります。
    /// - ホスト名がわからない TCP は、送信データの先頭（ClientHello）を覗いて判定します。
    public func decision(for flow: FlowDescription, at now: Date) -> NewFlowDecision {
        guard isActive(at: now) else { return .allow }
        if flow.remotePort == Self.dnsPort { return .allow }

        if let hostname = flow.hostname, !hostname.isEmpty {
            return shouldBlock(host: hostname, at: now) ? .drop : .allow
        }

        switch flow.transport {
        case .udp where flow.remotePort == Self.quicPort:
            return .drop
        case .tcp:
            return .inspectOutboundData(peekBytes: Self.initialPeekBytes)
        case .udp, .other:
            return .allow
        }
    }

    /// 覗いた送信データ（通信の先頭から）で判定します。
    public func decision(forOutboundData bytes: some Collection<UInt8>, at now: Date) -> OutboundDataDecision {
        guard isActive(at: now) else { return .allow }

        switch SNIParser.parse(bytes) {
        case let .serverName(host):
            return shouldBlock(host: host, at: now) ? .drop : .allow
        case .needMoreData:
            guard bytes.count < Self.maxPeekBytes else { return .allow }
            return .needMoreData(peekBytes: min(bytes.count + Self.initialPeekBytes, Self.maxPeekBytes))
        case .noServerName, .notTLS, .malformed:
            // ホスト名がわからない通信は、ブロック対象と判断できないため通す
            return .allow
        }
    }
}
