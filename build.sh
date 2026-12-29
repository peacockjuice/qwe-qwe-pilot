#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
export CLANG_MODULE_CACHE_PATH="$PWD/build/ModuleCache"
APP="build/qwe-qwe pilot.app/Contents"
mkdir -p "$APP/MacOS" "$APP/Resources" build/Pilot.iconset
flags=(-sdk "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" -target arm64-apple-macosx14.0 -swift-version 5 -parse-as-library -O)
shared=(Sources/{Lcd,Mark,Panel,Pilot,Screens,State,Theme}.swift)
swiftc "${flags[@]}" "${shared[@]}" Tests/{Booth,Checks,Render,Scenes,Showcase,Window}.swift -o build/Render
swiftc "${flags[@]}" "${shared[@]}" Sources/App.swift -o "$APP/MacOS/QweQwePilot"
build/Render --icon
iconutil --convert icns build/Pilot.iconset --output "$APP/Resources/Pilot.icns"
cp Info.plist "$APP/"
cp Sources/{engine,pilot}.py "$APP/Resources/"
codesign --force --sign - "build/qwe-qwe pilot.app"
codesign --verify --deep --strict "build/qwe-qwe pilot.app"
