import Foundation

/// アプリが保存する設定です。
public struct FocusSettings: Codable, Equatable, Sendable {
    /// ブロックリストのパターン文字列です（正規化済み）。
    public var patterns: [String]
    public var session: FocusSession?

    public init(patterns: [String], session: FocusSession?) {
        self.patterns = patterns
        self.session = session
    }
}

/// 設定の保存先です。テストではメモリ上のものに差し替えます。
@MainActor
public protocol SettingsStore: AnyObject {
    func load() -> FocusSettings?
    func save(_ settings: FocusSettings)
}

/// UserDefaults に JSON で保存する設定ストアです。
@MainActor
public final class UserDefaultsSettingsStore: SettingsStore {
    public static let key = "settings"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// 保存された設定を返します。ない場合や壊れている場合は nil です。
    public func load() -> FocusSettings? {
        guard let data = defaults.data(forKey: Self.key) else { return nil }
        return try? Self.decoder.decode(FocusSettings.self, from: data)
    }

    public func save(_ settings: FocusSettings) {
        guard let data = try? Self.encoder.encode(settings) else { return }
        defaults.set(data, forKey: Self.key)
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }
}
