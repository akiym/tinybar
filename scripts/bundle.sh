#!/bin/bash
# swift build の成果物から tinybar.app を組み立てる。
# CODESIGN_IDENTITY を指定すると ad-hoc 署名の代わりにその証明書で署名する。
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(sed -n 's/^ *public static let version = "\([^"]*\)"$/\1/p' Sources/TinybarCore/Version.swift)
if [ -z "$VERSION" ]; then
  echo "error: cannot read Tinybar.version from Sources/TinybarCore/Version.swift" >&2
  exit 1
fi
# 出力先は APP で差し替えられる(dev.sh は動作中の tinybar を壊さないよう別の場所に組んでから入れ替える)。
# そのとき、これから置き換える .app を REPLACES で渡す(下の Accessibility の許可の判定に使う)
APP="${APP:-build/tinybar.app}"
REPLACES="${REPLACES:-$APP}"
BUNDLE_ID=com.akiym.tinybar
IDENTITY="${CODESIGN_IDENTITY:--}"

# TCC が許可と一緒に記録する署名要件。ad-hoc は cdhash、証明書で署名したものは識別子と証明書になる
# (ad-hoc は暗黙の要件なので行頭に "# " が付く)
requirement() { codesign -d -r- "$1" 2>&1 | sed -n 's/^.*designated => //p'; }

old_requirement=""
if [ -d "$REPLACES" ]; then
  old_requirement=$(requirement "$REPLACES" || true)
fi

swift build -c release

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/tinybar "$APP/Contents/MacOS/tinybar"
# SwiftPM の Bundle.module は .app の Contents/Resources を探さないので、スクリプトを直接置く
cp Sources/TinybarCore/Resources/safeeval.py "$APP/Contents/Resources/safeeval.py"
cp LICENSE "$APP/Contents/Resources/LICENSE"
scripts/third-party-licenses.sh "$PWD/$APP/Contents/Resources/ThirdPartyLicenses"
# Icon Composer の .icon は actool で Assets.car(Liquid Glass 用)と旧来の .icns の両方に落とす
xcrun actool Resources/AppIcon.icon \
  --compile "$APP/Contents/Resources" \
  --app-icon AppIcon \
  --include-all-app-icons \
  --output-partial-info-plist build/AppIcon-partial.plist \
  --platform macosx \
  --target-device mac \
  --minimum-deployment-target 27.0 \
  --output-format human-readable-text \
  --errors --warnings
# actool はアイコンを焼けなくても終了コードが 0 のことがあるので、生成物で確かめる
for f in Assets.car AppIcon.icns; do
  if [ ! -f "$APP/Contents/Resources/$f" ]; then
    echo "error: actool did not produce $f" >&2
    exit 1
  fi
done

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleExecutable</key><string>tinybar</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIconName</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>tinybar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>27.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Hardened Runtime が無いと同一ユーザーの他プロセスが task_for_pid でヒープ(clipboard 履歴の平文)を読める。
# lldb を当てたいときは com.apple.security.get-task-allow を entitlements で付けて署名し直す
codesign --force --options runtime --sign "$IDENTITY" "$APP"
echo "built $APP ($VERSION)"

# TCC は Accessibility の許可を署名要件と一緒に記録する。ad-hoc 署名は中身が変わるたびに要件(cdhash)が
# 変わり、ad-hoc と証明書を行き来しても変わる。要件が合わなくなると、システム設定の一覧には「オン」のまま
# 残るのに信頼されず、エントリがあるせいで起動時のプロンプトも出ない。古いエントリを消して出し直させる。
# 同じ証明書で署名し続けるあいだは要件が変わらないので何もしない
if [ -n "$old_requirement" ] && [ "$old_requirement" != "$(requirement "$APP")" ]; then
  if tccutil reset Accessibility "$BUNDLE_ID" >/dev/null; then
    echo "署名が変わったので Accessibility の許可をリセットした。起動後に再度許可すること"
  else
    echo "warning: tccutil reset に失敗。手動で 'tccutil reset Accessibility $BUNDLE_ID' を実行すること" >&2
  fi
fi
