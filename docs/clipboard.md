# クリップボード履歴

左に候補一覧、右に選択行の中身のプレビュー(スクロール可)を横に並べ、プレビューの下にコピーした日時(Copied)を出す。

- Enter で選択行を元のアプリにペーストし、cmd+Return ならペーストせずコピーだけする。ctrl+X で選択行を履歴から消せる。
- 1 MiB を超えるテキストは履歴に入れない(書き換えもしない)。
- `[clipboard] disabled_applications` に bundle ID を書いたアプリが前面にある間のコピーは履歴に残さない(既定は Keychain Access と Passwords)。
- ランチャーで `Pause Clipboard` を実行すると履歴への保存を止め、その間はメニューバーにクリップボードのアイコンが出る。トークンのような履歴に残したくないものをコピーするときに使う。`Resume Clipboard` かアイコンのメニューの `Resume` で再開する。一時停止中にコピーしたものは再開後も履歴に入らず、書き換えも行わない。一時停止は tinybar を再起動すると解除される。

## 書き換えルール

`[[clipboard.rewrites]]` を書くと、`applications` の bundle ID のアプリが前面にあるときのコピーをルールで書き換え、
書き換えた内容をペーストボードにも書き戻す。そのまま Cmd+V しても書き換え後の内容が貼られる。

- `strip_query_parameters` は、コピーした文字列が空白や改行を含まない単一の URL のときだけ、指定した名前のクエリパラメータを消す。パスに非 ASCII 文字を含む URL はパーセントエンコードされた形で書き戻される。
- `pattern` / `replacement` は正規表現(`NSRegularExpression`)で置換する。
- ルールは書いた順に重ねがけし、1 ルールの中ではクエリ除去 → 正規表現の順。

ChatGPT アプリが URL に付ける `?utm_source=chatgpt.com` を消すなら次のように書く。

```toml
[[clipboard.rewrites]]
applications = ["com.openai.chat"]
strip_query_parameters = ["utm_source"]
```

検出はポーリング(0.5 秒)なので、コピーの直後に同じアプリ内で貼り付けると元のままになることがある。
コピーしてすぐ別のアプリに切り替えた場合は、切り替えの瞬間にコピー元のアプリのルールで判定する。
書き戻すときは文字列だけにし、HTML などの他の表現は捨てる。
