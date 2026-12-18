import FocusCore
import Foundation
import NetworkExtension
import Observation
import os
import SystemExtensions

/// 通信フィルタ（System Extension）の有効化と、設定の受け渡しを担当します。
///
/// 1. `OSSystemExtensionRequest` で拡張をインストールする（初回はシステム設定での許可が必要）
/// 2. `NEFilterManager` にフィルタの設定を保存して有効にする（初回は許可のダイアログが出る）
/// 3. 以降は設定が変わるたびに `vendorConfiguration` を保存し、拡張に伝える
@MainActor
@Observable
final class FilterManager: FilterConfigSink {
    enum Status: Equatable {
        case checking
        case notEnabled
        case activating
        case needsApproval
        case enabled
        case failed(String)
    }

    private(set) var status: Status = .checking

    @ObservationIgnored private let logger = Logger(subsystem: FocusCore.appBundleIdentifier, category: "filter-manager")
    @ObservationIgnored private var latestConfig: FilterConfig?
    @ObservationIgnored private var activationDelegate: ActivationDelegate?
    /// NEFilterManager への保存を 1 つずつ順に行うため、直前の保存を待つ
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    init() {
        NotificationCenter.default.addObserver(
            forName: .NEFilterConfigurationDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshStatus()
            }
        }
    }

    // MARK: - FilterConfigSink

    func apply(_ config: FilterConfig) {
        latestConfig = config
        guard status == .enabled else { return }
        save(enable: false)
    }

    // MARK: - 状態の確認

    /// 保存済みのフィルタ設定から、有効かどうかを確認します。
    func refreshStatus() {
        Task {
            let manager = NEFilterManager.shared()
            do {
                try await manager.loadFromPreferences()
            } catch {
                status = .failed("フィルタの設定を読み込めません: \(error.localizedDescription)")
                return
            }
            guard manager.providerConfiguration != nil, manager.isEnabled else {
                if status != .activating, status != .needsApproval {
                    status = .notEnabled
                }
                return
            }
            let wasEnabled = status == .enabled
            status = .enabled
            if !wasEnabled {
                save(enable: false)
            }
        }
    }

    // MARK: - 有効化

    /// 拡張をインストールし、フィルタを有効にします。
    func enable() {
        status = .activating
        let delegate = ActivationDelegate { [weak self] result in
            self?.handleActivation(result)
        }
        activationDelegate = delegate

        let request = OSSystemExtensionRequest.activationRequest(
            forExtensionWithIdentifier: FocusCore.filterExtensionBundleIdentifier,
            queue: .main
        )
        request.delegate = delegate
        OSSystemExtensionManager.shared.submitRequest(request)
    }

    private func handleActivation(_ result: ActivationDelegate.Result) {
        switch result {
        case .needsUserApproval:
            status = .needsApproval
        case .completed:
            logger.info("拡張を有効にしました")
            save(enable: true)
        case .willCompleteAfterReboot:
            status = .failed("拡張を有効にするには、Mac を再起動してください")
        case let .failed(error):
            logger.error("拡張を有効にできません: \(error.localizedDescription, privacy: .public)")
            status = .failed(Self.message(for: error))
        }
    }

    /// NEFilterManager にフィルタの設定を保存します。
    /// - Parameter enable: true なら、フィルタの設定を新しく作って有効にします。
    private func save(enable: Bool) {
        let previous = saveTask
        saveTask = Task {
            await previous?.value
            await performSave(enable: enable)
        }
    }

    private func performSave(enable: Bool) async {
        let manager = NEFilterManager.shared()
        do {
            try await manager.loadFromPreferences()

            if enable || manager.providerConfiguration == nil {
                let configuration = NEFilterProviderConfiguration()
                configuration.filterSockets = true
                configuration.filterPackets = false
                configuration.filterDataProviderBundleIdentifier = FocusCore.filterExtensionBundleIdentifier
                manager.providerConfiguration = configuration
                manager.localizedDescription = "focusmode"
            }
            if enable {
                manager.isEnabled = true
            }
            if let latestConfig {
                manager.providerConfiguration?.vendorConfiguration = try latestConfig.vendorConfiguration()
            }

            try await manager.saveToPreferences()
            if manager.isEnabled {
                status = .enabled
            }
        } catch {
            logger.error("フィルタの設定を保存できません: \(error.localizedDescription, privacy: .public)")
            status = .failed("フィルタの設定を保存できません: \(error.localizedDescription)")
        }
    }

    private static func message(for error: Error) -> String {
        let nsError = error as NSError
        guard nsError.domain == OSSystemExtensionErrorDomain,
              let code = OSSystemExtensionError.Code(rawValue: nsError.code)
        else {
            return "拡張を有効にできません: \(error.localizedDescription)"
        }
        switch code {
        case .unsupportedParentBundleLocation:
            return "アプリを「アプリケーション」フォルダに移動してから、もう一度お試しください"
        case .authorizationRequired, .requestCanceled:
            return "拡張が許可されませんでした。もう一度お試しください"
        case .codeSignatureInvalid, .validationFailed:
            return "拡張の署名を確認できません。署名済みのアプリを使ってください"
        default:
            return "拡張を有効にできません: \(error.localizedDescription)"
        }
    }
}

/// `OSSystemExtensionRequest` の結果を受け取り、メインスレッドで通知します。
private final class ActivationDelegate: NSObject, OSSystemExtensionRequestDelegate {
    enum Result {
        case needsUserApproval
        case completed
        case willCompleteAfterReboot
        case failed(Error)
    }

    private let handler: @MainActor (Result) -> Void

    init(handler: @escaping @MainActor (Result) -> Void) {
        self.handler = handler
    }

    private func report(_ result: Result) {
        // リクエストは queue: .main で出しているため、メインスレッドで呼ばれる
        let handler = handler
        let result = result
        MainActor.assumeIsolated {
            handler(result)
        }
    }

    func request(
        _ request: OSSystemExtensionRequest,
        actionForReplacingExtension existing: OSSystemExtensionProperties,
        withExtension ext: OSSystemExtensionProperties
    ) -> OSSystemExtensionRequest.ReplacementAction {
        // 開発中やアップデート時は、同梱している拡張に置き換える
        .replace
    }

    func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
        report(.needsUserApproval)
    }

    func request(_ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
        switch result {
        case .completed: report(.completed)
        case .willCompleteAfterReboot: report(.willCompleteAfterReboot)
        @unknown default: report(.completed)
        }
    }

    func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
        report(.failed(error))
    }
}
