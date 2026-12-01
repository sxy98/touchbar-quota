#!/bin/zsh
set -eu
cd -- "${0:A:h}"
if [[ ! -x vendor/codexbar/codexbar ]]; then
    print -u2 "请将已验证的 CodexBar CLI macOS 版解压到 vendor/codexbar"
    exit 1
fi
/usr/bin/codesign --verify --strict vendor/codexbar/CodexBarCLI
app="$PWD/Touch Bar 额度.app"
/bin/mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
/usr/bin/clang -fobjc-arc -Wall -Wextra -Werror -Wno-unused-parameter -framework AppKit \
    Sources/main.m Sources/Quota.m Sources/QuotaClient.m Sources/TouchStrip.m \
    -o "$app/Contents/MacOS/TouchBarQuota"
/bin/cp Sources/Info.plist "$app/Contents/Info.plist"
/bin/cp Sources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
/usr/bin/ditto vendor/codexbar "$app/Contents/Resources/CodexBarCLI"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --deep --strict "$app"
print -r -- "$app"
