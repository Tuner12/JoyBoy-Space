#!/bin/zsh
# 一键构建 JoyBoy Space.app。加 --skip-tests 可跳过测试。
# 图标：旁边有 custom-icon.png（或 jpg、heic）就用它，没有就用代码画的草帽图标。
# 换原创方案：ICON=1 ./build.sh，可选 1、2、3。
set -euo pipefail
cd "${0:A:h}"
NAME="JoyBoy Space"

if [[ "${1:-}" != "--skip-tests" ]]; then
  echo "▸ 运行测试"
  swift test --quiet 2>&1 | grep -E "error:|Executed|failed" | sort -u || true
  [[ ${pipestatus[1]} -eq 0 ]] || { echo "✗ 测试没有通过，停止构建"; exit 1; }
fi

echo "▸ 编译"
swift build -c release --product LocalCinema
BIN="$(swift build -c release --show-bin-path)"

echo "▸ 打包"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/$NAME.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/zh-Hans.lproj"
cp "$BIN/LocalCinema" "$APP/Contents/MacOS/$NAME"   # 工程内部仍叫 LocalCinema
cp Resources/Info.plist "$APP/Contents/"
echo 'CFBundleDisplayName = "JoyBoy Space";' > "$APP/Contents/Resources/zh-Hans.lproj/InfoPlist.strings"
custom=(custom-icon.(png|jpg|jpeg|heic)(N))
if (( $#custom )); then
  echo "  图标用 $custom[1]"
  swift scripts/make-icon.swift "$custom[1]" "$STAGE/AppIcon.iconset"
else
  swift scripts/draw-icon.swift "${ICON:-3}" "$STAGE/AppIcon.iconset"
fi
iconutil -c icns "$STAGE/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"

# 自带的片单、海报和资料。
[[ -d Resources/library ]] && ditto Resources/library "$APP/Contents/Resources/library"

xattr -cr "$APP"
codesign --force --sign - --timestamp=none "$APP"   # 本地 ad-hoc 签名，不需要开发者账号
codesign --verify --strict "$APP"

rm -rf "$NAME.app"
ditto "$APP" "$NAME.app"
echo "✓ 完成：$PWD/$NAME.app"
