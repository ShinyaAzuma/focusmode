/// ``SNIParser/parse(_:)`` の結果です。
public enum SNIParseResult: Equatable, Sendable {
    /// ClientHello の SNI（接続先のホスト名）です。
    case serverName(String)
    /// ClientHello が途中までしか届いていません。続きのバイトを読んでから再度判定してください。
    case needMoreData
    /// 正しい ClientHello ですが、SNI がありません。
    case noServerName
    /// TLS のハンドシェイクではありません（平文の HTTP など）。
    case notTLS
    /// TLS のハンドシェイクとして始まっていますが、壊れています。
    case malformed
}

/// TLS の ClientHello から SNI（Server Name Indication）を取り出します。
///
/// 通信フィルタでは、アプリが IP アドレスで直接接続した場合（ブラウザ独自の DNS over HTTPS など）
/// 接続先のホスト名がわかりません。HTTPS の通信は最初に ClientHello を平文で送り、
/// そこに接続先のホスト名（SNI）が入っているため、送信データの先頭を覗いて判定に使います。
///
/// ClientHello が複数の TLS レコードに分かれて届く場合にも対応します。
public enum SNIParser {
    private static let handshakeContentType: UInt8 = 0x16
    private static let clientHelloType: UInt8 = 0x01
    private static let serverNameExtension: UInt16 = 0x0000
    private static let hostNameType: UInt8 = 0x00

    private static let recordHeaderLength = 5
    private static let handshakeHeaderLength = 4
    /// TLS レコードの平文部分の上限（RFC 8446 5.1）
    private static let maxRecordLength = 1 << 14
    /// これより大きな ClientHello は待たずに不正とみなします（量子耐性鍵交換を含んでも数 KB です）
    private static let maxClientHelloLength = 1 << 16
    private static let maxSessionIDLength = 32

    public static func parse(_ input: some Collection<UInt8>) -> SNIParseResult {
        switch reassembleClientHello(Array(input)) {
        case let .complete(body):
            parseClientHello(body)
        case let .failure(result):
            result
        }
    }

    // MARK: - TLS レコードからハンドシェイクを組み立てる

    private enum Reassembly {
        case complete(ArraySlice<UInt8>)
        case failure(SNIParseResult)
    }

    private static func reassembleClientHello(_ bytes: [UInt8]) -> Reassembly {
        var handshake: [UInt8] = []
        var helloLength: Int?
        var offset = 0

        while true {
            let isFirstRecord = offset == 0
            let remaining = bytes.count - offset

            // レコードヘッダ: content_type(1) version(2) length(2)
            guard remaining >= 1 else { return .failure(.needMoreData) }
            guard bytes[offset] == handshakeContentType else {
                return .failure(isFirstRecord ? .notTLS : .malformed)
            }
            if remaining >= 2, bytes[offset + 1] != 0x03 {
                return .failure(isFirstRecord ? .notTLS : .malformed)
            }
            guard remaining >= recordHeaderLength else { return .failure(.needMoreData) }

            let recordLength = Int(bytes[offset + 3]) << 8 | Int(bytes[offset + 4])
            guard recordLength > 0, recordLength <= maxRecordLength else { return .failure(.malformed) }

            let fragmentStart = offset + recordHeaderLength
            let recordEnd = fragmentStart + recordLength
            let availableEnd = min(recordEnd, bytes.count)
            handshake += bytes[fragmentStart..<availableEnd]

            if let first = handshake.first, first != clientHelloType {
                return .failure(.notTLS)
            }
            if helloLength == nil, handshake.count >= handshakeHeaderLength {
                let length = Int(handshake[1]) << 16 | Int(handshake[2]) << 8 | Int(handshake[3])
                guard length <= maxClientHelloLength else { return .failure(.malformed) }
                helloLength = length
            }
            if let helloLength, handshake.count >= handshakeHeaderLength + helloLength {
                let bodyEnd = handshakeHeaderLength + helloLength
                return .complete(handshake[handshakeHeaderLength..<bodyEnd])
            }

            guard availableEnd == recordEnd else { return .failure(.needMoreData) }
            offset = recordEnd
        }
    }

    // MARK: - ClientHello を読む

    private static func parseClientHello(_ body: ArraySlice<UInt8>) -> SNIParseResult {
        var reader = ByteReader(body)
        guard
            reader.skip(2 + 32), // legacy_version, random
            let sessionIDLength = reader.readUInt8(),
            Int(sessionIDLength) <= maxSessionIDLength,
            reader.skip(Int(sessionIDLength)),
            let cipherSuitesLength = reader.readUInt16(),
            reader.skip(Int(cipherSuitesLength)),
            let compressionLength = reader.readUInt8(),
            reader.skip(Int(compressionLength))
        else { return .malformed }

        // 拡張ブロックは省略できる（古い TLS）
        guard !reader.isAtEnd else { return .noServerName }

        guard
            let extensionsLength = reader.readUInt16(),
            let extensionsBlock = reader.read(Int(extensionsLength))
        else { return .malformed }

        var extensions = ByteReader(extensionsBlock)
        while !extensions.isAtEnd {
            guard
                let type = extensions.readUInt16(),
                let length = extensions.readUInt16(),
                let data = extensions.read(Int(length))
            else { return .malformed }

            if type == serverNameExtension {
                return parseServerNameExtension(data)
            }
        }
        return .noServerName
    }

    /// server_name 拡張（RFC 6066 3）から host_name を取り出します。
    private static func parseServerNameExtension(_ data: ArraySlice<UInt8>) -> SNIParseResult {
        var reader = ByteReader(data)
        guard
            let listLength = reader.readUInt16(),
            let list = reader.read(Int(listLength))
        else { return .malformed }

        var entries = ByteReader(list)
        while !entries.isAtEnd {
            guard
                let nameType = entries.readUInt8(),
                let nameLength = entries.readUInt16(),
                let name = entries.read(Int(nameLength))
            else { return .malformed }

            guard nameType == hostNameType else { continue }
            // host_name は空白や制御文字を含まない ASCII（RFC 6066）
            guard !name.isEmpty, name.allSatisfy({ $0 > 0x20 && $0 < 0x7F }) else { return .malformed }
            return .serverName(String(decoding: name, as: UTF8.self))
        }
        return .noServerName
    }
}

/// 範囲外を読もうとしたら nil を返す、ビッグエンディアンのバイト列リーダーです。
private struct ByteReader {
    private let bytes: ArraySlice<UInt8>
    private var position: Int

    init(_ bytes: ArraySlice<UInt8>) {
        self.bytes = bytes
        position = bytes.startIndex
    }

    var isAtEnd: Bool {
        position >= bytes.endIndex
    }

    mutating func read(_ count: Int) -> ArraySlice<UInt8>? {
        guard count >= 0, bytes.endIndex - position >= count else { return nil }
        defer { position += count }
        return bytes[position..<position + count]
    }

    mutating func skip(_ count: Int) -> Bool {
        read(count) != nil
    }

    mutating func readUInt8() -> UInt8? {
        read(1)?.first
    }

    mutating func readUInt16() -> UInt16? {
        guard let pair = read(2) else { return nil }
        return UInt16(pair[pair.startIndex]) << 8 | UInt16(pair[pair.startIndex + 1])
    }
}
