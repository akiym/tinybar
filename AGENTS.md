# tinybar

個人用の小さなランチャー兼メニューバーユーティリティ(macOS)。`TinybarCore`(AppKit に依存しない)と `tinybar`(AppKit / SwiftUI のアプリ本体と CLI)に
分かれる。
ビルド・テスト・CI・リリースの手順は `docs/development.md`。

## この環境で検証できること・できないこと

サンドボックスは Linux。**macOS には一切アクセスできない。**

| 対象 | 検証手段 |
|---|---|
| `Sources/TinybarCore`、`Tests/TinybarCoreTests` | `swift test` |
| `Sources/tinybar`、`Tests/TinybarAppTests` | **不可**。`Package.swift` の `#if os(macOS)` でコンパイル対象外。`~/swift/usr/bin/swiftc -parse <file>` で構文だけ確かめ、名前は grep で定義側と突き合わせる |

Linux で `swift test` が通ったことを `Sources/tinybar` の検証の根拠にしてはいけない。最後は Mac で
`scripts/test-mac.sh`(= `swift build && swift test` + ログ保存)。これはユーザーに依頼する。

## 守ること

- コードを変えたら `swift format` で整形し、`swift format lint --strict` と `swiftlint lint --strict` を通す(コマンドは
  `docs/development.md` の「format と lint」)。どちらも `Sources/tinybar` を含めて Linux で検査できる
- 版は `Sources/TinybarCore/Version.swift` だけに書く(tagpr が書き換える)。`CHANGELOG.md` も tagpr が更新するので手で書き換えない
- workflow の `uses:` を変えたら `.github/workflows/actions.lock` も同じコミットで更新する。サンドボックスの `gh` は
  401 で `gh actions-lock` が動かないので、`api.github.com` を無認証の curl で引いて SHA / owner_id / repo_id を手で組み、
  CI の workflow-audit に最終確認を任せる
- zizmor 1.32 以降は lockfile を読んで `unpinned-uses` を判定するので `.github/zizmor.yml` は置いていない(`uses:` は
  タグ参照のままでよい)。手元で回すときは `zizmor --no-online-audits .`
- `scripts/bundle.sh` は前回の `.app` と署名要件が変わると(ad-hoc 署名なら中身が変わるたび)
  `tccutil reset Accessibility com.akiym.tinybar` を実行し、インストール済みの tinybar の許可まで消す。`scripts/dev.sh` は
  起動中の tinybar を止める。どちらも頼まれない限り実行しない
- `scripts/ci-test-keychain.sh` は CI の macOS runner 用。ユーザーの keychain の検索リストを書き換えるので、
  GitHub Actions の外では動かないようにしてある

## Mac のテスト結果の読み方

**Mac でテストが落ちたと言われたら、ユーザーに貼ってもらう前に `.mac-test/latest/report.txt` を読む。**
作業ツリーは Mac と共有されていて、`scripts/test-mac.sh` の結果がここに入る。たいてい `report.txt` だけで原因が分かる。
各ファイルの中身と `hang/`(TIMEOUT 時)の見方は `docs/development.md` の「scripts/test-mac.sh」。
同じ症状が前にもあったかは `grep -l '<文言>' .mac-test/*/report.txt`。

## サンドボックスの再構築(apt や `~/swift` は作り直すと消える)

Linux(Ubuntu 26.04 aarch64)で TinybarCore を `swift test` するための手順。`~/.claude` は残るが、
これ以外は消える。

1. apt: `sudo apt-get install -y libncurses6 libxml2-16 libsqlite3-0 libedit2 libcurl4t64 libpython3-dev`
2. Swift 6.4.1 を `~/swift` に展開する(download.swift.org は許可済み):
   ```sh
   curl -fsSL https://download.swift.org/swift-6.4.1-release/ubuntu2404-aarch64/swift-6.4.1-RELEASE/swift-6.4.1-RELEASE-ubuntu24.04-aarch64.tar.gz | tar xz -C ~
   mv ~/swift-6.4.1-RELEASE-ubuntu24.04-aarch64 ~/swift
   ```
3. 24.04 版は libxml2 の soname が合わない(26.04 は `.so.16`、toolchain は `.so.2` を要求)ので symlink を置く:
   `ln -s /usr/lib/aarch64-linux-gnu/libxml2.so.16 ~/swift/usr/lib/swift/linux/libxml2.so.2`
4. `/etc/sandbox-persistent.sh` に追記する(`/etc` なので消える):
   `export PATH="$HOME/swift/usr/bin:$PATH"` と `export SWIFT_BACKTRACE=enable=no`
5. 確認: `swift --version` が `Swift version 6.4.1` を返し、`swift test` が通る
6. SwiftLint を CI と同じ版で入れる(版は `.github/workflows/ci.yml` の `SWIFTLINT_VERSION`。unzip が無いので python で開く):
   ```sh
   curl -fsSL -o /tmp/swiftlint.zip https://github.com/realm/SwiftLint/releases/download/0.65.1/swiftlint_linux_arm64.zip
   python3 -c "import zipfile; zipfile.ZipFile('/tmp/swiftlint.zip').extract('swiftlint-static', '/tmp')"
   sudo install -m 755 /tmp/swiftlint-static /usr/local/bin/swiftlint
   ```
7. 任意: workflow を触るときは actionlint(rhysd/actionlint の linux_arm64)と zizmor(zizmorcore/zizmor の
   aarch64-unknown-linux-gnu)を GitHub releases から落とす
