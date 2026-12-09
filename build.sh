#!/bin/bash
# 构建 “WinFinder.app”，任务管理器作为内置组件放在
#   WinFinder.app/Contents/Helpers/WinFinder 任务管理器.app
# （只需要 Xcode Command Line Tools）
# 用法: ./build.sh            → 生成 build/WinFinder.app
#       ./build.sh install    → 同时复制到 /Applications（并删除旧版单独安装的任务管理器和改名前的旧版）
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="WinFinder"
BUNDLE_ID="com.win10style.filemanager"
VERSION="1.4.0"
EN_NAME="WinFinder"
TM_EN_NAME="WinFinder Task Manager"
TM_NAME="WinFinder 任务管理器"
TM_ID="com.win10style.taskmanager"
# Names used before the rename to WinFinder. Same bundle IDs, so a copy left behind would compete with the
# new one when macOS looks the app up by ID.
LEGACY_NAMES=("Win10 风格文件管理器" "Win10 风格任务管理器")
OUT="build"
APP="$OUT/$APP_NAME.app"
TM_APP="$APP/Contents/Helpers/$TM_NAME.app"

# 中英文显示名称：系统语言为英文时，访达和程序坞显示英文名
localize() {  # $1 = .app, $2 = 中文名, $3 = 英文名
  mkdir -p "$1/Contents/Resources/zh-Hans.lproj" "$1/Contents/Resources/en.lproj"
  printf '"CFBundleName" = "%s";\n"CFBundleDisplayName" = "%s";\n' "$2" "$2" > "$1/Contents/Resources/zh-Hans.lproj/InfoPlist.strings"
  printf '"CFBundleName" = "%s";\n"CFBundleDisplayName" = "%s";\n' "$3" "$3" > "$1/Contents/Resources/en.lproj/InfoPlist.strings"
}

echo "▸ 编译 (release)…"
swift build -c release --arch arm64 --arch x86_64 2>/dev/null \
  || swift build -c release
BIN="$(swift build -c release --show-bin-path 2>/dev/null)/WinFinder"
[ -x "$BIN" ] || BIN="$(find .build -path '*release/WinFinder' -type f -perm -111 | head -1)"

echo "▸ 组装 .app…"
rm -rf "$APP"
for n in "${LEGACY_NAMES[@]}"; do rm -rf "$OUT/$n.app"; done
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/WinFinder"

echo "▸ 生成图标…"
ICONSET="$OUT/AppIcon.iconset"
rm -rf "$ICONSET"
"$APP/Contents/MacOS/WinFinder" --export-icon "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>WinFinder</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>4</string>
  <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
  <key>CFBundleLocalizations</key><array><string>zh-Hans</string><string>en</string></array>
  <key>LSHasLocalizedDisplayName</key><true/>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Folder</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>LSItemContentTypes</key>
      <array><string>public.folder</string><string>public.volume</string></array>
    </dict>
  </array>
  <key>NSDesktopFolderUsageDescription</key><string>用于浏览桌面上的文件。</string>
  <key>NSDocumentsFolderUsageDescription</key><string>用于浏览“文档”中的文件。</string>
  <key>NSDownloadsFolderUsageDescription</key><string>用于浏览“下载”中的文件。</string>
  <key>NSRemovableVolumesUsageDescription</key><string>用于浏览移动存储设备。</string>
  <key>NSNetworkVolumesUsageDescription</key><string>用于浏览网络位置。</string>
</dict>
</plist>
PLIST

echo "▸ 组装任务管理器（内置于文件管理器）…"
rm -rf "$OUT/$TM_NAME.app" "$TM_APP"
mkdir -p "$TM_APP/Contents/MacOS" "$TM_APP/Contents/Resources"
cp "$BIN" "$TM_APP/Contents/MacOS/WinFinder"
"$TM_APP/Contents/MacOS/WinFinder" --taskmgr --export-icon "$ICONSET"
iconutil -c icns "$ICONSET" -o "$TM_APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"
cat > "$TM_APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$TM_NAME</string>
  <key>CFBundleDisplayName</key><string>$TM_NAME</string>
  <key>CFBundleIdentifier</key><string>$TM_ID</string>
  <key>CFBundleExecutable</key><string>WinFinder</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>4</string>
  <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
  <key>CFBundleLocalizations</key><array><string>zh-Hans</string><string>en</string></array>
  <key>LSHasLocalizedDisplayName</key><true/>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

localize "$APP" "$APP_NAME" "$EN_NAME"
localize "$TM_APP" "$TM_NAME" "$TM_EN_NAME"

echo "▸ 签名 (ad-hoc)…"
codesign --force --sign - "$TM_APP" 2>/dev/null
codesign --force --sign - "$APP" 2>/dev/null

if [ "${1:-}" = "install" ]; then
  echo "▸ 安装到 /Applications…"
  rm -rf "/Applications/$APP_NAME.app" "/Applications/$TM_NAME.app"
  for n in "${LEGACY_NAMES[@]}"; do rm -rf "/Applications/$n.app"; done
  cp -R "$APP" /Applications/
  echo "✓ 已安装: /Applications/$APP_NAME.app（内含任务管理器）"
else
  echo "✓ 完成: ${APP}（内含任务管理器）"
fi
