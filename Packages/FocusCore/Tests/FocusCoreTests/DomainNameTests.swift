import Testing
@testable import FocusCore

@Suite("DomainName.normalize")
struct DomainNameTests {
    @Test("大文字・前後の空白・末尾のドットを正規化する", arguments: [
        ("YouTube.com", "youtube.com"),
        ("  www.youtube.com \n", "www.youtube.com"),
        ("youtube.com.", "youtube.com"),
        ("WWW.YOUTUBE.COM.", "www.youtube.com"),
    ])
    func basic(input: String, expected: String) throws {
        #expect(try DomainName.normalize(input) == expected)
    }

    @Test("URL を貼り付けた場合はホスト名だけを取り出す", arguments: [
        ("https://www.youtube.com/watch?v=abc", "www.youtube.com"),
        ("http://youtube.com", "youtube.com"),
        ("youtube.com/shorts/xyz", "youtube.com"),
        ("https://user:pass@example.com:8443/path", "example.com"),
        ("example.com:443", "example.com"),
        ("https://example.com#top", "example.com"),
    ])
    func url(input: String, expected: String) throws {
        #expect(try DomainName.normalize(input) == expected)
    }

    @Test("国際化ドメイン名は Punycode（xn--）に変換する", arguments: [
        ("日本語.jp", "xn--wgv71a119e.jp"),
        ("ドメイン名例.JP", "xn--eckwd4c7cu47r2wf.jp"),
        ("Bücher.example", "xn--bcher-kva.example"),
        // 全角英数字は半角に揃える（NFKC）
        ("ＹｏｕＴｕｂｅ．ｃｏｍ", "youtube.com"),
        // 和文の句点も区切りとして扱う（IDNA の区切り文字）
        ("日本語。jp", "xn--wgv71a119e.jp"),
    ])
    func idn(input: String, expected: String) throws {
        #expect(try DomainName.normalize(input) == expected)
    }

    @Test("すでに Punycode のラベルはそのまま扱う")
    func alreadyPunycode() throws {
        #expect(try DomainName.normalize("XN--WGV71A119E.jp") == "xn--wgv71a119e.jp")
    }

    @Test("不正な入力はエラーにする", arguments: [
        ("", DomainNameError.empty),
        ("   ", DomainNameError.empty),
        ("https://", DomainNameError.empty),
        ("you tube.com", DomainNameError.invalidCharacter),
        ("youtube!.com", DomainNameError.invalidCharacter),
        ("2001:db8::1", DomainNameError.invalidCharacter),
        ("youtube..com", DomainNameError.emptyLabel),
        (".youtube.com", DomainNameError.emptyLabel),
        ("-youtube.com", DomainNameError.invalidHyphen),
        ("youtube-.com", DomainNameError.invalidHyphen),
        (String(repeating: "a", count: 64) + ".com", DomainNameError.labelTooLong),
        (Array(repeating: String(repeating: "a", count: 63), count: 4).joined(separator: "."), DomainNameError.nameTooLong),
    ])
    func invalid(input: String, expected: DomainNameError) {
        #expect(throws: expected) {
            try DomainName.normalize(input)
        }
    }

    @Test("63 文字のラベルと 253 文字の名前は許可する")
    func boundaries() throws {
        let label63 = String(repeating: "a", count: 63)
        #expect(try DomainName.normalize(label63 + ".com") == label63 + ".com")

        // 63 + 1 + 63 + 1 + 63 + 1 + 61 = 253
        let name253 = [label63, label63, label63, String(repeating: "b", count: 61)].joined(separator: ".")
        #expect(name253.count == 253)
        #expect(try DomainName.normalize(name253) == name253)
    }
}
