#!/bin/bash
# tinybar.app を組み、Developer ID で署名して notarize・staple し、zip を GitHub Releases へ
# 上げる。CI(.github/workflows/release.yml の macos job)と手元の Mac の両方から呼ぶ。
#
# 手元で実行する場合:
#   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
#   NOTARY_PROFILE=tinybar-notary \
#       scripts/release-mac.sh v0.1.0
#
# NOTARY_PROFILE は事前に一度だけ作る(資格情報は Keychain に入り、以後は名前で参照する):
#   xcrun notarytool store-credentials tinybar-notary \
#       --apple-id you@example.test --team-id TEAMID --password <app-specific-password>
#
# CI では NOTARY_PROFILE の代わりに APPLE_ID / APPLE_TEAM_ID / APPLE_APP_SPECIFIC_PASSWORD を
# 渡す(Keychain profile は runner に無いため)。
#
# PREBUILT=1 を渡すと build/tinybar.app と SBOM(build/tinybar-vX.Y.Z.spdx.json)を組まず、そこにあるものを使う。
# CI は鍵の無い job で組んだものを渡し、鍵のある job では SwiftPM のビルドを走らせない。
#
# draft の解除はここではやらない。zip が付いたことを見て解除するのは workflow の publish job の
# 責務。手元でリトライしたときは gh release edit vX.Y.Z --draft=false を手で叩く。
set -euo pipefail

TAG="${1:-}"
if [ -z "$TAG" ]; then
  echo "usage: release-mac.sh vX.Y.Z" >&2
  exit 2
fi
: "${SIGN_IDENTITY:?SIGN_IDENTITY is not set}"
# notarytool の認証は 2 経路。どちらも無ければ bundle を組む前に落とす
# (署名まで終えた後で気付くのは高くつく)。
if [ -z "${NOTARY_PROFILE:-}" ]; then
  : "${APPLE_ID:?set NOTARY_PROFILE or APPLE_ID/APPLE_TEAM_ID/APPLE_APP_SPECIFIC_PASSWORD}"
  : "${APPLE_TEAM_ID:?APPLE_TEAM_ID is not set}"
  : "${APPLE_APP_SPECIFIC_PASSWORD:?APPLE_APP_SPECIFIC_PASSWORD is not set}"
fi

cd "$(dirname "$0")/.."
APP=build/tinybar.app
VERSION="${TAG#v}"
# 配布物に入る第三者の成果物の一覧。zip と一緒に Release に付ける
SBOM="build/tinybar-$TAG.spdx.json"

# Sources/ 配下の untracked な .swift も SwiftPM はビルドに含めるので、tracked な変更だけでなく
# untracked も捕まえる(--porcelain は両方出す)。
dirty=$(git status --porcelain)
if [ -n "$dirty" ]; then
  echo "error: the working tree is dirty:" >&2
  echo "$dirty" >&2
  exit 1
fi
if [ "$(git rev-parse HEAD)" != "$(git rev-parse "$TAG^{commit}")" ]; then
  echo "error: HEAD is not at $TAG" >&2
  exit 1
fi
# notarize に数十分かけてから release が無いと気付くのは高くつく。
gh release view "$TAG" >/dev/null

if [ -n "${PREBUILT:-}" ]; then
  for f in "$APP" "$SBOM"; do
    if [ ! -e "$f" ]; then
      echo "error: PREBUILT is set but $f does not exist" >&2
      exit 1
    fi
  done
else
  # bundle.sh は前の .app と署名要件が変わると tccutil reset を走らせ、インストール済みの署名版の
  # Accessibility 許可まで消す(bundle ID が同じなので)。手元に ad-hoc の開発ビルドが残っていると
  # そうなるので、比べる相手を先に消しておく(最終署名は下で改めて行う)。
  rm -rf "$APP"
  CODESIGN_IDENTITY="$SIGN_IDENTITY" scripts/bundle.sh
  python3 -I scripts/sbom.py "$SBOM"
fi

built=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")
if [ "$built" != "$VERSION" ]; then
  echo "error: tag $TAG does not match the built version $built" >&2
  echo "       bump Sources/TinybarCore/Version.swift first" >&2
  exit 1
fi

# bundle.sh の署名(PREBUILT のときは ad-hoc)には --timestamp が無いので署名し直す。--options runtime(Hardened Runtime)と
# --timestamp は notarization の必須条件。
codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"

ZIP="build/tinybar-$VERSION-macos.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

if [ -n "${NOTARY_PROFILE:-}" ]; then
  xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
else
  xcrun notarytool submit "$ZIP" --apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" \
    --password "$APPLE_APP_SPECIFIC_PASSWORD" --wait
fi

# staple は .app の中にチケットを書き込む。上の zip には入っていないので、
# staple してから必ず作り直す(ここを飛ばすと配布物だけオフライン検証に失敗する)。
xcrun stapler staple "$APP"
spctl -a -vvv -t exec "$APP"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

gh release upload "$TAG" "$ZIP" "$SBOM" --clobber
echo "done: $ZIP $SBOM"
