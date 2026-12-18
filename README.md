# focusmode

有効にすると、指定した Web サイト（例: YouTube）を閲覧できなくする macOS 専用のオープンソースアプリです。

> [!NOTE]
> 開発中です。通信フィルタによるブロックは実装済みですが、DNS 段階のブロックとロックモードの画面はまだありません。

## 仕組み

macOS の [Network Extension](https://developer.apple.com/documentation/networkextension) を System Extension として使い、Mac 全体の通信を判定します。ブラウザ拡張と違い、Safari・Chrome・Firefox などブラウザを問わず効きます。

| 構成要素 | 役割 |
|---|---|
| `FocusMode.app` | メニューバー常駐アプリ。ブロックリストの編集、オン/オフ、タイマー |
| 通信フィルタ（`NEFilterDataProvider`） | 接続先のホスト名や TLS の SNI を見て、ブロック対象の通信を遮断 |
| DNS プロキシ（`NEDNSProxyProvider`） | 名前解決の段階でもブロックし、抜け道を減らす |
| `FocusCore`（Swift Package） | ドメイン照合などの純粋なロジック。テストはここに集める |

### 通信の判定

集中中だけ、次の順で判定します。集中していないときは、すべての通信を通します。

1. 接続先のホスト名がわかる通信（Network.framework や URLSession を使うアプリ）は、ホスト名をルールと照合します
2. ホスト名がわからない UDP 443 番（QUIC / HTTP/3）は遮断します。ブラウザは TCP に切り替えるため、次の方法で判定できるようになります
3. ホスト名がわからない TCP は、送信データの先頭（TLS の ClientHello）を覗き、SNI をルールと照合します
4. それでも接続先がわからない通信は通します

アプリから渡された設定が読めない場合は、直前に読めた設定を使い続けます。一度も読めていなければ何もブロックしません。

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

`.xcodeproj`・`Info.plist`・`.entitlements` は `project.yml` から生成するため、リポジトリには含めていません。設定を変えるときは `project.yml` を編集してください。

### 通信フィルタを実機で試す

System Extension は、署名したアプリを「アプリケーション」フォルダに置いたときだけ有効にできます。

1. Xcode で `FocusMode` スキームをビルドし、できた `FocusMode.app` を `/Applications` にコピーして起動します
2. メニューバーの 👁 → 「通信フィルタを有効にする」を押します
3. システム設定 → 一般 → ログイン項目と機能拡張 → ネットワーク機能拡張 で focusmode を許可します
4. 「ネットワークコンテンツのフィルタリング」の確認ダイアログで「許可」を押します
5. ブロックリストに YouTube のプリセットを追加し、集中を始めます

拡張のログは次のコマンドで確認できます。

```sh
log stream --predicate 'subsystem == "io.github.shinyaazuma.focusmode.filter"' --level debug
```

開発中は `systemextensionsctl list` で拡張の状態を確認できます。拡張を入れ直したいときは、アプリを再度起動して「有効にする」を押すと置き換わります。

### テスト

```sh
cd Packages/FocusCore
swift test
```

## ライセンス

[MIT](LICENSE)
