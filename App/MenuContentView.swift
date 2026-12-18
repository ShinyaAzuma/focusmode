import FocusCore
import SwiftUI

/// メニューバーのアイコンを押したときに開くパネルです。
struct MenuContentView: View {
    let controller: FocusController
    let filter: FilterManager

    @Environment(\.openWindow) private var openWindow
    @State private var errorMessage: String?
    /// ロックして始めるか
    @State private var lockEnabled = false
    /// 好きな長さで始めるときの分数
    @State private var customMinutes = 90
    /// ロックして始める前の確認中の時間（秒）
    @State private var pendingLockDuration: TimeInterval?

    /// 選べる集中時間です。nil は「止めるまで」。
    private static let durations: [(label: String, seconds: TimeInterval?)] = [
        ("25 分", 25 * 60),
        ("50 分", 50 * 60),
        ("2 時間", 2 * 60 * 60),
        ("止めるまで", nil),
    ]
    private static let maxCustomMinutes = Int(FocusSessionState.maxLockedDuration / 60)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                status
            }

            Divider()

            HStack {
                Text("\(controller.blocklist.rules.count) 件のルール")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("ブロックリストを編集…") {
                    openWindow(id: WindowID.blocklist)
                    NSApplication.shared.activate()
                }
            }

            FilterStatusView(filter: filter)

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Divider()

            Button("focusmode を終了") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .padding(16)
        .frame(width: 300)
    }

    @ViewBuilder
    private var status: some View {
        if controller.isFocusing {
            focusingStatus
        } else if let pendingLockDuration {
            lockConfirmation(duration: pendingLockDuration)
        } else {
            idleStatus
        }
    }

    private var focusingStatus: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(
                controller.isLocked ? "集中中（ロック中）" : "集中中",
                systemImage: controller.isLocked ? "lock.fill" : "eye.slash.fill"
            )
            .font(.headline)
            if let remaining = controller.remaining {
                Text("残り \(Duration.seconds(remaining.rounded(.up)).formatted(.time(pattern: .hourMinuteSecond)))")
                    .monospacedDigit()
            } else {
                Text("止めるまで続きます")
            }
            if controller.isLocked {
                if let endsAt = controller.sessionState.session?.endsAt {
                    Text("\(endsAt.formatted(date: .omitted, time: .shortened)) まで止められません")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Button("集中をやめる") {
                    perform { try controller.stopFocus() }
                }
                .disabled(!controller.canStopFocus)
            }
        }
    }

    private var idleStatus: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("集中していません", systemImage: "eye")
                .font(.headline)

            Toggle("ロックする（終了時刻まで止められない）", isOn: $lockEnabled)
                .toggleStyle(.checkbox)

            HStack {
                ForEach(Self.durations, id: \.label) { option in
                    Button(option.label) {
                        start(duration: option.seconds)
                    }
                    // ロックには終了時刻が必要
                    .disabled(lockEnabled && option.seconds == nil)
                }
            }

            HStack {
                Stepper("\(customMinutes) 分", value: $customMinutes, in: 5...Self.maxCustomMinutes, step: 5)
                    .monospacedDigit()
                Button("この時間で始める") {
                    start(duration: TimeInterval(customMinutes * 60))
                }
            }

            if controller.blocklist.rules.isEmpty {
                Text("先にブロックリストにサイトを追加してください")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .disabled(controller.blocklist.rules.isEmpty)
    }

    /// ロックは取り消せないため、始める前に確認する
    private func lockConfirmation(duration: TimeInterval) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("ロックして始めますか？", systemImage: "lock.fill")
                .font(.headline)
            Text("\(Duration.seconds(duration).formatted(.units(allowed: [.hours, .minutes], width: .wide))) のあいだ、集中をやめることもルールを削除することもできません。")
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("ロックして始める") {
                    pendingLockDuration = nil
                    perform { try controller.startFocus(duration: duration, locked: true) }
                }
                .keyboardShortcut(.defaultAction)
                Button("やめる") {
                    pendingLockDuration = nil
                }
                .keyboardShortcut(.cancelAction)
            }
        }
    }

    private func start(duration: TimeInterval?) {
        if lockEnabled, let duration {
            pendingLockDuration = duration
        } else {
            perform { try controller.startFocus(duration: duration) }
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            errorMessage = nil
        } catch let error as FocusSessionError {
            errorMessage = error.localizedMessage
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

extension FocusSessionError {
    var localizedMessage: String {
        switch self {
        case .alreadyActive: "すでに集中中です"
        case .notActive: "集中していません"
        case .invalidDuration: "時間が正しくありません"
        case .lockRequiresDuration: "ロックするには時間を決めてください"
        case .lockTooLong: "ロックできるのは 24 時間までです"
        case .locked: "ロック中のため、終了時刻まで変更できません"
        }
    }
}

/// 通信フィルタ（System Extension）の状態と、有効にするボタンです。
struct FilterStatusView: View {
    let filter: FilterManager

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch filter.status {
            case .checking:
                Label("通信フィルタを確認中…", systemImage: "hourglass")
            case .enabled:
                Label("通信フィルタ: 有効", systemImage: "checkmark.shield.fill")
                    .foregroundStyle(.green)
            case .notEnabled:
                Label("通信フィルタ: 無効", systemImage: "shield.slash")
                Text("有効にしないと、集中中でもサイトはブロックされません")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("通信フィルタを有効にする", action: filter.enable)
            case .activating:
                Label("通信フィルタを有効にしています…", systemImage: "hourglass")
            case .needsApproval:
                Label("許可が必要です", systemImage: "exclamationmark.shield")
                    .foregroundStyle(.orange)
                Text("システム設定 → 一般 → ログイン項目と機能拡張 → ネットワーク機能拡張 で focusmode を許可してください")
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            case let .failed(message):
                Label("通信フィルタ: エラー", systemImage: "xmark.shield")
                    .foregroundStyle(.red)
                Text(message)
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                Button("もう一度試す", action: filter.enable)
            }
        }
    }
}
