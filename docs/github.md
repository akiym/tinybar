# GitHub 通知

未読通知があるとメニューバーに青い `●` が出て、クリックするとリポジトリごとに通知が並ぶ。

- 通知をクリックするとブラウザで開き、option を押しながらクリックすると既読にする。0 件のときは `●` は出ない。
- 取得に失敗したとき(token の期限切れ・ネットワークエラーなど)は灰色の `●` が出て、メニューに `GitHub: failed to fetch (HTTP 401)` のようなエラー行が並ぶので、token が無効になっても気付ける。

token は環境変数ではなく Keychain に置く。値は stdin から読む(シェルの履歴に残さないため)。

```sh
printf '%s' "$GITHUB_TOKEN" | tinybar secret set github_token
tinybar secret ls
tinybar secret rm github_token
```

GitHub Enterprise は `[github] enterprise_api` に API のベース URL(例: `https://ghe.example.test/api/v3`)を書いてから、
token を `github_enterprise_token` で登録する。`[github] interval` で取得間隔(秒)を変えられる。
token を入れ替えたら `tinybar reload` で反映される。

`github_enterprise_token` は登録した時点の `enterprise_api` のホスト(とポート)と一緒に Keychain に入り、そのホストにしか送らない。
設定ファイルを書き換えるだけで token を別のホストへ送らせることはできない。`enterprise_api` のホストを変えたときや、
この仕組みが入る前の版で登録した token は、アラートが出て使われないので `tinybar secret set github_enterprise_token` で登録し直す。
