import Foundation
import Testing
@testable import FocusCore

@Suite("SNIParser")
struct SNIParserTests {
    // MARK: - 実際の ClientHello

    /// ローカルで待ち受けたポートに `www.youtube.com` として接続し、採取した ClientHello です。
    /// - `clienthello-openssl.bin`: `openssl s_client -servername www.youtube.com`（OpenSSL 4.1、量子耐性鍵交換で 1.5KB 超）
    /// - `clienthello-curl.bin`: macOS 標準の `curl`
    static let fixtures = ["clienthello-openssl", "clienthello-curl"]

    static func fixture(_ name: String) throws -> [UInt8] {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "bin", subdirectory: "Fixtures"))
        return Array(try Data(contentsOf: url))
    }

    @Test("実際の ClientHello から SNI を取り出す", arguments: fixtures)
    func realClientHello(name: String) throws {
        let bytes = try Self.fixture(name)
        #expect(SNIParser.parse(bytes) == .serverName("www.youtube.com"))
    }

    @Test("ClientHello が途中までしか届いていなければ、続きを要求する", arguments: fixtures)
    func truncated(name: String) throws {
        let bytes = try Self.fixture(name)
        for length in 0..<bytes.count {
            let result = SNIParser.parse(bytes.prefix(length))
            #expect(result == .needMoreData, "先頭 \(length) バイト")
        }
    }

    @Test("ClientHello の後ろに続くデータは無視する", arguments: fixtures)
    func trailingData(name: String) throws {
        let bytes = try Self.fixture(name) + [0x17, 0x03, 0x03, 0x00, 0x01, 0xFF]
        #expect(SNIParser.parse(bytes) == .serverName("www.youtube.com"))
    }

    @Test("Data もそのまま渡せる")
    func acceptsData() throws {
        let data = Data(try Self.fixture("clienthello-curl"))
        #expect(SNIParser.parse(data) == .serverName("www.youtube.com"))
    }

    // MARK: - 組み立てた ClientHello

    @Test("SNI 拡張がなければ、SNI なしと判定する")
    func noSNIExtension() {
        let hello = ClientHelloBuilder(extensions: [(0x000A, [0x00, 0x02, 0x00, 0x1D])])
        #expect(SNIParser.parse(hello.records()) == .noServerName)
    }

    @Test("拡張がひとつもなければ、SNI なしと判定する")
    func noExtensionsBlock() {
        let hello = ClientHelloBuilder(extensions: nil)
        #expect(SNIParser.parse(hello.records()) == .noServerName)
    }

    @Test("他の拡張の後ろにある SNI も取り出す")
    func sniAfterOtherExtensions() {
        let hello = ClientHelloBuilder(extensions: [
            (0x000A, [0x00, 0x02, 0x00, 0x1D]),
            (0x0010, [0x00, 0x03, 0x02, 0x68, 0x32]),
            ClientHelloBuilder.sni("m.youtube.com"),
        ])
        #expect(SNIParser.parse(hello.records()) == .serverName("m.youtube.com"))
    }

    @Test("ClientHello が複数の TLS レコードに分かれていても取り出す")
    func fragmentedAcrossRecords() {
        let hello = ClientHelloBuilder(extensions: [ClientHelloBuilder.sni("www.youtube.com")])
        // ハンドシェイクのヘッダの途中、SNI の途中など、さまざまな位置で分割する
        for split in [1, 3, 4, 40, 60, hello.handshake.count - 1] {
            let records = hello.records(splitAt: [split])
            #expect(SNIParser.parse(records) == .serverName("www.youtube.com"), "\(split) バイト目で分割")
            #expect(SNIParser.parse(records.dropLast()) == .needMoreData, "\(split) バイト目で分割し、末尾が欠けている")
        }
    }

    @Test("host_name 以外の名前しかなければ、SNI なしと判定する")
    func nonHostNameType() {
        let name = Array("example.com".utf8)
        let entry: [UInt8] = [0x01] + be16(name.count) + name
        let hello = ClientHelloBuilder(extensions: [(0x0000, be16(entry.count) + entry)])
        #expect(SNIParser.parse(hello.records()) == .noServerName)
    }

    // MARK: - TLS ではない通信

    @Test("TLS のハンドシェイクで始まらない通信は TLS ではないと判定する", arguments: [
        Array("GET / HTTP/1.1\r\nHost: youtube.com\r\n\r\n".utf8),
        // アプリケーションデータのレコード
        [0x17, 0x03, 0x03, 0x00, 0x01, 0x00],
        // TLS ではないバージョン
        [0x16, 0x02, 0x00, 0x00, 0x01, 0x01],
        // ServerHello（クライアントから送られるものではない）
        [0x16, 0x03, 0x03, 0x00, 0x04, 0x02, 0x00, 0x00, 0x00],
    ])
    func notTLS(bytes: [UInt8]) {
        #expect(SNIParser.parse(bytes) == .notTLS)
    }

    @Test("先頭 1 バイトだけでも TLS ではないとわかれば、すぐに判定する")
    func notTLSEarly() {
        #expect(SNIParser.parse([0x47]) == .notTLS)
        #expect(SNIParser.parse([0x16]) == .needMoreData)
    }

    // MARK: - 壊れた ClientHello

    @Test("長さの食い違いなど、壊れた ClientHello は不正と判定する")
    func malformed() {
        // 空のレコード
        #expect(SNIParser.parse([0x16, 0x03, 0x01, 0x00, 0x00]) == .malformed)

        // 拡張の長さが拡張ブロックを超えている
        var overflow = ClientHelloBuilder(extensions: [])
        overflow.rawExtensions = be16(8) + [0x00, 0x0A] + be16(100) + [0x00, 0x00]
        #expect(SNIParser.parse(overflow.records()) == .malformed)

        // セッション ID が 32 バイトを超えている
        var longSession = ClientHelloBuilder(extensions: [ClientHelloBuilder.sni("youtube.com")])
        longSession.sessionID = Array(repeating: 0xAB, count: 33)
        #expect(SNIParser.parse(longSession.records()) == .malformed)

        // 空のホスト名
        let empty = ClientHelloBuilder(extensions: [ClientHelloBuilder.sni("")])
        #expect(SNIParser.parse(empty.records()) == .malformed)

        // ASCII 以外を含むホスト名（SNI は ASCII で送る決まり）
        let nonASCII = ClientHelloBuilder(extensions: [ClientHelloBuilder.sni("日本語.jp")])
        #expect(SNIParser.parse(nonASCII.records()) == .malformed)

        // 空白を含むホスト名
        let space = ClientHelloBuilder(extensions: [ClientHelloBuilder.sni("you tube.com")])
        #expect(SNIParser.parse(space.records()) == .malformed)
    }

    @Test("極端に大きな ClientHello は待ち続けずに不正と判定する")
    func oversized() {
        // ハンドシェイク長 = 0x100000（1MiB）
        let bytes: [UInt8] = [0x16, 0x03, 0x01, 0x00, 0x04, 0x01, 0x10, 0x00, 0x00]
        #expect(SNIParser.parse(bytes) == .malformed)
    }

    @Test("2 つ目以降のレコードがハンドシェイクでなければ不正と判定する")
    func interleavedRecord() {
        let hello = ClientHelloBuilder(extensions: [ClientHelloBuilder.sni("youtube.com")])
        var records = hello.records(splitAt: [10])
        let secondRecord = 5 + 10
        records[secondRecord] = 0x17
        #expect(SNIParser.parse(records) == .malformed)
    }
}

// MARK: - テスト用の ClientHello 組み立て

private func be16(_ value: Int) -> [UInt8] {
    [UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)]
}

private func be24(_ value: Int) -> [UInt8] {
    [UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)]
}

/// 最小限の TLS 1.2 形式の ClientHello を組み立てます。
private struct ClientHelloBuilder {
    var sessionID: [UInt8] = Array(repeating: 0x11, count: 32)
    /// 拡張ブロック全体（長さを含む）。nil なら拡張ブロックを付けません。
    var rawExtensions: [UInt8]?

    init(extensions: [(UInt16, [UInt8])]?) {
        rawExtensions = extensions.map { list in
            let body = list.flatMap { type, data in be16(Int(type)) + be16(data.count) + data }
            return be16(body.count) + body
        }
    }

    static func sni(_ host: String) -> (UInt16, [UInt8]) {
        let name = Array(host.utf8)
        let entry: [UInt8] = [0x00] + be16(name.count) + name
        return (0x0000, be16(entry.count) + entry)
    }

    /// ハンドシェイクメッセージ（ヘッダ 4 バイトを含む）
    var handshake: [UInt8] {
        var body: [UInt8] = [0x03, 0x03] + Array(repeating: 0x22, count: 32)
        body += [UInt8(sessionID.count)] + sessionID
        body += be16(4) + [0x13, 0x01, 0x13, 0x02]
        body += [0x01, 0x00]
        body += rawExtensions ?? []
        return [0x01] + be24(body.count) + body
    }

    /// ハンドシェイクを、指定した位置で分割した TLS レコードの並びにします。
    func records(splitAt splits: [Int] = []) -> [UInt8] {
        let message = handshake
        var bounds = [0] + splits + [message.count]
        bounds = Array(Set(bounds)).sorted()
        var output: [UInt8] = []
        for (start, end) in zip(bounds, bounds.dropFirst()) {
            let fragment = message[start..<end]
            output += [0x16, 0x03, 0x01] + be16(fragment.count) + fragment
        }
        return output
    }
}
