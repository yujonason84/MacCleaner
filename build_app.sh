#!/bin/bash
# 編譯並打包成 MacCleaner.app（只需 Xcode 或 Command Line Tools）
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="MacCleaner"
APP_DIR="build/${APP_NAME}.app"

echo "▶ 編譯 Release 版本（Universal：Apple Silicon + Intel）…"
ARCH_FLAGS=(--arch arm64 --arch x86_64)
swift build -c release "${ARCH_FLAGS[@]}"
BIN_DIR="$(swift build -c release "${ARCH_FLAGS[@]}" --show-bin-path)"

echo "▶ 建立 App Bundle…"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_DIR/$APP_NAME" "$APP_DIR/Contents/MacOS/$APP_NAME"

cat > "$APP_DIR/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>MacCleaner</string>
    <key>CFBundleIdentifier</key><string>com.local.maccleaner</string>
    <key>CFBundleName</key><string>MacCleaner</string>
    <key>CFBundleDisplayName</key><string>Mac 系統資料清理</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

echo "▶ Ad-hoc 簽章…"
codesign --force --deep --sign - "$APP_DIR"

echo "✅ 完成：$(pwd)/$APP_DIR"
echo "   執行：open \"$APP_DIR\"   或拖曳到「應用程式」資料夾"
