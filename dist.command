#!/bin/zsh
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
DEVELOPER_DIR_DEFAULT="/Users/kun/Downloads/Xcode.app/Contents/Developer"
BUILD_DIR="$PROJECT_DIR/.build"
DIST_DIR="$PROJECT_DIR/dist"
APP_NAME="InvisibleReader"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
ZIP_PATH="$DIST_DIR/$APP_NAME.zip"
README_PATH="$DIST_DIR/README.txt"
RELEASE_BINARY="$BUILD_DIR/release/$APP_NAME"
INFO_PLIST_TEMPLATE="$PROJECT_DIR/packaging/Info.plist"

if [[ -d "$DEVELOPER_DIR_DEFAULT" ]]; then
  export DEVELOPER_DIR="$DEVELOPER_DIR_DEFAULT"
fi

cd "$PROJECT_DIR"

/usr/bin/env swift build -c release --product "$APP_NAME"

rm -rf "$APP_BUNDLE" "$ZIP_PATH"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$RELEASE_BINARY" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$INFO_PLIST_TEMPLATE" "$APP_BUNDLE/Contents/Info.plist"

chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
/usr/bin/codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null
/usr/bin/ditto -c -k --keepParent "$APP_BUNDLE" "$ZIP_PATH"

cat > "$README_PATH" <<'EOF'
Invisible Reader test build

How to open:
1. Unzip InvisibleReader.zip.
2. Drag InvisibleReader.app to Applications if you want.
3. Right-click InvisibleReader.app and choose Open.
4. If macOS blocks it, open:
   System Settings -> Privacy & Security
   and click Open Anyway.

Notes:
- This is a test build and is not notarized by Apple.
- If you opened it directly from Downloads and macOS blocks it, move it to Applications and try again.
EOF

echo "Built app bundle:"
echo "  $APP_BUNDLE"
echo "Built zip archive:"
echo "  $ZIP_PATH"
echo "Built tester guide:"
echo "  $README_PATH"
