#!/bin/zsh
# Builds "Quick Reminder.app" into ../dist and installs it on this Mac.
# Other Mac: double-click dist/Install.command once; after that it updates itself
# whenever a newer build lands in dist (via Dropbox). Needs only Command Line Tools.
set -e
cd "$(dirname "$0")"
DIST="$(cd .. && pwd)/dist"
APP="$DIST/Quick Reminder.app"
BUILD=$(date +%Y%m%d%H%M%S)
SDK="$(xcrun --show-sdk-path)"
mkdir -p "$DIST" .build
[[ -f AppIcon.icns ]] || swift make-icon.swift

swiftc -O -target arm64-apple-macos14.0 -sdk "$SDK" main.swift -o .build/QuickReminder
swiftc -O -parse-as-library -application-extension -target arm64-apple-macos14.0 -sdk "$SDK" \
  -Xlinker -e -Xlinker _NSExtensionMain -module-name QuickReminderWidget \
  widget/QuickReminderWidget.swift -o .build/QuickReminderWidget

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/en.lproj"
cp .build/QuickReminder "$APP/Contents/MacOS/QuickReminder"
cp AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string></array>
  <key>CFBundleName</key><string>Quick Reminder</string>
  <key>CFBundleDisplayName</key><string>Quick Reminder</string>
  <key>CFBundleIdentifier</key><string>local.quickreminder</string>
  <key>CFBundleExecutable</key><string>QuickReminder</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSRemindersFullAccessUsageDescription</key><string>Quick Reminder adds the reminders you type and shows open ones in its widget.</string>
  <key>NSRemindersUsageDescription</key><string>Quick Reminder adds the reminders you type and shows open ones in its widget.</string>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>local.quickreminder</string>
    <key>CFBundleURLSchemes</key><array><string>quickreminder</string></array>
  </dict></array>
</dict></plist>
PLIST

WX="$APP/Contents/PlugIns/QuickReminderWidget.appex"
mkdir -p "$WX/Contents/MacOS"
cp .build/QuickReminderWidget "$WX/Contents/MacOS/"
cat > "$WX/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string></array>
  <key>CFBundleName</key><string>QuickReminderWidget</string>
  <key>CFBundleDisplayName</key><string>Quick Reminder</string>
  <key>CFBundleIdentifier</key><string>local.quickreminder.widget</string>
  <key>CFBundleExecutable</key><string>QuickReminderWidget</string>
  <key>CFBundlePackageType</key><string>XPC!</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSExtension</key><dict>
    <key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string>
  </dict>
</dict></plist>
PLIST
cp widget/QuickReminderWidget.entitlements "$DIST/.widget.entitlements"
xattr -cr "$APP"
codesign --force -s - --entitlements widget/QuickReminderWidget.entitlements "$WX"
codesign --force -s - "$APP"

cp Install.command "$DIST/" && chmod +x "$DIST/Install.command"
echo "Build $BUILD → $DIST"
zsh "$DIST/Install.command"
