import FocusCore
import Foundation
import os

/// ロック状態を拡張のコンテナに保存します。
///
/// 拡張は root として動き、保存先はアプリから書き換えられない場所になります。
/// 拡張や Mac が再起動しても、ロックの終了時刻までは保存した内容で守ります。
struct LockStore {
    private let logger = Logger(subsystem: FocusCore.filterExtensionBundleIdentifier, category: "lock")
    private let fileURL: URL

    init(fileManager: FileManager = .default) {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        fileURL = base.appending(path: "focusmode/lock.json")
    }

    func load() -> LockState? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        do {
            return try LockState(encoded: data)
        } catch {
            logger.error("保存したロック状態を読めません: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    func save(_ lock: LockState?) {
        do {
            if let lock {
                try FileManager.default.createDirectory(
                    at: fileURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try lock.encoded().write(to: fileURL, options: .atomic)
            } else if FileManager.default.fileExists(atPath: fileURL.path) {
                try FileManager.default.removeItem(at: fileURL)
            }
        } catch {
            logger.error("ロック状態を保存できません: \(error.localizedDescription, privacy: .public)")
        }
    }
}
