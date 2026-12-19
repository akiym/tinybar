#!/bin/bash
# 組み立て直してから起動中の tinybar を止め、新しいものを起動する。
# 先にビルドしておくことで、tinybar が落ちている時間をプロセスの入れ替えだけに縮める。
# ビルドが失敗したときは、動いている tinybar に手を付けずに終わる。
#
# `op run --env-file=gh-infra.env -- scripts/dev.sh` のように ENV_MACOS_CERTIFICATE_P12 と
# ENV_MACOS_CERTIFICATE_PASSWORD が渡されていれば、release.yml の macos job と同じ手順で p12 を
# 一時 Keychain に入れ、その Developer ID で署名する。無ければ従来どおり ad-hoc 署名
# (CODESIGN_IDENTITY を渡せばその証明書)。
# ad-hoc 署名は cdhash がビルドごとに変わるので、Accessibility の許可と Keychain のアクセス許可が
# ビルドのたびに外れる。Developer ID なら署名要件が安定して、どちらも残る。
set -euo pipefail
cd "$(dirname "$0")/.."

APP=build/tinybar.app
NEXT=build/tinybar.app.next

# release.yml の "Import the signing certificate" と同じ。違いは、手元の Keychain 検索リストを
# 書き換えたままにしないよう元に戻し、一時 Keychain を消すこと。
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:-}"
if [ -n "${ENV_MACOS_CERTIFICATE_P12:-}" ] || [ -n "${ENV_MACOS_CERTIFICATE_PASSWORD:-}" ]; then
  : "${ENV_MACOS_CERTIFICATE_P12:?ENV_MACOS_CERTIFICATE_P12 is not set}"
  : "${ENV_MACOS_CERTIFICATE_PASSWORD:?ENV_MACOS_CERTIFICATE_PASSWORD is not set}"
  tmp=$(mktemp -d)
  keychain="$tmp/build.keychain-db"
  # 元の検索リストは引用符付きで 1 行 1 件(macOS の bash 3.2 には mapfile が無い)
  original_keychains=()
  while IFS= read -r line; do
    original_keychains+=("$line")
  done < <(security list-keychains -d user | sed 's/^ *"\(.*\)"$/\1/')
  cleanup() {
    security list-keychains -d user -s ${original_keychains[@]+"${original_keychains[@]}"} || true
    security delete-keychain "$keychain" 2>/dev/null || true
    rm -rf "$tmp"
  }
  trap cleanup EXIT
  password=$(uuidgen)
  security create-keychain -p "$password" "$keychain"
  security set-keychain-settings -lut 21600 "$keychain"
  security unlock-keychain -p "$password" "$keychain"
  printf '%s' "$ENV_MACOS_CERTIFICATE_P12" | base64 --decode > "$tmp/cert.p12"
  security import "$tmp/cert.p12" -k "$keychain" -P "$ENV_MACOS_CERTIFICATE_PASSWORD" -T /usr/bin/codesign
  rm -f "$tmp/cert.p12"
  security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" >/dev/null
  security list-keychains -d user -s "$keychain" ${original_keychains[@]+"${original_keychains[@]}"}
  CODESIGN_IDENTITY=$(security find-identity -v -p codesigning "$keychain" \
    | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)
  if [ -z "$CODESIGN_IDENTITY" ]; then
    echo "error: no Developer ID Application identity found in the imported p12" >&2
    exit 1
  fi
  echo "signing with: $CODESIGN_IDENTITY"
fi

# 動作中の tinybar は bundle の中の safeeval.py を読み続けるので、別の場所に組んでから入れ替える
rm -rf "$NEXT"
APP="$NEXT" REPLACES="$APP" CODESIGN_IDENTITY="$CODESIGN_IDENTITY" scripts/bundle.sh

killall tinybar 2>/dev/null || true
# 旧プロセスが確実に終わってから入れ替える(終わる前に open すると旧 tinybar が前面に出るだけ)
while pgrep -x tinybar >/dev/null; do sleep 0.1; done

rm -rf "$APP"
mv "$NEXT" "$APP"
open "$APP"
