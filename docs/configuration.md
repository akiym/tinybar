# 設定

初回起動で `~/.config/tinybar/config.toml` が生成される。編集して保存すると自動で再読込される。項目は生成されるファイルのコメントを参照。

生成される config は各項目を省略したときの既定値をそのまま書いたもので、ランチャーのホットキーは `opt+space`。
クリップボード履歴・スニペット・ウィンドウ操作のホットキーは既定ではコメントアウトされているので、使うものだけ有効にする。

機能ごとの設定は [ランチャー](launcher.md)、[クリップボード履歴](clipboard.md)、[GitHub 通知](github.md)、
保存されるデータは [データの保存と暗号化](storage.md) にある。

## アクセシビリティの許可

ウィンドウ操作と自動ペーストには、システム設定 > プライバシーとセキュリティ > アクセシビリティ で tinybar を許可する。
Releases の版は Developer ID で署名されているので、新しい版に置き換えても Accessibility と Keychain の許可は維持される。
ソースから組んだ ad-hoc 署名のビルドでは外れる([開発](development.md) の「開発ビルド」)。

## CLI

CLI は `.app` の中の実行ファイル(`/Applications/tinybar.app/Contents/MacOS/tinybar`)で、以下では `tinybar` と書く。

- `tinybar reload` — 起動中の tinybar に設定を読み直させる。ファイルを変えずに読み直したいとき(Keychain の token を入れ替えた後など)に使う
- `tinybar accessibility` — Accessibility が許可されているかを確かめる(未許可なら exit 1 で案内を出す)。tinybar 自体はメニューバーに何も出さないので、これで確かめる
- `tinybar secret set|ls|rm` — Keychain の token を管理する([GitHub 通知](github.md))
