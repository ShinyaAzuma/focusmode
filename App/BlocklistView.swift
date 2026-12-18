import FocusCore
import SwiftUI

/// ブロックリストを編集するウィンドウです。
struct BlocklistView: View {
    let controller: FocusController

    @State private var input = ""
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("youtube.com や *.example.com、URL も可", text: $input)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                Button("追加", action: add)
                    .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            if let message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text("プリセット:")
                    .foregroundStyle(.secondary)
                ForEach(BlocklistPreset.all) { preset in
                    Button("\(preset.name) を追加") {
                        let added = controller.applyPreset(preset)
                        message = "\(preset.name) のルールを \(added) 件追加しました"
                    }
                    .disabled(controller.blocklist.contains(preset))
                }
            }

            List {
                ForEach(controller.blocklist.rules, id: \.self) { rule in
                    HStack {
                        Text(rule.pattern)
                            .font(.body.monospaced())
                        Spacer()
                        Text(rule.scope == .subdomainsOnly ? "サブドメインのみ" : "サブドメインを含む")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button {
                            remove(rule)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .disabled(controller.isLocked)
                        .help(controller.isLocked ? "ロック中は削除できません" : "削除")
                    }
                }
            }
            .frame(minHeight: 240)
            .overlay {
                if controller.blocklist.rules.isEmpty {
                    Text("ブロックするサイトがまだありません")
                        .foregroundStyle(.secondary)
                }
            }

            if controller.isLocked {
                Label("ロック中は、終了時刻までルールを削除できません", systemImage: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(width: 480)
    }

    private func add() {
        do {
            let rule = try controller.addRule(input)
            message = "\(rule.pattern) を追加しました"
            input = ""
        } catch {
            message = error.localizedMessage
        }
    }

    private func remove(_ rule: DomainRule) {
        do {
            try controller.removeRule(rule)
            message = nil
        } catch {
            message = error.localizedMessage
        }
    }
}

extension BlocklistError {
    var localizedMessage: String {
        switch self {
        case .duplicate:
            "すでに追加されています"
        case .invalid(.invalidWildcard):
            "* はパターンの先頭に「*.」の形でだけ使えます"
        case .invalid(.tooBroad):
            "「com」のようなトップレベルドメインだけは指定できません"
        case .invalid(.invalidDomain):
            "ドメイン名として読み取れません"
        }
    }
}
