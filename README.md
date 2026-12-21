# Quick Reminder

Add a reminder to Apple Reminders from the desktop in two seconds.

- **Desktop widget** (small, medium, large): click it to open the quick-add panel. Medium and large show the open reminders of the list; click a circle to complete one.
- **Shortcut ⌃⌥R** anywhere, or the checklist icon in the menu bar.
- Type and press Return. Dates in the text become the due date (“Call the printer tomorrow 3pm”). A leading `!` makes it high priority. Esc closes.
- New reminders go to the **General-To-Do** list by default; the list picker in the panel remembers your choice on each Mac.

## Install

Build on one Mac (Command Line Tools are enough):

```
mac/build.sh
```

This builds `dist/Quick Reminder.app` and installs it into `~/Applications`. On the other Mac, double-click `dist/Install.command` once. After that each Mac updates itself whenever a newer build lands in `dist/` via Dropbox.

Then right-click the desktop → Edit Widgets → Quick Reminder.
