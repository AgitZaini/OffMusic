#!/bin/bash
# Merakit binari hasil SwiftPM menjadi bundel .app yang bisa dijalankan.
#
# Aplikasi ini dibangun lewat SwiftPM, bukan target aplikasi Xcode, jadi bundel
# dan Info.plist-nya dirakit di sini. Tanpa Info.plist, macOS memperlakukan
# binarinya sebagai proses baris perintah: tanpa menu bar, tanpa ikon Dock, dan
# tidak bisa dijadikan aplikasi terdepan.
set -euo pipefail

CONFIG="${1:-debug}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$ROOT/.build/$CONFIG/OffMusic"
APP="$ROOT/.build/$CONFIG/OffMusic.app"

[ -f "$BIN" ] || { echo "binari belum dibangun: $BIN" >&2; exit 1; }

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/OffMusic"

# Bundel sumber daya milik paket SwiftPM harus ikut, kalau tidak Bundle.module
# gagal saat dijalankan.
for bundle in "$ROOT/.build/$CONFIG"/*.bundle; do
    [ -e "$bundle" ] && cp -R "$bundle" "$APP/Contents/Resources/"
done

# Ikon aplikasi (dibuat ulang dengan: swift Scripts/make-icons.swift).
ICNS="$ROOT/Assets/Icons/Note-3D/OffMusic.icns"
if [ -f "$ICNS" ]; then
    cp "$ICNS" "$APP/Contents/Resources/OffMusic.icns"
else
    echo "peringatan: ikon belum dibuat — jalankan 'swift Scripts/make-icons.swift'" >&2
fi

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>              <string>OffMusic</string>
    <key>CFBundleDisplayName</key>       <string>OffMusic</string>
    <key>CFBundleIdentifier</key>        <string>id.offmusic.app</string>
    <key>CFBundleExecutable</key>        <string>OffMusic</string>
    <key>CFBundleIconFile</key>          <string>OffMusic</string>
    <key>CFBundlePackageType</key>       <string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>CFBundleVersion</key>           <string>1</string>
    <key>LSMinimumSystemVersion</key>    <string>14.0</string>
    <key>NSHighResolutionCapable</key>   <true/>
    <key>NSHumanReadableCopyright</key>  <string>OffMusic</string>
</dict>
</plist>
PLIST

echo "$APP"
