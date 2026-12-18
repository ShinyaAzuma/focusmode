import Testing
@testable import FocusCore

@Suite("Punycode")
struct PunycodeTests {
    @Test("RFC 3492 と既知の IDN の変換例に一致する", arguments: [
        ("bücher", "bcher-kva"),
        ("münchen", "mnchen-3ya"),
        ("日本語", "wgv71a119e"),
        ("ドメイン名例", "eckwd4c7cu47r2wf"),
        // RFC 3492 7.1 (L): 大文字と ASCII を含む例
        ("3年B組金八先生", "3B-ww4c5e180e575a65lsy2b"),
    ])
    func encode(input: String, expected: String) {
        #expect(Punycode.encode(input) == expected)
    }

    @Test("ASCII だけのラベルは末尾にハイフンが付く")
    func asciiOnly() {
        #expect(Punycode.encode("abc") == "abc-")
    }
}
