#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="${TYPEWHISPER_APP:-/Applications/TypeWhisper.app}"
frameworks="$app/Contents/Frameworks"
plugin=TypeWhisperPluginSDK/Plugins/TouchBarDictationButtonPlugin
sdk="${TYPEWHISPER_SDK:-$PWD/TypeWhisperPluginSDK}"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
contents="$temp/TouchBarDictationButtonPlugin.bundle/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
cp "$plugin/manifest.json" "$contents/Resources/"
manifest() { plutil -extract "$1" raw "$plugin/manifest.json"; }
plist="$contents/Info.plist"
plutil -create xml1 "$plist"
field() { plutil -insert "$1" -string "$2" "$plist"; }
field CFBundleName "$(manifest name)"
field CFBundleExecutable TouchBarDictationButtonPlugin
field CFBundleDisplayName "$(manifest name)"
field NSPrincipalClass "$(manifest principalClass)"
field CFBundleIdentifier "$(manifest id)"
field CFBundlePackageType BNDL
field CFBundleVersion 7
field CFBundleShortVersionString "$(manifest version)"
field CFBundleDevelopmentRegion en
field LSMinimumSystemVersion "$(manifest minOSVersion)"
field NSHumanReadableCopyright "$(manifest name) by $(manifest author)"
plutil -lint "$plist"
if [[ ! -d "$frameworks/TypeWhisperPluginSDK.framework" ]]; then
    echo "Set TYPEWHISPER_APP to the direct-download TypeWhisper.app path." >&2
    exit 1
fi
objects=()
for cpu in arm64 x86_64; do
    if [[ -n "${SDK_MODULES:-}" ]]; then
        modules="$SDK_MODULES"
    else
        if [[ ! -f "$sdk/Package.swift" ]]; then
            echo "Set TYPEWHISPER_SDK to TypeWhisperPluginSDK in a matching typewhisper-mac checkout." >&2
            exit 1
        fi
        args=(--package-path "$sdk" --arch "$cpu" -c release)
        swift build "${args[@]}" --target TypeWhisperPluginSDK
        modules="$(swift build "${args[@]}" --show-bin-path)/Modules"
    fi
    flags=(-target "$cpu-apple-macosx14.0" -module-cache-path "$temp/ModuleCache" -F "$frameworks")
    xcrun swiftc "${flags[@]}" -swift-version 6 -I "$modules" -O -whole-module-optimization \
        -module-name TouchBarDictationButtonPlugin -parse-as-library -emit-object "$plugin"/*.swift -o "$temp/$cpu.o"
    xcrun swiftc "${flags[@]}" "$temp/$cpu.o" -Xlinker -bundle -framework TypeWhisperPluginSDK \
        -Xlinker -rpath -Xlinker '@executable_path/../Frameworks' -o "$temp/$cpu"
    objects+=("$temp/$cpu")
done
xcrun lipo -create "${objects[@]}" -output "$contents/MacOS/TouchBarDictationButtonPlugin"
codesign --force --sign - "$temp/TouchBarDictationButtonPlugin.bundle"
codesign --verify --strict "$temp/TouchBarDictationButtonPlugin.bundle"
ditto "$temp/TouchBarDictationButtonPlugin.bundle" TouchBarDictationButtonPlugin.bundle
codesign --verify --strict TouchBarDictationButtonPlugin.bundle
archive="DictationButtonPlugin-$(manifest version).zip"
ditto -c -k --norsrc --keepParent TouchBarDictationButtonPlugin.bundle "$temp/$archive"
mv "$temp/$archive" "$archive"

# Start with a new archive every time to exclude stale names and removed files.
sourceArchive="DictationButtonPlugin-$(manifest version)-Source.zip"
zip -q -X -r "$temp/$sourceArchive" "$plugin" build.sh README.md LICENSE .gitignore docs \
    -x '*/.DS_Store' '*/._*'
mv "$temp/$sourceArchive" "$sourceArchive"
