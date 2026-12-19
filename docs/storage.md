# データの保存と暗号化

クリップボード履歴・ランチャーの入力履歴と選択学習は `~/Library/Application Support/tinybar/` に
`clipboard.enc`・`query_history.enc`・`selection_history.enc` として AES-GCM で暗号化して置く。
鍵は 1 つで、起動時に生成して login keychain(service `com.akiym.tinybar.data`、account `data_key`)に入れ、
`tinybar secret ls` には出ない。ホームディレクトリのファイルを拾い集めるだけのマルウェアには暗号文しか渡らないが、
Keychain ごと盗まれる手口やペーストボードそのものの監視(権限不要で誰でもできる)は防げない。

- 鍵が読めない(Keychain のダイアログで拒否した、項目が壊れている)ときは、平文で書く代わりにその起動は 3 つすべてがメモリだけで動き、アラートで知らせる。壊れた鍵は Keychain Access で消せば次の起動で作り直す。
- 鍵が無いのに暗号化ファイルが残っていると読めないので、起動時にその旨をアラートで出して `.bak` に退避する。
- `[clipboard] persist = false` にするとクリップボード履歴だけディスクに書かず、既存の `clipboard.enc`(とその `.bak`、残っていれば平文の `clipboard.json`)も消す。ランチャーの履歴は常に保存する。
- Convert モードの入力履歴はディスクに書かず、tinybar を終了すると消える。デコードしたい token などを打ち込むため。
- 古い版が残した平文の `clipboard.json`・`query_history.json`・`selection_history.json` は、鍵が読めた起動で取り込んで消す(鍵が読めなかった起動では手を付けない)。
