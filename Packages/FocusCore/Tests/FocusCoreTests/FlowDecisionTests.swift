import Foundation
import Testing
@testable import FocusCore

@Suite("FilterPolicy の通信判定")
struct FlowDecisionTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let policy: FilterPolicy
    let during: Date
    let after: Date

    init() throws {
        let config = FilterConfig(
            rules: BlocklistPreset.youtube.rules,
            session: FocusSession(startedAt: t0, endsAt: t0 + 1500, isLocked: false)
        )
        policy = config.makePolicy()
        during = t0 + 60
        after = t0 + 1500
    }

    // MARK: - 新しい通信

    @Test("ホスト名がわかる通信は、ルールに一致すれば落とし、一致しなければ通す")
    func knownHost() {
        #expect(policy.decision(for: .init(hostname: "www.youtube.com", transport: .tcp, remotePort: 443), at: during) == .drop)
        #expect(policy.decision(for: .init(hostname: "www.google.com", transport: .tcp, remotePort: 443), at: during) == .allow)
    }

    @Test("ホスト名がわかる QUIC は、ルールに従う")
    func knownHostQUIC() {
        #expect(policy.decision(for: .init(hostname: "rr1---sn-x.googlevideo.com", transport: .udp, remotePort: 443), at: during) == .drop)
        #expect(policy.decision(for: .init(hostname: "www.google.com", transport: .udp, remotePort: 443), at: during) == .allow)
    }

    @Test("ホスト名がわからない QUIC（UDP 443）は落とし、TCP に切り替えさせる")
    func unknownHostQUIC() {
        #expect(policy.decision(for: .init(hostname: nil, transport: .udp, remotePort: 443), at: during) == .drop)
        #expect(policy.decision(for: .init(hostname: "", transport: .udp, remotePort: 443), at: during) == .drop)
    }

    @Test("ホスト名がわからない UDP 443 以外は通す")
    func unknownHostOtherUDP() {
        #expect(policy.decision(for: .init(hostname: nil, transport: .udp, remotePort: 53), at: during) == .allow)
        #expect(policy.decision(for: .init(hostname: nil, transport: .udp, remotePort: nil), at: during) == .allow)
        #expect(policy.decision(for: .init(hostname: nil, transport: .other, remotePort: nil), at: during) == .allow)
    }

    @Test(
        "DNS の通信は、引こうとしている名前が付いていてもブロックせずに通す",
        arguments: [FlowTransport.udp, .tcp]
    )
    func dnsFlowIsNotBlocked(transport: FlowTransport) {
        // macOS は名前解決の通信に、引こうとしている名前をホスト名として付けて渡す。
        // ここで落とすと DNS プロキシに届かず、その通り道が止まったまま残る（ONE-104）
        #expect(policy.decision(for: .init(hostname: "www.youtube.com", transport: transport, remotePort: 53), at: during) == .allow)
    }

    @Test("ホスト名がわからない TCP は、送信データの先頭を覗いて判定する")
    func unknownHostTCP() {
        #expect(
            policy.decision(for: .init(hostname: nil, transport: .tcp, remotePort: 443), at: during)
                == .inspectOutboundData(peekBytes: FilterPolicy.initialPeekBytes)
        )
    }

    @Test("集中していなければ、すべての通信を通す")
    func notFocusing() {
        #expect(policy.decision(for: .init(hostname: "www.youtube.com", transport: .tcp, remotePort: 443), at: after) == .allow)
        #expect(policy.decision(for: .init(hostname: nil, transport: .udp, remotePort: 443), at: after) == .allow)
        #expect(policy.decision(for: .init(hostname: nil, transport: .tcp, remotePort: 443), at: after) == .allow)
    }

    // MARK: - 送信データ

    func clientHello(_ host: String) -> [UInt8] {
        let name = Array(host.utf8)
        let sni: [UInt8] = [0x00, 0x00] + be16(name.count + 5) + be16(name.count + 3) + [0x00] + be16(name.count) + name
        var body: [UInt8] = [0x03, 0x03] + Array(repeating: 0, count: 32) + [0x00]
        body += be16(2) + [0x13, 0x01] + [0x01, 0x00]
        body += be16(sni.count) + sni
        let handshake: [UInt8] = [0x01, 0x00] + be16(body.count) + body
        return [0x16, 0x03, 0x01] + be16(handshake.count) + handshake
    }

    func be16(_ value: Int) -> [UInt8] {
        [UInt8(value >> 8), UInt8(value & 0xFF)]
    }

    @Test("SNI がルールに一致すれば落とし、一致しなければ通す")
    func outboundSNI() {
        #expect(policy.decision(forOutboundData: clientHello("www.youtube.com"), at: during) == .drop)
        #expect(policy.decision(forOutboundData: clientHello("www.google.com"), at: during) == .allow)
    }

    @Test("ClientHello が途中までなら、もっと覗く")
    func outboundNeedMore() {
        let partial = Array(clientHello("www.youtube.com").prefix(20))
        guard case let .needMoreData(peekBytes) = policy.decision(forOutboundData: partial, at: during) else {
            Issue.record("続きを要求していない")
            return
        }
        #expect(peekBytes > partial.count)
        #expect(peekBytes <= FilterPolicy.maxPeekBytes)
    }

    @Test("覗ける上限を超えても判定できなければ通す")
    func outboundPeekLimit() {
        // ハンドシェイク長が大きく、上限まで読んでも終わらない ClientHello
        let header: [UInt8] = [0x16, 0x03, 0x01, 0x40, 0x00, 0x01, 0x00, 0xFF, 0x00]
        let bytes = header + Array(repeating: 0, count: FilterPolicy.maxPeekBytes - header.count)
        #expect(policy.decision(forOutboundData: bytes, at: during) == .allow)
    }

    @Test("TLS ではない通信や SNI のない通信は通す")
    func outboundUnknown() {
        #expect(policy.decision(forOutboundData: Array("GET / HTTP/1.1\r\n".utf8), at: during) == .allow)
        #expect(policy.decision(forOutboundData: [0x16, 0x03, 0x01, 0x00, 0x00], at: during) == .allow)
    }

    @Test("覗いている間に時間切れになったら通す")
    func outboundAfterExpiry() {
        #expect(policy.decision(forOutboundData: clientHello("www.youtube.com"), at: after) == .allow)
    }
}
