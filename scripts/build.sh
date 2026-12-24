#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
command -v swiftc >/dev/null 2>&1 || { echo 'Install Xcode Command Line Tools (xcode-select --install).' >&2; exit 1; }
mkdir -p Sui.app/Contents/MacOS build
./scripts/build-solver.sh
cp assets/Sui.icns Sui.app/Contents/Resources/Sui.icns
./scripts/swiftc.sh -O Sources/*.swift -o Sui.app/Contents/MacOS/sui
ln -sf ../Sui.app/Contents/MacOS/sui build/sui
cat > Sui.app/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>sui</string>
<key>CFBundleIdentifier</key><string>local.sui.ranges</string>
<key>CFBundleName</key><string>Sui</string>
<key>CFBundleIconFile</key><string>Sui.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>NSHighResolutionCapable</key><true/>
<key>LSMinimumSystemVersion</key><string>13.0</string>
</dict></plist>
PLIST
# The bundled OpenMP runtime may require a newer macOS than the Swift UI.
RUNTIME_MIN=$(otool -l Sui.app/Contents/Resources/solver/libomp.dylib | awk '/minos/ {print $2; exit}')
if [ -n "$RUNTIME_MIN" ]; then
    /usr/libexec/PlistBuddy -c "Set :LSMinimumSystemVersion $RUNTIME_MIN" Sui.app/Contents/Info.plist
fi
printf 'Built Sui.app and build/sui\n'
