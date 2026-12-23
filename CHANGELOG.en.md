# What's New

English notes, same format as CHANGELOG.md (the Italian one is the reference). The app uses these when its language
is English; versions missing here fall back to the Italian notes.

## 0.10.0 · 2026-12-23

Wi-Fi: whether you're on the router or the extender, and how to switch to the strongest.

### New features
- **Tools › Wi-Fi.** Which device your Mac is connected to and every access point on the same network, with band, channel and signal in plain words. Connect to the one you want, or to the strongest with one click; if that's not enough, restart Wi-Fi.
- **Labels.** For each access point choose Router, Extender or Automatic and, if you like, a name. Your choice beats detection and is remembered. If other access points look like the same device, they're listed and you decide whether to include them.
- **In the panel.** The Network row shows the device with its signal and, when expanded, the button to switch to the strongest. On a network cable it stays as it was.
- **In the menu bar.** One more item, off by default: "Router", "Extender" or the name you chose. Turn it on in Settings › Menu Bar.
- **Location permission, for Wi-Fi only.** macOS only shows access points with this permission: it's requested when you use the tab or turn on the menu bar item, never at launch. Your location isn't read; networks, addresses and names stay on your Mac.

## 0.9.0 · 2026-12-17

Space: what changed, not just what takes up room.

### New features
- **What Changed.** After a whole-disk scan, Tools › Space tells you when free space dropped in the last 7 days ("Wed 3 Dec, 9:00–14:00: 8 GB less") and what has grown since the previous scan, at the level that really explains the growth. One click shows it in the map.
- **Arrived in the last 7 days.** Even on the first scan: the folders that received the most new files. It also catches files with fake dates, like iPhone firmware stamped 2007.
- **Purgeable space.** Next to free space, how much macOS frees on its own when needed: it explains why the Finder may show a different number.

### Improvements
- **Remembered scans, under your control.** The last 4 whole-disk scans stay on your Mac in a separate file readable only by your user; turn them off or delete them in Settings › General.

## 0.8.1 · 2026-12-13

Fans, in the Temperature card.

### New features
- **Fans.** In advanced mode the Temperature card shows each fan's speed in rpm, from the Mac's SMC or, on a Hackintosh, from VirtualSMC with SMCSuperIO. Empty fan headers are hidden, and on Macs without fans nothing shows up. They are read only while the panel is open.

## 0.8.0 · 2026-12-08

New Maintenance tool: disks, forgotten installers, time zone and a network test.

### New features
- **Tools › Maintenance.** Mounted disks with what they're for (system, data, Windows, EFI, installer, USB sticks), free space and what to fix. It also opens from "Why is it slow?".
- **APFS defragmentation.** When it's on for a hard drive, the apfsd process can keep the CPU busy for hours: "Why is it slow?" says so, and Maintenance shows which disk and how to turn it off.
- **Spotlight per disk.** Which data disks are indexed, and how to remove them if they only hold films or archives.
- **Forgotten macOS installers.** "Install macOS …" and InstallAssistant.pkg left on any disk, with their size and "Move to Trash" after a confirmation. Windows partitions are never touched.
- **Network test.** Speed, latency on an idle and a busy line, packets lost towards the router and the internet, Ethernet link speed; at the top, one sentence saying where the problem is.
- **Time zone.** A warning when automatic time can't find your location because the Mac has no Wi-Fi.

### Improvements
- **Commands that need the password open in Terminal.** Turning off defragmentation or removing a disk from Spotlight needs the password: the app opens the command in Terminal, where you read it before entering it.
- **EFI and installer partitions can be unmounted from here**, so the Finder shows fewer disks.

## 0.7.6 · 2026-11-24

Pick your accent color.

### New features
- **Accent color of your choice.** In Settings › General: What's Going On green, the macOS accent color, or your own.

### Improvements
- **Builds from a clone.** Sguardo, the design system, comes with `git clone --recursive`: building from source has everything it needs.

## 0.7.5 · 2026-11-24

A new look: the shapes, colors and motion of Sguardo, the design system shared by our apps.

### Improvements
- **Redesigned settings.** Rows on a translucent layer with a thin outline, capsule menus and short notes under each group. The tab bar floats at the bottom and shows the name of the selected tab; ⌘1…⌘5 work as before.
- **Cleaner panel.** Metric cards have softer corners and a light border; "Why Is It Slow?" is a capsule button. Glass stays only on the buttons at the bottom.
- **Tools, first-run guide and What's New in the same style.** Capsule buttons, the same tab bar as the settings, What's Going On green as the accent color. Uninstall is red, because it moves the app to the Trash.

## 0.7.1 · 2026-11-17

More security: tighter signing, private history, diagnostics without app names.

### Improvements
- **Tighter signing against code injection.** The app uses the macOS hardened runtime: another program can no longer inject code into it to borrow the permissions you gave it.
- **History readable only by your user.** The folder and file of the 7-day history are no longer accessible to other users of the Mac.

### Bug Fixes
- **Diagnostics no longer contain app names.** Quitting, force quitting or uninstalling an app leaves only the event, without the name.

## 0.7.0 · 2026-11-07

Why is it slow: today's causes in one answer, a week of history, what starts by itself and who intercepts the keyboard.

### New features
- **Why Is It Slow?** A button under the sentence looks for the causes right now with fixed rules and ranks them, most serious first, each with its numbers and what to do: not enough memory, processes busy for a long time, Spotlight, disk, heat, keyboard, orphaned startup items, days since the last restart. With Apple Intelligence on, one click rewrites it in plain words, on your Mac.
- **System processes.** macOS and root processes too (invisible before): one at 95% for 40 minutes shows up in the sentence, in the CPU details and in the answer, with what it does and whether to worry.
- **7-day history.** CPU, memory, swap and free space, one point per minute, in 24-hour and 7-day charts. Numbers only, saved on the Mac; turn it off or delete it in Settings › General.
- **Tools › Startup.** What starts by itself (LaunchAgents and LaunchDaemons) and what's left of apps that are gone. Your user's orphans can be disabled or moved to the Trash, after a confirmation.
- **Tools › Keyboard.** The apps intercepting keys right now, actively or only listening, with the delay measured by macOS. No permissions needed.
- **Two new alerts.** Growing swap (more than 500 MB in 30 minutes) and runaway process (system ones included, for over 10 minutes). If you update, they start off in Settings › Alerts.

### Improvements
- **Disk: alert under 15%.** It used to fire under 10%, when the Mac was already slow; if you had the old default you move to the new one. The sentence and the alert also say in how many days it will be full.
- **Memory explained.** How much data sits in compressed memory, how swap changed in the last 30 minutes and how fast it's writing now; the heaviest apps include their compressed part.
- **Thermal state and Spotlight.** macOS's thermal state and Spotlight indexing in the CPU details; heat that reduces performance enters the sentence.
- **Uptime, always.** No longer only with the panel open; after two weeks the sentence suggests a restart, without alerts.
- **Alerts stay for serious things.** Orphaned startup items, days of uptime and mild heat show in the panel and the sentence, never as notifications.

## 0.6.0 · 2026-10-16

Really uninstall apps, see who uses energy, disk and network, and free up space faster.

### New features
- **Uninstall apps.** The app and everything it leaves in the Library, including the vendor's folder (Google/Chrome), with size and last use. Everything goes to the Trash, after a confirmation.
- **Energy, disk and network per app.** In Tools › Apps: the watts of each app, disk reads and writes, data received and sent.
- **List view with multiple selection.** Next to the map, a table you sort by column: check several items, even from different folders, and move them to the Trash together.
- **Analyze a folder.** Home, Downloads, Documents or any folder, without reading the whole disk.
- **Filter by kind.** Click a kind in the legend and the map shows only that.
- **Search the whole Mac.** Files by name with Spotlight, largest first, even without reading the disk.
- **Recovered so far.** How much you've moved to the Trash since you opened Tools.
- **Power and processor in the panel.** The power adapter and its watts, energy into or out of the battery, capacity in mAh; processor name, load average, uptime.
- **What's New screen.** This page after every update, then in Settings › Updates.

### Improvements
- **Disk reading on every core.** Folders are read in parallel and at high priority: much faster, especially on Apple silicon.
- **Project folders.** Recognized by their project file and grouped by tool (Node.js, Rust, Swift, Python, Gradle…), each with the command that rebuilds it and whether it's rebuilt or downloaded again. The big button only moves those idle for a month.
- **Developer tool caches.** npm, pip, Cargo, Gradle, Homebrew, CocoaPods, Playwright and more in a single tip: they download again on their own.
- **Xcode archives.** A tip of their own: they can't be recreated, so they open in the Finder instead of going to the Trash.

### Bug fixes
- **No more fake projects.** Folders merely named like tool folders (Pods, venv, the global ~/.gradle cache) are no longer offered as rebuildable without their project file.
