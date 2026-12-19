#!/bin/bash
source "$(dirname "$0")/swift-env.sh"
app="Agent Island.app"
case "${1:-}" in
    --dmg)
        # Build into a clean staging directory. Leave the running app alone.
        version="$(plutil -extract CFBundleShortVersionString raw Tools/Info.plist)"
        image="multi-agent-notify-lite-$version-Universal.dmg"
        if [[ -e "$image" ]]; then
            echo "$image 已存在，请先移走原安装包。" >&2
            exit 1
        fi
        stage="$scratch/volume"
        app="$stage/$app"
        ;;
    "") ;;
    *) echo 'Usage: bash Tools/build.sh [--dmg]' >&2; exit 2 ;;
esac
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
compile_app() {
    swiftc "${common[@]}" -target "$1-apple-macos$minimum" -O -whole-module-optimization Sources/*.swift -o "$2"
}
if [[ "${1:-}" == --dmg ]]; then
    for cpu in arm64 x86_64; do
        compile_app "$cpu" "$scratch/$cpu"
    done
    xcrun lipo -create "$scratch/arm64" "$scratch/x86_64" -output "$scratch/AgentIsland"
    for cpu in arm64 x86_64; do
        xcrun lipo "$scratch/AgentIsland" -verify_arch "$cpu"
    done
else
    compile_app "$(uname -m)" "$scratch/AgentIsland"
fi
icon="$app/Contents/Resources/AppIcon.icns"
if [[ ! -e "$icon" || Tools/Icon.swift -nt "$icon" || Sources/LuluMotion.swift -nt "$icon" || Resources/lulu.png -nt "$icon" ]]; then
    mkdir "$scratch/AppIcon.iconset"
    swiftc "${flags[@]}" -parse-as-library Sources/LuluMotion.swift Tools/Icon.swift -o "$scratch/Icon"
    "$scratch/Icon" "$scratch/AppIcon.iconset" Resources/lulu.png
    for size in 16 32 128 256 512; do
        for suffix in "" "@2x"; do
            test -s "$scratch/AppIcon.iconset/icon_${size}x${size}${suffix}.png"
        done
    done
    iconutil -c icns "$scratch/AppIcon.iconset" -o "$icon"
fi
cp -X Tools/Info.plist "$app/Contents/Info.plist"
cp -X Resources/{NOTICE.txt,AgentsIsland-LICENSE.txt,LobeHub-LICENSE.txt,agy.png,claude.png,codex.png,lulu.png} "$app/Contents/Resources/"
mv "$scratch/AgentIsland" "$app/Contents/MacOS/AgentIsland"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --verbose=2 "$app"
"$app/Contents/MacOS/AgentIsland" --status
if [[ "${1:-}" == --dmg ]]; then
    ln -s /Applications "$stage/Applications"
    cp -X Tools/安装说明.txt "$stage/"
    echo "打包目录 $stage"
    hdiutil create -srcfolder "$stage" -volname "多agent通知极简版" -fs HFS+ -format UDZO -nospotlight "$image"
    hdiutil verify "$image"
    shasum -a 256 "$image" | tee "$image.sha256"
fi
