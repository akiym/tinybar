#!/bin/bash
# CI の macOS ランナーで swift test の前に回す。使い捨ての keychain を作ってロックを解除し、
# default かつ検索リストの唯一の keychain にする。
# ランナーの login keychain はロックされていることがあり、SecItem の呼び出しが誰も応えない
# ロック解除ダイアログを待って返らなくなる(Keychain の結合テストと、e2e で起動した tinybar の
# GitHub トークン読み出しがメインスレッドごと止まる)。検索リストから外して触らせない。
set -euo pipefail

# 手元の Mac で回すと自分の default keychain と検索リストを書き換えてしまう
if [ "${GITHUB_ACTIONS:-}" != "true" ]; then
  echo "error: this script rewrites the user's keychain search list; run it only on CI" >&2
  exit 1
fi

# login keychain がロックされていたかをログに残す(止まったときの切り分け用)
security show-keychain-info "$HOME/Library/Keychains/login.keychain-db" 2>&1 || true

keychain="$RUNNER_TEMP/tinybar-test.keychain-db"
password=$(uuidgen)
security create-keychain -p "$password" "$keychain"
# 既定の自動ロック(5 分)でテストの途中に再びロックされないようにする
security set-keychain-settings "$keychain"
security unlock-keychain -p "$password" "$keychain"
security list-keychains -d user -s "$keychain"
security default-keychain -d user -s "$keychain"
security list-keychains -d user
