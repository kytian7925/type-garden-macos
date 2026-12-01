#!/bin/bash
set -euo pipefail

if [[ $# -ne 1 || ! -r "$1" ]]; then
    printf 'Usage: %s /path/to/original-type-garden.html\n' "$0" >&2
    exit 2
fi

project="$(cd -- "$(dirname -- "$0")" && pwd)"
output="$project/build"
mkdir -p "$output"
stage="$(mktemp -d "$output/.garden-build.XXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
name="Type Garden 動態歌詞花園.app"
app="$stage/$name"

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$project/Info.plist" "$app/Contents/"
cp "$project/Renderer/vendor/js-yaml-LICENSE.txt" "$app/Contents/Resources/"
python3 "$project/Renderer/prepare.py" "$1" "$app/Contents/Resources/garden.html"

xcrun swiftc -O -target "$(uname -m)-apple-macosx12.0" \
    "$project"/Sources/*.swift -o "$app/Contents/MacOS/TypeGardenOriginal"
codesign --force --timestamp=none --sign "${CODE_SIGN_IDENTITY:--}" "$app"
codesign --verify --deep --strict "$app"

if [[ -e "$output/$name" ]]; then
    /usr/bin/ditto "$app" "$output/$name"
else
    mv "$app" "$output/"
fi
printf '%s\n' "$output/$name"
