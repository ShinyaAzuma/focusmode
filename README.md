# focusmode

有効にすると、指定した Web サイト（例: YouTube）を閲覧できなくする macOS 専用のオープンソースアプリです。

## インストール

macOS 15 以降で動きます。[Releases](https://github.com/ShinyaAzuma/focusmode/releases) から DMG をダウンロードし、`FocusMode.app` を「アプリケーション」フォルダに入れてください。Homebrew でも入れられます。

```sh
brew tap shinyaazuma/focusmode https://github.com/ShinyaAzuma/focusmode
brew install --cask focusmode
```

初回は、メニューバーの 👁 →「通信フィルタを有効にする」を押し、システム設定で機能拡張を許可してください（「通信フィルタを実機で試す」の手順 2〜4 と同じです）。

### アンインストール

Finder で `FocusMode.app` をゴミ箱に入れると、macOS が機能拡張も取り除きます。`brew uninstall --cask focusmode` だけでは機能拡張が残るため、先に Finder から削除してください。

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

### DNS 段階のブロック

同じ拡張の中で DNS プロキシも動かし、システムの名前解決を中継します。集中中は、ブロック対象の名前に NXDOMAIN（名前が存在しない）を返すため、接続そのものが始まりません。通信フィルタだけでは防ぎきれない、すでに張られた接続の流用（HTTP/2 の接続共有）や、SNI が暗号化される ECH への対策です。判定は通信フィルタが読み込んだものをプロセス内で共有します。

- UDP の問い合わせだけを判定します。TCP の問い合わせは判定せずにそのまま中継します
- Firefox が既定の DNS over HTTPS を使わないよう、[`use-application-dns.net`](https://support.mozilla.org/kb/canary-domain-use-application-dnsnet) には集中中でなくても常に NXDOMAIN を返します

### ロックモード

集中を始めるときに「ロックする」を選ぶと、終了時刻まで次の操作ができなくなります。ロックできるのは 24 時間までで、始める前に確認を挟みます。

- 集中をやめる、終了時刻を早める
- ブロックリストからルールを削除する（追加はできます）

アプリの保存データを書き換えても解除できないよう、拡張側もロック状態を自分のコンテナに保存し、終了時刻まではブロックをゆるめる設定変更（停止・短縮・ルールの削除）を無視します。拡張や Mac を再起動しても、保存した内容で守り続けます。

## 既知の制約

- **改ざん対策ではありません。** ロック中でも、管理者権限があればシステム設定から拡張を外して解除できます。自分を律するための道具として設計しています。
- アプリの保存データを書き換えた場合、拡張はロックを守り続けますが、メニューバーの表示は「集中していません」になることがあります。
- **Encrypted Client Hello（ECH）が使われると SNI で判定できません。** DNS 段階のブロックで補います。
- **ブラウザ独自の DNS over HTTPS は DNS プロキシを通りません。** その場合は通信フィルタ（SNI）だけで判定します。
- 有効にする前から開いている接続は、しばらく通信を続ける場合があります。該当するタブを再読み込みしてください。

## 開発

### 必要なもの

- macOS 15 以降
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
4. 「ネットワークコンテンツのフィルタリング」と「プロキシ構成の追加」の確認ダイアログで、それぞれ「許可」を押します
5. ブロックリストに YouTube のプリセットを追加し、集中を始めます

拡張のログは次のコマンドで確認できます。

```sh
log stream --predicate 'subsystem == "io.github.shinyaazuma.focusmode.filter"' --level debug
```

開発中は `systemextensionsctl list` で拡張の状態を確認できます。拡張を入れ直したいときは、アプリを再度起動して「有効にする」を押すと置き換わります。

### テスト

```sh
# ロジック（FocusCore）
cd Packages/FocusCore && swift test

# リリース用スクリプト
scripts/tests/run.sh
```

## リリース

`v1.2.3` 形式のタグを push すると、GitHub Actions（`.github/workflows/release.yml`）が次を行います。

1. Developer ID で署名してアーカイブし、配布用に書き出す（Network Extension の entitlement が `*-systemextension` になっていることを確かめる）
2. アプリを公証し、DMG を作って署名・公証する
3. GitHub Release を作り、DMG を添付する
4. `Casks/focusmode.rb` を新しいバージョンに更新する PR を作る

```sh
git tag v0.1.0
git push origin v0.1.0
```

### 事前の準備

リポジトリの Settings → Environments に `release` 環境を作り、次のシークレットを登録します。承認者を設定すると、公開前に人の確認を挟めます。

| シークレット | 内容 |
|---|---|
| `TEAM_ID` | Apple Developer の Team ID |
| `DEVELOPER_ID_P12_BASE64` | Developer ID Application 証明書（秘密鍵つき .p12）を `base64` したもの |
| `DEVELOPER_ID_P12_PASSWORD` | .p12 のパスワード |
| `APP_PROFILE_BASE64` | `io.github.shinyaazuma.focusmode` 用の Developer ID プロビジョニングプロファイルを `base64` したもの |
| `FILTER_PROFILE_BASE64` | `io.github.shinyaazuma.focusmode.filter` 用の Developer ID プロビジョニングプロファイルを `base64` したもの |
| `ASC_KEY_ID` / `ASC_ISSUER_ID` | 公証に使う App Store Connect API キーの ID と Issuer ID |
| `ASC_KEY_P8_BASE64` | App Store Connect API キー（.p8）を `base64` したもの |

- 2 つの App ID には Network Extensions（Content Filter・DNS Proxy）を、アプリの App ID には System Extension も有効にしてください。App Group は Team ID で始まる形式（`<Team ID>.io.github.shinyaazuma.focusmode`）のため、macOS ではポータルでの登録は不要です
- cask を更新する PR を作るため、Settings → Actions → General の「Allow GitHub Actions to create and approve pull requests」を有効にしてください

## ライセンス

[MIT](LICENSE)
