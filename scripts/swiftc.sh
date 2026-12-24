#!/bin/sh
# swiftc with an SDK it can read. Swift 5.10 cannot parse newer SDKs, and some
# Command Line Tools installs declare SwiftBridging twice.
set -eu
CLT=/Library/Developer/CommandLineTools
SDK=$(xcrun --show-sdk-path)
if swiftc --version 2>&1 | grep -q 'Swift version 5.10'; then
    if [ -d "$CLT/SDKs/MacOSX14.4.sdk" ]; then SDK="$CLT/SDKs/MacOSX14.4.sdk"; fi
    DUPLICATE="$CLT/usr/include/swift/bridging.modulemap"
    if [ -f "$DUPLICATE" ]; then
        # Hide the duplicate from the compiler without touching the toolchain.
        DIR="${TMPDIR:-/tmp}/sui-swift-overlay"
        mkdir -p "$DIR"
        : > "$DIR/empty.modulemap"
        NEXT=$(mktemp "$DIR/overlay.XXXXXX")
        printf '{"version":0,"roots":[{"type":"file","name":"%s","external-contents":"%s"}]}\n' \
            "$DUPLICATE" "$DIR/empty.modulemap" > "$NEXT"
        mv -f "$NEXT" "$DIR/overlay.json"
        set -- -vfsoverlay "$DIR/overlay.json" -Xcc -ivfsoverlay -Xcc "$DIR/overlay.json" "$@"
    fi
fi
exec swiftc -sdk "$SDK" -module-cache-path "${TMPDIR:-/tmp}/sui-swift-modules" "$@"
