import Foundation
import Testing
@testable import FocusCore

/// テスト用の DNS 問い合わせを組み立てます。
func dnsQuery(
    _ name: String,
    type: UInt16 = 1,
    id: UInt16 = 0x1234,
    flags: UInt16 = 0x0100,
    questionCount: UInt16 = 1,
    withEDNS: Bool = false
) -> [UInt8] {
    func be16(_ v: UInt16) -> [UInt8] { [UInt8(v >> 8), UInt8(v & 0xFF)] }
    var bytes = be16(id) + be16(flags) + be16(questionCount) + be16(0) + be16(0) + be16(withEDNS ? 1 : 0)
    for label in name.split(separator: ".") {
        bytes += [UInt8(label.utf8.count)] + Array(label.utf8)
    }
    bytes += [0x00] + be16(type) + be16(1)
    if withEDNS {
        // OPT レコード（名前はルート、type 41、UDP サイズ 1232）
        bytes += [0x00] + be16(41) + be16(1232) + [0, 0, 0, 0] + be16(0)
    }
    return bytes
}

@Suite("DNSQuery")
struct DNSQueryTests {
    @Test("問い合わせの ID・名前・種類を読み取る")
    func parse() throws {
        let query = try #require(DNSQuery(dnsQuery("www.YouTube.com", type: 28, id: 0xBEEF)))
        #expect(query.id == 0xBEEF)
        #expect(query.name == "www.youtube.com")
        #expect(query.type == 28)
    }

    @Test("EDNS の追加レコードが付いていても読み取る")
    func parseWithEDNS() throws {
        let query = try #require(DNSQuery(dnsQuery("youtube.com", withEDNS: true)))
        #expect(query.name == "youtube.com")
    }

    @Test("問い合わせとして読めないものは nil を返す", arguments: [
        ("途中で切れたヘッダ", Array(dnsQuery("youtube.com").prefix(6))),
        ("途中で切れた名前", Array(dnsQuery("youtube.com").prefix(16))),
        ("種類とクラスがない", Array(dnsQuery("youtube.com").dropLast(4))),
        ("応答（QR=1）", dnsQuery("youtube.com", flags: 0x8180)),
        ("QUERY 以外の opcode", dnsQuery("youtube.com", flags: 0x2800)),
        ("質問が 0 件", dnsQuery("youtube.com", questionCount: 0)),
        ("質問が 2 件", dnsQuery("youtube.com", questionCount: 2)),
    ])
    func invalid(label: String, bytes: [UInt8]) {
        #expect(DNSQuery(bytes) == nil, "\(label)")
    }

    @Test("質問の中の圧縮ポインタや長すぎるラベルは不正とする")
    func invalidLabels() {
        var pointer = dnsQuery("youtube.com")
        pointer[12] = 0xC0
        #expect(DNSQuery(pointer) == nil)

        var long = dnsQuery("youtube.com")
        long[12] = 0x40
        #expect(DNSQuery(long) == nil)
    }

    @Test("ASCII 以外の文字を含む名前は不正とする")
    func nonASCII() {
        var bytes = dnsQuery("youtube.com")
        bytes[13] = 0xE3
        #expect(DNSQuery(bytes) == nil)
    }
}

@Suite("DNS の NXDOMAIN 応答")
struct DNSResponseTests {
    @Test("問い合わせに対する NXDOMAIN 応答を組み立てる")
    func nxdomain() throws {
        let request = dnsQuery("www.youtube.com", type: 1, id: 0xABCD, withEDNS: true)
        let query = try #require(DNSQuery(request))
        let response = query.nxdomainResponse()

        #expect(Array(response[0..<2]) == [0xAB, 0xCD], "ID は問い合わせと同じ")
        // QR=1, opcode=0, AA=0, TC=0, RD=1（問い合わせから引き継ぐ） / RA=1, RCODE=3
        #expect(response[2] == 0x81)
        #expect(response[3] == 0x83)
        // QDCOUNT=1, ANCOUNT=0, NSCOUNT=1（SOA）, ARCOUNT=0
        #expect(Array(response[4..<12]) == [0, 1, 0, 0, 0, 1, 0, 0])
        // 質問部分はそのまま返し、EDNS の追加レコードは付けない
        let question = Array(dnsQuery("www.youtube.com", type: 1)[12...])
        #expect(Array(response[12..<(12 + question.count)]) == question)
    }

    @Test("権威セクションに、否定の答えを短く覚えさせる SOA を付ける")
    func soaInAuthority() throws {
        let request = dnsQuery("www.youtube.com", type: 28)
        let query = try #require(DNSQuery(request))
        let response = query.nxdomainResponse()
        let soa = Array(response[request.count...])

        let ttl: [UInt8] = [0, 0, 0, 5]
        let expected: [UInt8] =
            [0xC0, 0x0C]          // 名前: 質問の名前を指す圧縮ポインタ
            + [0x00, 0x06]        // TYPE=SOA
            + [0x00, 0x01]        // CLASS=IN
            + ttl                 // TTL=5 秒
            + [0x00, 24]          // RDLENGTH
            + [0xC0, 0x0C]        // MNAME
            + [0xC0, 0x0C]        // RNAME
            + [0, 0, 0, 1]        // SERIAL
            + [0, 0, 0, 60]       // REFRESH
            + [0, 0, 0, 60]       // RETRY
            + [0, 0, 0, 60]       // EXPIRE
            + ttl                 // MINIMUM=5 秒（否定の答えを覚える時間, RFC 2308）
        #expect(soa == expected)
    }

    @Test("RD が立っていなければ、応答でも立てない")
    func recursionDesiredNotSet() throws {
        let query = try #require(DNSQuery(dnsQuery("youtube.com", flags: 0x0000)))
        #expect(query.nxdomainResponse()[2] == 0x80)
    }
}

@Suite("DNSFilter の判定")
struct DNSFilterTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let policy = FilterConfig(
        rules: BlocklistPreset.youtube.rules,
        session: FocusSession(startedAt: Date(timeIntervalSince1970: 1_800_000_000), endsAt: Date(timeIntervalSince1970: 1_800_001_500), isLocked: false)
    ).makePolicy()

    @Test("集中中にルールに一致する名前は NXDOMAIN を返す", arguments: [1, 28, 65] as [UInt16])
    func blocked(type: UInt16) throws {
        let request = dnsQuery("www.youtube.com", type: type)
        let decision = DNSFilter.decision(forQuery: request, policy: policy, at: t0 + 60)
        let expected = try #require(DNSQuery(request)).nxdomainResponse()
        #expect(decision == .respond(expected))
    }

    @Test("ルールに一致しない名前は転送する")
    func notBlocked() {
        #expect(DNSFilter.decision(forQuery: dnsQuery("www.google.com"), policy: policy, at: t0 + 60) == .forward)
    }

    @Test("集中していなければ転送する")
    func notFocusing() {
        #expect(DNSFilter.decision(forQuery: dnsQuery("www.youtube.com"), policy: policy, at: t0 + 1500) == .forward)
        #expect(DNSFilter.decision(forQuery: dnsQuery("www.youtube.com"), policy: nil, at: t0 + 60) == .forward)
    }

    @Test("読めない問い合わせは転送する")
    func unparsable() {
        #expect(DNSFilter.decision(forQuery: [0x00, 0x01], policy: policy, at: t0 + 60) == .forward)
    }

    @Test("Firefox の DoH 無効化用ドメインには、集中していなくても NXDOMAIN を返す")
    func firefoxCanary() throws {
        let request = dnsQuery("use-application-dns.net")
        let expected = DNSFilter.Decision.respond(try #require(DNSQuery(request)).nxdomainResponse())
        #expect(DNSFilter.decision(forQuery: request, policy: nil, at: t0) == expected)
        #expect(DNSFilter.decision(forQuery: request, policy: policy, at: t0 + 1500) == expected)
    }
}
