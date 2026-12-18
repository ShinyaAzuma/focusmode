import Testing
@testable import FocusCore

@Suite("FocusCore")
struct FocusCoreTests {
    @Test("拡張とアプリで共有する識別子が定義されている")
    func identifiers() {
        #expect(FocusCore.appBundleIdentifier == "io.github.shinyaazuma.focusmode")
        #expect(FocusCore.filterExtensionBundleIdentifier == "io.github.shinyaazuma.focusmode.filter")
        #expect(FocusCore.filterExtensionBundleIdentifier.hasPrefix(FocusCore.appBundleIdentifier + "."))
    }
}
