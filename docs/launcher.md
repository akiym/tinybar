# ランチャー

- ↑↓(または ctrl+P / ctrl+N)で選択を移動する。選択を動かしていないときの ↑ / ctrl+P は、過去に実行した入力をモードごとに辿る。
- 選んだ候補は入力ごとに覚え、次に同じ入力(またはその途中まで)を打ったときに先頭へ並べる。
- `[launcher] input_source` に入力ソースの ID を書くと、ランチャーを開いている間だけその IME に切り替え、閉じると元に戻す(macSKK の英字なら `net.mtgto.inputmethod.macSKK.ascii`、標準の ABC なら `com.apple.keylayout.ABC`)。存在しない ID を書くと有効な ID の一覧をアラートで出すので、それを見て書き直せる。
- `[launcher] position = "top"` にすると、パネルが画面中央寄りではなくメニューバー直下に上の角を落として垂れ下がる形で出る(既定は `center`)。
- パネルは既定でスクリーンショットや画面共有(Zoom、Meet など)の映像に映らない。クリップボード履歴を共有先に見せないためで、自分の画面では普通に見える。映したい場合は `[launcher] hide_from_capture = false` にする。
- アプリの検索対象は `[applications] directories` で指定する。`excluded_directories` にディレクトリを書くと、その配下はまとめて検索対象から外せる(`~/Applications/Chrome Apps.localized` など)。
- `[applications.aliases]` にアプリの表示名と別名の配列を書くと(`"1Password" = ["pw"]`)、そのアプリを別名でも検索できる。

## Python と Convert

Python(python の safeeval で式を評価し dec/hex/oct/bin を出す)と Convert(base64/hex/uri/html/json/unicode/unixtime
などの encode/decode 一覧)はコマンドとして候補に出る。Command 行を選んでいる間は Space でも Enter と同じように
実行できるので、`p` + Space で Python、`c` + Space で Convert に入れる。

- Python は `[python] path` の python3 を使う(既定は `/usr/bin/python3`)。読み取りだけを許す sandbox の中で動かし、5 秒で終わらない式や 1MB を超える出力は打ち切る。
- Convert では cmd+Return で選択行を次の入力にし、cmd+D で hexdump を表示する。
