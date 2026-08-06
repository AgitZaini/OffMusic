#!/bin/bash
# Membangun OffMusicMobile lewat xcodebuild, merakitnya jadi .app, lalu
# memasang dan menjalankannya di iOS Simulator.
#
# Sama alasannya dengan Scripts/bundle-app.sh milik aplikasi macOS: proyek ini
# tidak punya .xcodeproj, jadi bundelnya dirakit di sini. Bedanya dengan macOS:
# xcodebuild TERNYATA bisa membangun Package.swift iOS langsung tanpa
# .xcodeproj (diverifikasi lewat spike sebelum kode ini ditulis), tapi hasilnya
# tetap binari mentah — bukan .app siap pasang — dan iOS mewajibkan
# penandatanganan bahkan untuk simulator.
set -euo pipefail

DEVICE="${1:-iPhone 17 Pro}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DERIVED="$ROOT/.build-ios"
BUNDLE_ID="id.offmusic.mobile"

cd "$ROOT"
xcodebuild -scheme OffMusicMobile \
    -destination "platform=iOS Simulator,name=$DEVICE" \
    -derivedDataPath "$DERIVED" \
    build

PRODUCTS="$DERIVED/Build/Products/Debug-iphonesimulator"
BIN="$PRODUCTS/OffMusicMobile"
APP="$PRODUCTS/OffMusicMobile.app"

[ -f "$BIN" ] || { echo "binari belum dibangun: $BIN" >&2; exit 1; }

rm -rf "$APP"
mkdir -p "$APP"
cp "$BIN" "$APP/OffMusicMobile"

# Bundel sumber daya milik paket SwiftPM (fixture uji tidak ikut, hanya
# resource produksi) harus ikut, kalau tidak Bundle.module gagal saat berjalan.
for bundle in "$PRODUCTS"/*.bundle; do
    [ -e "$bundle" ] && cp -R "$bundle" "$APP/"
done

cat > "$APP/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>              <string>OffMusic</string>
    <key>CFBundleDisplayName</key>       <string>OffMusic</string>
    <key>CFBundleIdentifier</key>        <string>id.offmusic.mobile</string>
    <key>CFBundleExecutable</key>        <string>OffMusicMobile</string>
    <key>CFBundlePackageType</key>       <string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>CFBundleVersion</key>           <string>1</string>
    <key>CFBundleSupportedPlatforms</key>
    <array><string>iPhoneSimulator</string></array>
    <key>MinimumOSVersion</key>          <string>17.0</string>
    <key>UIDeviceFamily</key>            <array><integer>1</integer><integer>2</integer></array>
    <key>UILaunchScreen</key>            <dict/>
    <key>UISupportedInterfaceOrientations</key>
    <array><string>UIInterfaceOrientationPortrait</string></array>
    <!-- Wajib supaya pemutaran tidak berhenti saat aplikasi di latar atau
         layar terkunci — lihat AudioSessionCoordinator di PlayerKit. -->
    <key>UIBackgroundModes</key>
    <array><string>audio</string></array>
</dict>
</plist>
PLIST

# Ad-hoc: cukup untuk simulator, tidak perlu identitas penandatanganan
# sungguhan seperti untuk perangkat fisik.
codesign --force --sign - "$APP"

xcrun simctl bootstatus "$DEVICE" -b >/dev/null 2>&1 || true
xcrun simctl install "$DEVICE" "$APP"
xcrun simctl launch "$DEVICE" "$BUNDLE_ID"

echo "$APP"
