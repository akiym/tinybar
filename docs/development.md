# 開発

ビルドと配布の全体像は [README](../README.md) の「Build」。ここでは開発中に使う手順を書く。
agent 向けの指示(サンドボックスで検証できること、Mac のテスト結果の読み方)は [AGENTS.md](../AGENTS.md)。

## ライセンス本文の同梱

`tinybar.app` には `LICENSE` と、SwiftPM 依存のライセンス本文を `Contents/Resources/ThirdPartyLicenses/` に同梱する
(`scripts/third-party-licenses.sh` が集める)。同梱の `safeeval.py` は pwntools(MIT)由来で、ライセンスはファイルの先頭に持っている。

Release には、同じ `Package.resolved` から作った SBOM(`tinybar-<tag>.spdx.json`、SPDX 2.3)も付ける。
`python3 -I scripts/sbom.py build/tinybar.spdx.json` で手元でも作れる。ライセンスの識別子は `Package.resolved` に無く、
スクリプトの中の表に持っている。依存を足すと表に無い名前で止まるので、表に足す(CI の `swift-macos` も同じスクリプトを回す)。
`safeeval.py` のようにソースに写して同梱するものは `Package.resolved` に出ないので、同じスクリプトの `VENDORED` に書く。

## 構成

- `Sources/TinybarCore`: AppKit に依存しない部分。Linux でもビルド・テストできる。
- `Sources/tinybar`: AppKit / SwiftUI のアプリ本体と CLI(`reload` / `accessibility` / `secret`)。macOS でしかビルドできない。
- `Tests/TinybarCoreTests`: Core のテスト。
- `Tests/TinybarAppTests`: AppKit 層の結合テストと、ビルド済みの `tinybar` を起動する e2e(`E2E/`)。macOS でだけ回る。

`Package.swift` は macOS のときだけアプリ側のターゲットを足すので、Linux では Core とそのテストだけが対象になる。
`platforms` が macOS 27 なので、macOS でのビルドには macOS 27 SDK を持つ Xcode 27(Swift 6.4)が要る。

## 開発ビルド

`scripts/dev.sh` は先に `scripts/bundle.sh` で `build/tinybar.app.next` に組み立ててから、起動中の tinybar を止めて
入れ替え、`open` する。tinybar が落ちているのは入れ替えのあいだだけで、ビルドが失敗したら動いている方はそのまま残る。

版は `Sources/TinybarCore/Version.swift` の `Tinybar.version` が正で、`bundle.sh` はそこから `Info.plist` に書く(tagpr が書き換えるので手では触らない)。
開発ビルドも Hardened Runtime で署名する。`CODESIGN_IDENTITY` を指定すると ad-hoc の代わりにその証明書で署名する。lldb を当てるには `com.apple.security.get-task-allow` を付けた
entitlements で署名し直す。

ad-hoc 署名は cdhash がビルドごとに変わるので、Accessibility の許可と Keychain のアクセス許可がビルドのたびに外れる。
Accessibility はシステム設定の一覧にオンのまま残るので気付きにくい。`bundle.sh` は前回の `.app` と署名が変わったときに
`tccutil reset Accessibility com.akiym.tinybar` で古い許可を消すので、次の起動で改めて許可する。
Keychain も署名が変わると別アプリ扱いになり、再ビルドのたびにアクセス確認が出る(GitHub の token に加えて
データの暗号化鍵も Keychain にあるので、起動直後にも出る)。
普段使いのビルドはリリースと同じ Developer ID で署名しておくと、どちらも残る:

```sh
op run --env-file=gh-infra.env -- scripts/dev.sh
```

`dev.sh` は `ENV_MACOS_CERTIFICATE_P12` / `ENV_MACOS_CERTIFICATE_PASSWORD` があれば release workflow の macos job と
同じ手順で p12 を一時 Keychain に入れて署名し、終わると Keychain の検索リストを元に戻して一時 Keychain を消す。
notarize はしない(`--timestamp` も付けない)。bundle ID も署名もリリース版と同じになるので、`~/Applications` に入れた
版と許可を共有する。ad-hoc から切り替えた最初の 1 回だけは署名要件が変わるので、`bundle.sh` が Accessibility の許可を
リセットする。

## テスト

Linux では `TinybarCore` がビルドでき、`swift test` でそのテストが回る。

macOS では AppKit 層の結合テストと、ビルド済みの `tinybar` を起動する e2e も走る。e2e は実行ファイルを起動するだけなので先にビルドしておく。

```sh
swift build && swift test
```

e2e は実物の `tinybar` を短時間起動する。起動時に `TINYBAR_TEST_ROOT=<dir>`(`/tmp/tb-<乱数>`)を渡し、設定(`<dir>/config`)・
データ(`<dir>/data`)・Keychain の service(`com.akiym.tinybar.test`)をまとめてテスト用に切り替える。このときデータの
暗号化鍵はプロセス内で使い捨て、アラートは stderr に `alert: <title>: <message>` の 1 行で出し、Accessibility の
許可ダイアログも出さない。それでも実行中は既定のグローバルホットキーを登録し、実際のペーストボードも監視する。

### scripts/test-mac.sh

同じことを `swift build --build-tests` → `swift test --skip-build` で回しつつ、全ログと失敗の要約を
`.mac-test/<時刻>/`(`latest` が最新。gitignore 済み)に残す。引数は `swift test` にそのまま渡る
(`scripts/test-mac.sh --filter E2ETests`)。`TIMEOUT`(既定 900 秒)を超えたらプロセス一覧とスタックを
`hang/` に落として止める。CI の `swift-macos` も同じスクリプトを回し、落ちたら `.mac-test/` を artifact に上げる。

- `report.txt` — 結果(PASS / TEST FAILED / TEST BUILD FAILED / BUILD FAILED / TIMEOUT)、commit と
  dirty なファイル、コンパイルエラー、落ちたテストの `✘ ... recorded an issue at file:line` と `↳` の
  続き行、クラッシュの痕跡、末尾 30 行。たいていこれだけで原因が分かる
- `build.log` / `test.log` — 全文。`junit*.xml` — テストの結果
- `hang/` — TIMEOUT のときだけ。`ps.txt` と、各プロセスの `<pid>.txt`(ps)/`<pid>.sample.txt`(スタック)/
  `<pid>.lsof.txt`(開いている fd)。`report.txt` の「started but not finished」に止まっているテスト名が出る
- 同じ症状が前にもあったかは `grep -l '<文言>' .mac-test/*/report.txt`

## format と lint

見た目は `swift format`(ツールチェーン同梱、設定は `.swift-format`)、書き方は SwiftLint(`.swiftlint.yml`、
テストだけ `Tests/.swiftlint.yml` で長さの上限を外している)で検査する。SwiftLint 側は swift-format と重なる見た目の
ルールを切ってあるので、整形の判断は swift-format に寄せる。コードを変えたら整形してから両方を通す。
どちらもソースを読むだけなので、`Sources/tinybar` も Linux で検査できる。

```sh
swift format format --in-place --parallel --recursive Package.swift Sources Tests
swift format lint --strict --parallel --recursive Package.swift Sources Tests
swiftlint lint --strict
```

SwiftLint は CI の `lint` job で版を固定している(`ci.yml` の `SWIFTLINT_VERSION`)。手元も同じ版に揃える。
Mac では `brew install swiftlint`、Linux では Releases の `swiftlint_linux_*.zip` に入っている `swiftlint-static` を使う。
抑止コメント(`// swiftlint:disable:this <rule>`)を使うときは、なぜ避けられないかを隣に書く。

## CI

GitHub Actions(`.github/workflows/ci.yml`)は Linux の `swift:6.4` コンテナで Core のテスト(`swift-linux`)と format・lint(`lint`)、
`xcode-27` runner で AppKit 層のビルド・`scripts/test-mac.sh`・`scripts/bundle.sh`(`swift-macos`)を回す。Swift は Xcode 27 付属の
6.4 と minor を揃えている。macOS 側が落ちたら `.mac-test/` が artifact `mac-test` に上がる。
`swift-macos` はテストの前に `scripts/ci-test-keychain.sh` で使い捨ての keychain を用意する(ユーザーの keychain の検索リストを
書き換えるので、GitHub Actions の外では動かないようにしてある)。

`.github/workflows/workflow-audit.yml`(`audit`)は actions の lockfile と zizmor を検査する。zizmor の指摘は main への push のとき code scanning(Security タブ)にも上がる。`swift-linux`・`lint`・`swift-macos`・`audit` の
4 つの job が main の required status checks になっている。

action は `.github/workflows/actions.lock` で固定している。workflow の `uses:` を足したり版を上げたりしたら `gh actions-lock` を回して lockfile を同じコミットに含める。
zizmor 1.32 以降は lockfile を読んで `unpinned-uses` を判定するので、`uses:` はタグ参照のままでよく、`.github/zizmor.yml` は置いていない。

## リポジトリ設定

ruleset・environment・secrets などのリポジトリ設定は `gh-infra.yaml` で管理している。secrets の値は `gh-infra.env` に
1Password の参照で書き、`op run` で `ENV_*` に注入して反映する。`gh-infra.env` は commit しない(gitignore 済み)ので、
手元に次の形で作る。`scripts/dev.sh` を Developer ID で署名するときも同じファイルを使う。

```sh
ENV_MACOS_CERTIFICATE_P12=op://<vault>/<item>/MACOS_CERTIFICATE_P12
ENV_MACOS_CERTIFICATE_PASSWORD=op://<vault>/<item>/MACOS_CERTIFICATE_PASSWORD
ENV_APPLE_ID=op://<vault>/<item>/APPLE_ID
ENV_APPLE_TEAM_ID=op://<vault>/<item>/APPLE_TEAM_ID
ENV_APPLE_APP_SPECIFIC_PASSWORD=op://<vault>/<item>/APPLE_APP_SPECIFIC_PASSWORD
```

```sh
op run --env-file=gh-infra.env -- gh infra plan gh-infra.yaml
op run --env-file=gh-infra.env -- gh infra apply gh-infra.yaml
```

既にある secret は値を変えても上書きされないので、値を変えたときは `apply` に `--force-secrets` を付ける。

## リリース

リリースは tagpr が回す。main に変更が積まれると tagpr が release PR(`Sources/TinybarCore/Version.swift` と
`CHANGELOG.md` の更新)を作り、merge すると `.github/workflows/release.yml` がタグを打ち、
タグ vs 版の検査 → draft Release 作成 → `build` job が ad-hoc 署名の `tinybar.app` と SBOM を組む →
`macos` job がそれを受け取って署名・notarize・staple した zip を SBOM と一緒に upload → draft 解除、の順に進む。
テストは release PR の CI に任せ、release workflow ではやり直さない。リリースビルドはキャッシュを使わない。

署名鍵と notarize の資格情報に触れるのは `macos` job だけで、この job では第三者の action も SwiftPM のビルドも走らせない
(`scripts/release-mac.sh` に `PREBUILT=1` を渡し、`build` job の成果物に署名するだけにしている)。

- 版は既定で patch が上がる。minor を上げるなら release PR に `tagpr:minor`、major なら `tagpr:major` ラベルを付ける。それ以外の版にするなら release PR の `Version.swift` を書き換える(ラベルより優先される)。
- notarize 失敗などで焼き直すときは release workflow を `workflow_dispatch` で既存のタグを指定して手動実行する(存在しないタグを指定しても checkout で止まるだけ。main に入っていないコミットのタグは verify job が弾く)。
- macos job は environment `release` の secrets を使う。`release` の Deployment branches は `main` に限定している。限定しないと、別ブランチからの `workflow_dispatch` でそのブランチの workflow が environment secrets を使えてしまう。
- `macos` job は environment `release` の Required reviewers(`gh-infra.yaml` の `reviewers`)の承認を待つ。run ページの Review deployments で approve するまで始まらず、`publish` は `macos` に依存するので Release も公開されない。`build` job は承認の前に走るので、ビルドが通ったのを見てから承認できる。
- fork からの PR の workflow は、書き込み権限の無い人のものは毎回承認が要る(`gh-infra.yaml` の `fork_pr_approval: all_external_contributors`)。

### Releases から入れる

`scripts/install-release.sh` は Releases の zip を `gh` で落として `~/Applications/tinybar.app` に入れる。
引数なしで最新、タグを渡すとその版になる。同じ版が入っていれば何もしないので、入れ直すときは `-f` を付ける。
tinybar が起動中なら止めてから実行する。
置き換える前に署名と notarize を検証し、入っている版と Team ID が違えば入れない。
初回(または ad-hoc 署名の開発ビルドが入っているとき)は比べる相手が無いので、署名者を表示して確認を求める。
`TINYBAR_TEAM_ID=<Team ID>` を渡すと、確認の代わりにその Team ID と比べる。

```sh
scripts/install-release.sh          # 最新
scripts/install-release.sh v0.3.0   # 版を指定
```

### Secrets

environment `release` に置く secrets。値の反映は「リポジトリ設定」を参照。

| Secret | 内容 |
|---|---|
| `MACOS_CERTIFICATE_P12` | Developer ID Application 証明書 + 秘密鍵の p12 を base64 化したもの |
| `MACOS_CERTIFICATE_PASSWORD` | p12 のパスワード |
| `APPLE_ID` | notarytool 用 Apple ID |
| `APPLE_TEAM_ID` | Team ID |
| `APPLE_APP_SPECIFIC_PASSWORD` | notarytool 用 app-specific password |

p12 は Keychain Access から書き出すか `security export -k login.keychain -t identities -f pkcs12 -o cert.p12`
で作り、`base64 -i cert.p12 | pbcopy` でコピーして 1Password の項目に貼り付ける。

### 手元で焼く

CI の `macos` job が失敗したときなどに、既存のタグを手元の Mac で焼き直すリトライ経路。タグが存在し、
その Release(draft)が既にあることが前提(`release-mac.sh` が `gh release view` で確認する)。
Release がまだ無ければ先に `gh release create vX.Y.Z --title vX.Y.Z --generate-notes --draft` で
draft を作る。作業ツリーは clean(untracked ファイルも含む)で、HEAD がタグにある必要がある。
notarytool の資格情報は一度だけ Keychain に入れる。

```sh
git checkout v0.1.0

xcrun notarytool store-credentials tinybar-notary \
  --apple-id you@example.test --team-id TEAMID --password <app-specific-password>

SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" NOTARY_PROFILE=tinybar-notary \
  scripts/release-mac.sh v0.1.0
gh release edit v0.1.0 --draft=false
```
