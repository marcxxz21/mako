#!/bin/sh
# Builds build/Mako.app. With --install, also puts it in Applications and starts it. Needs only Apple's command line tools.
set -e
cd "$(dirname "$0")"
swift build -c release
app=build/Mako.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/Mako "$app/Contents/MacOS/Mako"
.build/release/Mako --icon build/Mako.iconset
iconutil -c icns build/Mako.iconset -o "$app/Contents/Resources/Mako.icns"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.mako</string>
<key>CFBundleIconFile</key><string>Mako</string>
<key>CFBundleName</key><string>Mako</string>
<key>CFBundleExecutable</key><string>Mako</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.2</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
# A steady signature lets macOS remember Mako's Accessibility permission between builds.
if security find-identity -p codesigning | grep -q '"Mako Local Signing"'; then
  codesign --force --sign "Mako Local Signing" "$app"
else
  echo "No Mako certificate found, so macOS will ask for Accessibility again after this build."
  codesign --force --sign - "$app"
fi
echo "Built $app"
if [ "$1" = "--install" ]; then
  pkill -f "Mako.app/Contents/MacOS/Mako$" || true
  sleep 1
  ditto "$app" /Applications/Mako.app
  open /Applications/Mako.app
  echo "Installed in Applications"
fi
