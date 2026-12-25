#!/bin/bash
# Builds and signs Kantpad.app. `./build.sh test` runs the tests, `./build.sh install` also installs and starts it.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
FLAGS=(-swift-version 5 -O -target arm64-apple-macos14.0)
BRIDGE=(-import-objc-header App/Multitouch.h)
PARTS=(App/Actions.swift App/Config.swift App/Controller.swift App/HUD.swift App/Levels.swift App/Menu.swift App/Shield.swift App/TouchSource.swift App/VideoLink.swift)

if [[ "${1:-}" == test ]]; then
  swiftc "${FLAGS[@]}" Core/*.swift Tests/main.swift -o build/tests && build/tests
  swiftc "${FLAGS[@]}" -parse-as-library "${BRIDGE[@]}" Core/*.swift "${PARTS[@]}" Tests/system.swift -o build/systemtests
  build/systemtests build/shots
  exit
fi

APP=build/Kantpad.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc "${FLAGS[@]}" "${BRIDGE[@]}" Core/*.swift "${PARTS[@]}" App/main.swift -o "$APP/Contents/MacOS/Kantpad"
swiftc "${FLAGS[@]}" Bridge/main.swift -o "$APP/Contents/MacOS/KantpadBridge"
# The promise that this app needs no permission: it must not even contain the calls that ask for one.
if nm -u "$APP/Contents/MacOS/Kantpad" | grep -E "CGEventTapCreate|CGEventPost|AXIsProcessTrusted|AXUIElement|IOHIDRequestAccess|CGRequest"; then
  echo "error: the app uses a call that needs a permission" >&2
  exit 1
fi
cp Resources/Info.plist "$APP/Contents/Info.plist"
[[ -f Resources/Kantpad.icns ]] && cp Resources/Kantpad.icns "$APP/Contents/Resources/"

# Signs with your Apple Development identity if there is one, otherwise ad hoc.
IDENTITY=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --options runtime --sign "${IDENTITY:--}" "$APP/Contents/MacOS/KantpadBridge"
codesign --force --options runtime --sign "${IDENTITY:--}" "$APP"
codesign --verify --strict "$APP"
echo "built $APP"

if [[ "${1:-}" == install ]]; then
  DEST="$HOME/Applications/Kantpad.app"
  mkdir -p "$HOME/Applications"
  pkill -x Kantpad || true
  sleep 0.5
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
  # The folder Chrome loads the extension from, and the note that lets only that extension start the bridge.
  EXT="$HOME/Applications/Kantpad för Chrome"
  mkdir -p "$EXT"
  cp Extension/{manifest.json,background.js,video.js,icon.png} "$EXT/"
  HOSTS="$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts"
  mkdir -p "$HOSTS"
  printf '{"name":"local.kantpad","description":"Kantpad","path":"%s","type":"stdio","allowed_origins":["chrome-extension://%s/"]}\n' \
    "$DEST/Contents/MacOS/KantpadBridge" "$(cat Extension/.id)" > "$HOSTS/local.kantpad.json"
  open "$DEST"
  echo "installed $DEST"
fi
