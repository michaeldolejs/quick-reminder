#!/bin/zsh
# Installs or updates Quick Reminder from this folder into ~/Applications and starts it.
# Run it once per Mac; later builds in this folder install themselves.
SRC="$(cd "$(dirname "$0")" && pwd)"
DEST="$HOME/Applications/Quick Reminder.app"
[[ -d "$SRC/Quick Reminder.app" ]] || { echo "Quick Reminder.app is missing next to this script."; exit 1; }

pkill -x QuickReminder 2>/dev/null; sleep 0.5
mkdir -p "$HOME/Applications"
rm -rf "$DEST"
ditto --norsrc --noextattr "$SRC/Quick Reminder.app" "$DEST"
xattr -cr "$DEST"                       # strip Dropbox attributes
codesign --force -s - --entitlements "$SRC/.widget.entitlements" "$DEST/Contents/PlugIns/QuickReminderWidget.appex" 2>/dev/null
codesign --force -s - "$DEST" 2>/dev/null
# register the app and its widget so it shows up in Edit Widgets
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST" 2>/dev/null
pluginkit -a "$DEST/Contents/PlugIns/QuickReminderWidget.appex" 2>/dev/null
pluginkit -e use -i local.quickreminder.widget 2>/dev/null
killall chronod 2>/dev/null             # widget service restarts and re-reads the gallery
defaults write local.quickreminder source "$SRC"   # where to look for updates

open "$DEST"
echo "Quick Reminder is installed: $DEST"
