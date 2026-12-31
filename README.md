# TrackpadTool

A menu bar app for macOS that lets you choose what your trackpad gestures do: snap and switch windows like on Windows, switch tabs, copy and paste, take screenshots, open Mission Control and more. Keyboard shortcuts can run the same actions.

By SherrySideBurns. Every change is listed in [CHANGELOG.md](CHANGELOG.md).

## What it can do

- **Combos:** pick what your trackpad does with tiles, one per kind of gesture (three- and four-finger swipes, three- and four-finger clicks, corner clicks), or load a ready combo. Click ⓘ on a tile to see what each gesture does.
- **Gestures:** three- and four-finger swipes and clicks, TipTap (rest one finger, tap another beside it), swipes in from the edge, clicks in a trackpad corner, and force press, also per corner (Advanced mode).
- **Actions:** hide and restore all apps, a ⌘Tab-style app switcher, minimize (the front window or the one under the pointer) and bring back, window snapping (halves, quarters, thirds, maximize, next display), tabs, editing (copy, paste, undo, find…), media keys, a volume slider that follows your fingers, screenshots, Mission Control, App Exposé, Show Desktop, Spaces, Spotlight, middle click, a keyboard shortcut of your choice or opening an app.
- **Actions page** (Advanced mode): every action with what it does and where you use it; attach one to a gesture from there.
- **Snap spots:** point at a window and hold ⌃⌥Space (or a key you choose in General) to see on every display where it can go: two halves, or three thirds on a very wide display. It only shows the places; the window stays where it is.
- **Per app:** give a gesture a different action in one app (Advanced mode).
- **Warns about clashes:** when Rectangle or BetterTouchTool is running and could react to the same input, Combos and General say so and what to switch off.
- **Keyboard shortcuts:** run any action from anywhere, including Rectangle's window shortcuts with one click (Advanced mode).
- **Combo creator** (Advanced mode): save rows of your setup as tiles of your own, import and export them as `.tpt` files to share, and choose which tiles show on the Combos page. Imported files are always shown for review first.
- **New versions:** TrackpadTool asks GitHub once a day whether there's a newer release and shows a small window with what's new and a **Download…** button to that release's page. **Check now** in Settings › General asks right away.

Simple by default: rarely used options only appear after switching on **Advanced mode** in Settings › General.

## Install

TrackpadTool needs macOS 13 Ventura or newer and a trackpad.

1. Download `TrackpadTool-<version>.zip` from the [latest release](https://github.com/sherrysideburns/TrackpadTool/releases/latest), unzip it and drag **TrackpadTool** into your Applications folder.
2. Open it. The first time, macOS blocks it because it isn't from an Apple-verified developer. Go to **System Settings › Privacy & Security**, scroll down and click **Open Anyway**.
3. The welcome window asks you to allow **Accessibility** (System Settings › Privacy & Security › Accessibility). TrackpadTool needs this to move windows, press shortcuts for you and notice clicks. If macOS takes the permission away later (after an update, say), the menu bar icon gets a warning mark and a notification tells you; **Open Settings…** in the menu takes you straight to the right page.
4. Choose how to start: the Chill, Work or Music combo, or without a combo, then click **Get started**. Nothing is switched on before that. With a combo, a **Try it** page follows: swipe three fingers to the left once to see it work, then click **Done** (or **Skip**). **Show welcome screen again** in Settings has a **Try a gesture** button that opens this page again without changing your setup.
5. If macOS uses the same gestures, both react. The Combos page shows you which ones to switch off in System Settings › Trackpad.

## Privacy

TrackpadTool works entirely on your Mac and sends nothing anywhere. It reads finger positions on the trackpad, not what you type or what's on screen. Its error log (`~/Library/Logs/TrackpadTool`) only records errors, crashes and freezes, and stays on your Mac unless you share it. **Report a problem…** (Settings › General) shows you the whole report before you send it yourself, by email or as a GitHub issue; email addresses, folders, your name and your Mac's name are taken out. Web addresses stay. To be safe, the words right after a folder path can be hidden along with it.

There is one exception: once a day TrackpadTool asks GitHub for the newest version of TrackpadTool. Nothing about you or your Mac is added to that request (no cookies, no identifier; only the app's name). GitHub does see your internet address, as with any visit to a website. To switch it off, go to **Settings › General** and turn off **Check for a new version once a day**; TrackpadTool then only asks when you click **Check now**. Downloading is up to you, in your browser.

## Build it yourself

You need Apple's free Command Line Tools (`xcode-select --install`). Full Xcode isn't needed.

```
git clone https://github.com/sherrysideburns/TrackpadTool.git
cd TrackpadTool
./build.sh --run
```

The app is built at `build/TrackpadTool.app`. Optional: double-click `setup-signing.command` once to create a local signing certificate, so macOS keeps the Accessibility permission across rebuilds.

## How the code is organized

- `Models.swift`: gestures, modules, actions, settings
- `SettingsStore.swift`: saves settings to `~/Library/Application Support/TrackpadTool/settings.json`
- `Multitouch.swift`: reads fingers from the trackpad (private MultitouchSupport framework)
- `GestureRecognizer.swift`: turns finger movement into swipes, TipTaps and edge swipes
- `GestureEngine.swift`: connects gestures to actions; watches clicks, corner clicks, force press and scrolling
- `ActionRunner.swift`: runs actions (keys, media keys, Dock features, screenshots)
- `Volume.swift`: the volume slider (CoreAudio) and its volume bubble
- `WindowFailures.swift`: sends the window requests to other apps and notes the ones that fail
- `WindowSnapper.swift`, `WindowSwitcher.swift`: window snapping and the app switcher
- `HotKeys.swift`, `ShortcutsPane.swift`: global keyboard shortcuts and the snap spots key
- `SnapSpots.swift`: the snap spots: which spots a display gets, when they show, and the see-through overlay
- `Moves.swift`, `CombosPane.swift`: the Combos page (rows, tiles, ready combos)
- `Profiles.swift`, `Combos.swift`: the .tpt file format
- `UserTiles.swift`, `ComboCreator.swift`: Combo creator, tiles of your own
- `SettingsView.swift`, `ActionsPane.swift`, `MenuBarPanel.swift`, `Welcome.swift`: the settings window, the Actions page, the menu bar dropdown and the first-launch window
- `TabReader.swift`, `TabTestView.swift`: the hidden tab test (Option-click the menu bar icon), which reads Chrome's and Safari's windows and tabs
- `Log.swift`: error log, crash and freeze notes
- `UpdateCheck.swift`, `UpdateWindow.swift`: the daily check for a new version and its window

Every change on GitHub is compiled automatically (see the Actions tab).

## Licence

All rights reserved. You may look at the code; please ask before reusing it.
