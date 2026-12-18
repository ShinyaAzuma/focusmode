/// アプリ本体と System Extension の両方から参照する共通定義です。
public enum FocusCore {
    /// メニューバーアプリのバンドル ID です。
    public static let appBundleIdentifier = "io.github.shinyaazuma.focusmode"

    /// 通信フィルタ（System Extension）のバンドル ID です。
    /// System Extension のバンドル ID はアプリのバンドル ID を接頭辞に持つ必要があります。
    public static let filterExtensionBundleIdentifier = appBundleIdentifier + ".filter"
}
