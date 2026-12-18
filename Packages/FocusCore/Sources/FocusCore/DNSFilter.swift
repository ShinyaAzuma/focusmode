import Foundation

/// DNS の問い合わせメッセージ（RFC 1035）のうち、判定に必要な部分です。
///
/// 質問が 1 件だけの標準的な問い合わせ（opcode QUERY）だけを扱います。
public struct DNSQuery: Equatable, Sendable {
    private static let headerLength = 12
    private static let maxLabelLength = 63

    public let id: UInt16
    /// 問い合わせ先の名前です（小文字、末尾のドットなし）。
    public let name: String
    public let type: UInt16

    private let flags: UInt16
    /// ヘッダと質問部分のバイト列です。応答を組み立てるときにそのまま使います。
    private let headerAndQuestion: [UInt8]

    public init?(_ input: some Collection<UInt8>) {
        let bytes = Array(input)
        guard bytes.count >= Self.headerLength else { return nil }

        let flags = UInt16(bytes[2]) << 8 | UInt16(bytes[3])
        let isResponse = flags & 0x8000 != 0
        let opcode = (flags >> 11) & 0x0F
        let questionCount = UInt16(bytes[4]) << 8 | UInt16(bytes[5])
        guard !isResponse, opcode == 0, questionCount == 1 else { return nil }

        // 質問の名前: 長さ付きラベルの並びで、長さ 0 で終わる。問い合わせでは圧縮ポインタは使わない
        var labels: [String] = []
        var offset = Self.headerLength
        while true {
            guard offset < bytes.count else { return nil }
            let length = Int(bytes[offset])
            offset += 1
            if length == 0 { break }
            guard length <= Self.maxLabelLength, offset + length <= bytes.count else { return nil }
            let label = bytes[offset..<offset + length]
            guard label.allSatisfy({ $0 > 0x20 && $0 < 0x7F }) else { return nil }
            labels.append(String(decoding: label, as: UTF8.self).lowercased())
            offset += length
        }

        // QTYPE(2) と QCLASS(2)
        guard offset + 4 <= bytes.count else { return nil }
        let type = UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1])
        offset += 4

        id = UInt16(bytes[0]) << 8 | UInt16(bytes[1])
        name = labels.joined(separator: ".")
        self.type = type
        self.flags = flags
        headerAndQuestion = Array(bytes[0..<offset])
    }

    /// この問い合わせに対する NXDOMAIN（名前が存在しない）応答を組み立てます。
    ///
    /// 質問部分はそのまま返し、回答・権威・追加レコードは付けません。
    /// SOA を付けないため、リゾルバはこの応答を長くキャッシュしません（RFC 2308）。
    public func nxdomainResponse() -> [UInt8] {
        let recursionDesired = flags & 0x0100
        let responseFlags: UInt16 = 0x8000 | recursionDesired | 0x0080 | 0x0003
        var response = headerAndQuestion
        response[2] = UInt8(responseFlags >> 8)
        response[3] = UInt8(responseFlags & 0xFF)
        // QDCOUNT=1、ANCOUNT・NSCOUNT・ARCOUNT=0
        response.replaceSubrange(4..<12, with: [0, 1, 0, 0, 0, 0, 0, 0])
        return response
    }
}

/// DNS の問い合わせごとの判定です。
public enum DNSFilter {
    public enum Decision: Equatable, Sendable {
        /// 本来の DNS サーバーへ転送します。
        case forward
        /// 転送せずに、このバイト列を応答として返します。
        case respond([UInt8])
    }

    /// Firefox は、この名前が引けないと既定の DNS over HTTPS を使いません。
    /// DoH を使われると DNS 段階のブロックを素通りするため、常に NXDOMAIN を返します。
    /// https://support.mozilla.org/kb/canary-domain-use-application-dnsnet
    static let firefoxCanaryDomain = "use-application-dns.net"

    /// - Parameter policy: 通信フィルタが読み込んだ判定です。まだ読み込んでいなければ nil です。
    public static func decision(forQuery bytes: some Collection<UInt8>, policy: FilterPolicy?, at now: Date) -> Decision {
        guard let query = DNSQuery(bytes) else { return .forward }

        if query.name == firefoxCanaryDomain {
            return .respond(query.nxdomainResponse())
        }
        if let policy, policy.shouldBlock(host: query.name, at: now) {
            return .respond(query.nxdomainResponse())
        }
        return .forward
    }
}
