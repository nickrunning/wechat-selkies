#!/bin/bash
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -r "$tmp"' EXIT
mkdir -p ../dist
app="$tmp/微信 Docker.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
for arch in arm64 x86_64; do
  swiftc -target "$arch-apple-macos14.4" -O main.swift Cursor.swift Card.swift FileDrop.swift Export.swift Connection.swift -o "$tmp/$arch"
done
lipo -create "$tmp/arm64" "$tmp/x86_64" -output "$app/Contents/MacOS/WeChatLocal"
cp ime.js remote.py "$app/Contents/Resources/"
chmod +x "$app/Contents/Resources/remote.py"
cat > "$app/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleIconFile</key><string>Chat.icns</string>
<key>CFBundleIdentifier</key><string>local.selkies.WeChatLocal</string>
<key>CFBundleName</key><string>微信 Docker</string>
<key>CFBundleExecutable</key><string>WeChatLocal</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>14.4</string>
<key>NSLocalNetworkUsageDescription</key><string>连接用户指定的远程微信服务。</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
PLIST
mkdir "$tmp/Chat.iconset"
swift icon.swift "$tmp/icon.png"
for n in 16 32 128 256 512; do
  sips -Z "$n" "$tmp/icon.png" --out "$tmp/Chat.iconset/icon_${n}x$n.png" >/dev/null
  sips -Z "$((2*n))" "$tmp/icon.png" --out "$tmp/Chat.iconset/icon_${n}x$n@2x.png" >/dev/null
done
iconutil -c icns "$tmp/Chat.iconset" -o "$app/Contents/Resources/Chat.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
lipo -info "$app/Contents/MacOS/WeChatLocal"
ditto -c -k --keepParent "$app" ../dist/WeChatRemote-macOS-universal.zip
