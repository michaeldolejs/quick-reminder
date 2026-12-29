![Quick Reminder](docs/preview.png)

# Quick Reminder

Add a reminder to Apple Reminders from the desktop in two seconds.

- **Desktop widget** (small, medium, large): click it to open the quick-add panel. Medium and large show the open reminders of the list; click a circle to complete one.
- **Shortcut ⌃⌥R** anywhere, or the checklist icon in the menu bar.
- Type and press Return. Dates in the text become the due date (“Call the printer tomorrow 3pm”). A leading `!` makes it high priority. Esc closes.
- **Remind me** button in the panel: In 1 hour, This evening, Tomorrow morning/evening, Next Monday, or a custom date and time. It sets the due date with a notification and wins over a date typed in the text.
- New reminders go to a list named **General-To-Do** if you have one, otherwise to your default list; the list picker in the panel remembers your choice on each Mac.

## Download

**[Download the latest Quick Reminder (DMG)](https://github.com/michaeldolejs/quick-reminder/releases/latest)**, open it and drag Quick Reminder into Applications. Requires macOS 14 or later, Apple Silicon or Intel.

Quick Reminder isn't signed with an Apple Developer ID, so macOS blocks the first launch. Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. Then allow access to Reminders when macOS asks.

To add the widget, right-click the desktop → Edit Widgets → Quick Reminder.

When a new version comes out, Quick Reminder tells you and offers the download. Your reminders stay in Apple Reminders; the app sends them nowhere.

## Build from source

Build on one Mac (Command Line Tools are enough):

```
mac/build.sh
```

This builds `dist/Quick Reminder.app` and installs it into `~/Applications`. On the other Mac, double-click `dist/Install.command` once. After that each Mac updates itself whenever a newer build lands in `dist/` via Dropbox.

## Contact

Questions or problems: [michael.dolejs@me.com](mailto:michael.dolejs@me.com)
