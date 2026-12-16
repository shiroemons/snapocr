#!/usr/bin/env bash
set -euo pipefail

# Usage: create-dmg.sh <APP_PATH> <APP_NAME> <OUTPUT_DMG_PATH>
APP_PATH="${1:?APP_PATH is required}"
APP_NAME="${2:?APP_NAME is required}"
OUTPUT_DMG_PATH="${3:?OUTPUT_DMG_PATH is required}"

# 既存の同名ボリュームや出力先の隣にあるファイルを巻き込まない。
WORK_DIR="$(mktemp -d)"
MOUNT_POINT="$WORK_DIR/volume"
RW_DMG="$WORK_DIR/writable.dmg"
ICON_SWIFT="$WORK_DIR/set-icon.swift"
mounted=false
macos_version=$(sw_vers -productVersion)
major_version=${macos_version%%.*}

cleanup() {
    if [ "$mounted" = true ]; then
        if (( major_version >= 27 )); then
            diskutil eject force "$MOUNT_POINT" || return 1
        else
            hdiutil detach "$MOUNT_POINT" -force || return 1
        fi
    fi
    rm -f "$RW_DMG" "$ICON_SWIFT"
    if [ -d "$MOUNT_POINT" ]; then rmdir "$MOUNT_POINT"; fi
    rmdir "$WORK_DIR"
}
trap cleanup EXIT

echo "Creating writable DMG..."
# macOS 27 から hdiutil のイメージ作成・マウント・変換は非推奨。
if (( major_version >= 27 )); then
    diskutil image create blank --size $((200 * 1024 * 1024)) --volumeName "$APP_NAME" --fs APFS "$RW_DMG"
    diskutil image attach --mountPoint "$MOUNT_POINT" "$RW_DMG"
else
    hdiutil create -size 200m -fs HFS+ -volname "$APP_NAME" "$RW_DMG"
    hdiutil attach "$RW_DMG" -mountpoint "$MOUNT_POINT"
fi
mounted=true

echo "Copying app bundle..."
cp -R "$APP_PATH" "$MOUNT_POINT/"

echo "Creating Finder alias to /Applications..."
osascript - "$MOUNT_POINT" <<'APPLESCRIPT'
on run argv
    set targetFolder to POSIX file (item 1 of argv) as alias
    tell application "Finder" to make alias file to POSIX file "/Applications" at targetFolder with properties {name:"Applications"}
end run
APPLESCRIPT

echo "Setting Applications folder icon via NSWorkspace..."
cat > "$ICON_SWIFT" <<'SWIFT'
import AppKit

let mountPoint = CommandLine.arguments[1]
let target = "\(mountPoint)/Applications"

guard let icon = NSWorkspace.shared.icon(forFile: "/Applications") as NSImage? else {
    fputs("Failed to get /Applications icon\n", stderr)
    exit(1)
}

let success = NSWorkspace.shared.setIcon(icon, forFile: target, options: [])
if !success {
    fputs("Failed to set icon on \(target)\n", stderr)
    exit(1)
}
print("Icon set successfully on \(target)")
SWIFT

swift "$ICON_SWIFT" "$MOUNT_POINT"

echo "Configuring DMG window appearance via AppleScript..."
osascript - "$MOUNT_POINT" "$APP_NAME.app" <<'APPLESCRIPT'
on run argv
    set targetFolder to POSIX file (item 1 of argv) as alias
    set appFile to item 2 of argv
    tell application "Finder"
        set imageWindow to make new Finder window to targetFolder
        set targetDisk to target of imageWindow
        tell targetDisk
            set current view of container window to icon view
            set toolbar visible of container window to false
            set statusbar visible of container window to false
            set the bounds of container window to {200, 120, 800, 520}
            set icon size of icon view options of container window to 100
            set position of item appFile of container window to {175, 190}
            set position of item "Applications" of container window to {425, 190}
            close
            open
            update without registering applications
            delay 2
            close
        end tell
    end tell
end run
APPLESCRIPT

echo "Waiting for .DS_Store to be written..."
sleep 2

echo "Setting volume icon to app icon..."
ICON_FILE="$MOUNT_POINT/$APP_NAME.app/Contents/Resources/AppIcon.icns"
if [ ! -f "$ICON_FILE" ]; then
    ICON_NAME=$(defaults read "$MOUNT_POINT/$APP_NAME.app/Contents/Info" CFBundleIconFile)
    ICON_NAME="${ICON_NAME%.icns}.icns"
    ICON_FILE="$MOUNT_POINT/$APP_NAME.app/Contents/Resources/$ICON_NAME"
fi
cp "$ICON_FILE" "$MOUNT_POINT/.VolumeIcon.icns"
SetFile -a C "$MOUNT_POINT"

echo "Detaching DMG..."
if (( major_version >= 27 )); then
    diskutil eject "$MOUNT_POINT"
else
    hdiutil detach "$MOUNT_POINT"
fi
mounted=false

echo "Converting to compressed DMG..."
if (( major_version >= 27 )); then
    diskutil image create from --format UDZO "$RW_DMG" "$OUTPUT_DMG_PATH"
else
    hdiutil convert "$RW_DMG" -format UDZO -o "$OUTPUT_DMG_PATH"
fi

# DMG ファイル自体にはカスタムアイコンを付けない。拡張属性（リソースフォーク）が付くと
# codesign が "detritus not allowed" で失敗し、ダウンロードすれば属性は失われるので利点もない。
echo "DMG created: $OUTPUT_DMG_PATH"
