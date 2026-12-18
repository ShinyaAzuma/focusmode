# focusmode

有効にすると、指定した Web サイト（例: YouTube）を閲覧できなくする macOS 専用のオープンソースアプリです。

> [!NOTE]
> 開発中です。メニューバーからブロックリストの編集と集中セッションの開始・停止ができますが、通信のブロックはまだ動作しません。

## 仕組み

macOS の [Network Extension](https://developer.apple.com/documentation/networkextension) を System Extension として使い、Mac 全体の通信を判定します。ブラウザ拡張と違い、Safari・Chrome・Firefox などブラウザを問わず効きます。

| 構成要素 | 役割 |
|---|---|
| `FocusMode.app` | メニューバー常駐アプリ。ブロックリストの編集、オン/オフ、タイマー |
| 通信フィルタ（`NEFilterDataProvider`） | 接続先のホスト名や TLS の SNI を見て、ブロック対象の通信を遮断 |
| DNS プロキシ（`NEDNSProxyProvider`） | 名前解決の段階でもブロックし、抜け道を減らす |
| `FocusCore`（Swift Package） | ドメイン照合などの純粋なロジック。テストはここに集める |

## 既知の制約

- **改ざん対策ではありません。** 管理者権限があれば、システム設定から拡張を外して解除できます。自分を律するための道具として設計しています。
- **Encrypted Client Hello（ECH）が使われると SNI で判定できません。** DNS 段階のブロックで補います。
- 有効にする前から開いている接続は、しばらく通信を続ける場合があります。該当するタブを再読み込みしてください。

## 開発

### 必要なもの

- macOS 14 以降
- Xcode（最新版）
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）
- Apple Developer Program のアカウント（System Extension の署名に必要）

### セットアップ

```sh
# 署名に使う Team ID を設定（このファイルはコミットされません）
cp Config/Local.xcconfig.example Config/Local.xcconfig
$EDITOR Config/Local.xcconfig

# Xcode プロジェクトを生成
xcodegen generate
open FocusMode.xcodeproj
```

`.xcodeproj` は `project.yml` から生成するため、リポジトリには含めていません。設定を変えるときは `project.yml` を編集してください。

### テスト

```sh
cd Packages/FocusCore
swift test
```

## ライセンス

[MIT](LICENSE)
