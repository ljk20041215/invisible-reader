#!/bin/zsh
set -e

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
DEVELOPER_DIR_DEFAULT="/Users/kun/Downloads/Xcode.app/Contents/Developer"

if [[ -d "$DEVELOPER_DIR_DEFAULT" ]]; then
  export DEVELOPER_DIR="$DEVELOPER_DIR_DEFAULT"
fi

cd "$PROJECT_DIR"

/usr/bin/env swift build --product InvisibleReader

exec "$PROJECT_DIR/.build/debug/InvisibleReader"
