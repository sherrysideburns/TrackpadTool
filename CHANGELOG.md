# Changelog

All notable changes to TrackpadTool, newest first.
From 0.1.0, the first public release, versions follow [semantic versioning](https://semver.org): 0.1.1 is a fix, 0.2.0 adds features.

## 0.5.0 — 2026-12-30

- **Start with a combo:** on first start the welcome window lets you pick Chill, Work or Music, each with pictures of its gestures, or start without a combo. Get started opens the Combos page with your choice switched on. Nothing is switched on before you click it. This replaces the Windows-style setup, so TipTap tab switching is no longer on from the start. If you already use TrackpadTool, your setup stays as it is.
- **Snap spots:** point at a window and hold ⌃⌥Space to see where it can go: a glowing left and right half on every display, or three thirds on a display at least twice as wide as it is high. The window you picked gets a thin outline; let go and everything disappears. Nothing is moved yet. It is on to start with, works without Advanced mode, and you can switch it off or choose another key in General › Snap spots.
- **Hidden tab test:** hold Option and click the menu bar icon to see which windows and tabs of Chrome and Safari TrackpadTool can read, and how long it takes. It is a test for a possible window picker; the names are shown on screen only and forgotten when the window closes.
- **Clearer combo names:** the ready combos are now Everyday, Window manager and Music remote instead of Chill, Work and Music. Your setups and combo files keep working as before.
- **Clearer tile names:** on the swipe rows Windows is now Hide & switch, Media is now Volume & tracks and Overview is now Desktops. In the corner clicks Media is now Music buttons and Overview is now See everything. Every tile does what it did before.

## 0.4.0 — 2026-12-28

- **Says it right away when Accessibility is off:** macOS sometimes takes the Accessibility permission away after an update or a restart, and then gestures do nothing. TrackpadTool now shows it at once: the menu bar icon gets a small warning mark, and a notification says so once (click it to open the right page of System Settings). The menu has an "Open Settings…" button that opens Privacy & Security › Accessibility. Once you allow TrackpadTool again, the icon goes back to normal and gestures work without restarting the app. Right after a start macOS can report the permission as off for a moment; TrackpadTool only warns you when it is still off at the next check, a few seconds later.
- **Hide the calibrate button:** a new switch in General, "Show calibrate button in menu", shows or hides the "Calibrate force press" button in the menu under the menu bar icon. It is on to start with. Force press keeps working either way, and "Calibrate…" in General's Force press section is still there.
- **Problem reports say how often macOS paused click watching:** macOS sometimes switches off TrackpadTool's click watcher for a moment when it answers too slowly. TrackpadTool already switched it back on at once; now it also counts how often that happens. The problem report shows the number for this session, and the log notes it at most once a minute.
- **Says when there's no trackpad to read:** when a Magic Trackpad drops out (Bluetooth, sleep) and no other trackpad is there, the menu shows "No trackpad found". Once it's back, gestures work again by themselves within about 10 seconds, or as soon as you open the menu, without restarting the app; a trackpad that drops out and comes back between two checks is noticed too. If a macOS update removes something TrackpadTool needs to read the trackpad, the menu says "This macOS version isn't supported yet" instead. While gestures are paused nothing is shown. The log gets one line when the trackpad goes and one when it's back, not one every 10 seconds. A window switcher or volume slider left open when the trackpad goes away is closed.
- **Notes when a window doesn't move:** when snapping, maximizing, minimizing or bringing back a window fails, or the other app doesn't answer, the log and the problem report now say which action failed, with what error and on what kind of app, without naming the app or window. An app that doesn't answer is left alone for the rest of that action.
- **Problem reports leave out email addresses and folders:** email addresses and folder or file paths, also ones you type yourself, are now replaced before anything is shown or sent, next to your name and your Mac's name. Words right after a path can be hidden with it; "See exactly what's sent" shows the result.
- **Tells you about a new version:** once a day TrackpadTool asks GitHub for the newest release. When there is one, a small window shows what's new, with a "Download…" button that opens its page in your browser, plus "Later" and "Skip this version". In General you can switch the daily check off, or ask right away with "Check now". Nothing about you or your Mac is added to the request; GitHub sees your internet address, as with any website.
- **Warns about Rectangle and BetterTouchTool:** when one of them is running and could react to the same gestures or keyboard shortcuts, so two things happen at once, Combos and General say which app it is and what to switch off.

## 0.3.0 — 2026-12-11

- **Glass like Control Center:** the menu bar menu, the volume slider, notifications and the window switcher use Control Center's dark glass in light and dark mode alike, lifted about 15% so it isn't too dark: what's behind it stays in colour, darkened and frosted, with white text and icons; what's around the menu stays sharp. A row or group that's on shows a white circle behind its gesture, like Wi-Fi in Control Center, instead of turning into a white tile; a gesture that's off is drawn in pure white.
- **Tidier gesture lists:** an action's own settings (like "Minimize the window under the pointer" or a slider's speed) are folded away behind a gear next to the action; click it to show or hide them. A shortcut to record or an app to choose stays in view, since the action needs it.
- **Menu bar:** the Advanced mode button is gone from the menu; switch Advanced mode on or off in General.
- **Lighter on memory:** TrackpadTool now keeps as little as possible in memory while it waits in the menu bar. The Settings window, the menu bar menu (glass and the older dropdown), the volume slider, notifications and the window switcher are only made when they appear, and let go a while after they close (Settings after two minutes, the menu after one, the others after 30 seconds). Only the page you're on is built. The Combos page also builds only what you can see (the rest when you scroll to it) and checks your macOS trackpad settings just after it appears, and gesture pictures only redraw when what they show changes.
- **Settings window:** the page you're on is marked by a Liquid Glass bubble in the sidebar that glides to the page you click, instead of the blue bar; the page's icon and name sit on top of the glass, and clicking makes the bubble breathe once (it swells a little and settles back with a small bounce), also when the new page takes a moment to build, like Combos. Switching pages is quicker: the action pickers (one per gesture, about 30 on Combos in Advanced mode) now fill their menu when you open one, instead of building every menu item when the page appears.
- **New icons:** the app icon is now the three-finger swipe pictogram (three fingertips with an arrow on each side, as on the Combos page) on clear Liquid Glass: see-through glass with white fingertips, so your wallpaper shows through. The menu bar icon is the same pictogram, following the menu bar's light or dark look.
- **Menu bar, Advanced mode:** switching a row or TipTap, edge swipes or force press on now shows its gestures with their new actions while the bubble slides out, and the list fades in sooner, instead of the settings appearing (and changing) at the end of the motion.
- **Your combos load like the built-in ones:** combos you save on Combo creator, and imported ones, are in "Load a combo" on Combos and in the older dropdown (grouped in Built in, Yours and Imported), and the ◀ ▶ arrows in the menu bar step through them too. Clicking the combo's name in the menu bar opens the full list to pick one. The combo in use is recognised by what its rows do, so a combo of your own shows by your name even when its tiles have the same actions as built-in ones. Loading one also sets its TipTap, edge swipe and force press sets and its keyboard shortcuts, when it has them.
- **Volume slider:** follows your fingers smoothly again. Trackpad movement is added up and handed over once the screen is ready instead of queueing about 100 updates a second, the volume is set on its own background queue (only the newest level, so a slow Bluetooth speaker no longer holds up the slider), and the droplet only starts a new wobble when its shape visibly changes.
- **Smoother and lighter:** settings are saved in the background a moment after your last change, instead of writing the file on every slider tick or keystroke. Tile lists are worked out once per change instead of many times per redraw and per animation step, and typing a name on Combo creator no longer redraws the whole page. The trackpad listener allocates less per frame, looks for new trackpads every 10 seconds instead of every 2, and stops looking when no gesture needs the trackpad. Checking for Accessibility now waits for macOS to announce a change instead of asking every 3 seconds. Pages no longer redraw (and close open menus) when you come back to TrackpadTool and nothing changed. The log no longer gets a "Watching force presses" line every time a setting changes, only once per launch.
- **Fixes:** loading a ready combo from the older dropdown (macOS 13 to 15) now asks first when it would replace rows you set up by hand, like everywhere else. In the glass menu, the "Load combo?" question no longer opens underneath the menu, a second click on the gestures switch during its animation is ignored instead of flipping it halfway, and rows can't be switched while gestures are paused (they looked off but were on). A failed click watcher no longer retries every 3 seconds forever after it's no longer needed. A second trackpad gets its own finger ids from its first touch. The crash handler is fully set up before it's needed, and "quit normally" is always the last thing written when you quit.
- **Privacy:** what you do (tiles you pick, reports you open) is no longer written to disk at all; it stays in memory and only appears in a crash or freeze note.
- **Accessibility:** tiles on Combos work with VoiceOver, and the small icon buttons (close, remove, ⓘ) have proper names.
- **Clean-up:** the old grid menu, the old Gestures page, the Combo files screens and the cheat sheet code are removed (about 900 lines that no longer ran).
- **Combos:** a new main page. Pick what your trackpad does with tiles: one row per kind of gesture (three-finger swipes, four-finger swipes, three-finger click, four-finger click, corner clicks), one tile per row. Each row has a picture of its gesture that is also its switch: a green check means TrackpadTool handles those gestures, no check leaves them to macOS. Four-finger gestures show four fingers. Click ⓘ on a chosen tile to see what each gesture does. Load a ready combo in one click. (Tile and combo names are placeholders for now.)
- **Menu bar dropdown:** shows your combo (a switch and a tile per row, and ready combos). In Advanced mode it shows no tiles: each row's button slides out a glass bubble with the row's gestures one by one (icon, name, small action menu) and a small menu to load a set; TipTap, edge swipes and force press get their own button there too, lit white when on: click it to switch the group on or off, and its list slides out from under it in exactly the same motion as the rows (also in the wave when you switch TrackpadTool on or off). The list scrolls inside its own area with soft edges. Switching TrackpadTool on or off there runs the same wave of bubbles as in the normal menu.
- **General:** Settings (corner sizes, force press, clashes with macOS) is now part of the General page, so the sidebar is shorter.
- **Gestures merged into Combos (Advanced mode):** with Advanced mode on, the Combos page is a list: each row has its picture (the switch) with every gesture of the row beside it in a compact list (icon, name, small action menu). The tiles are gone there; "Load a set" at the top right of a row fills it in one go and shows "Custom" once you change something. "Gestures for" at the top switches to an app's own setup, and "More gestures" (TipTap, edge swipes, force press) now has a picture per group with the green check, like the rows: click it to switch the group on or off (off leaves those gestures to macOS). The separate Gestures page is gone from the sidebar.
- **New gesture pictures:** every gesture picture in the app now shows the fingers as fingertips seen from above, bold enough to read at small sizes: small chevrons for the directions of a swipe, ripples under the fingers for a click or a press, and a soft frame only where the trackpad's edges or corners matter (edge swipes, corner clicks).
- **Glass menu like the Combos page:** the menu bar dropdown now shows every row as a glass tile, the same way as the Combos page: the gesture picture as its switch, and next to it the row's title and tiles to pick with one click. The picture is lit white while the row is on. Switching a row on, its tiles slide out from under the picture in one smooth motion, melting with it while they move and parting at the end, and the names fade in on the way; switching off is the same motion back, faster. The change is saved once the motion is done. Pausing all gestures slides every row back under its picture one after the other (and out again when you turn them back on); loading a combo with back and forward slides its name in the direction you step and slides rows in or out as they go off or on; the white selection glides to the tile you pick; buttons give a little when pressed. Switching it off, the text goes first, the tiles flow back against the picture, shrink into a drop and are swallowed. Click the chosen tile again to see what it does. On top: gestures on/off and the combo with back and forward; below: Settings, Calibrate, Advanced mode and Quit.
- **Glass menu (macOS 26 and later):** the menu bar dropdown is now a set of loose glass tiles over your desktop, like Control Center. A tile per row shows its tile and has a circle to switch the row on or off; click the tile and it grows into a panel to pick another tile (with ⓘ), then melts back. The glass appears out of thin air first, then what's on it, and it's frosted, grey glass with light text like Control Center, so it shows your desktop while the text stays easy to read. A combo tile shows the ready combo you're using, with back and forward to load the previous or next one. Round buttons open Settings, calibrate force press, turn on Advanced mode and quit. In Advanced mode the list of every gesture sits on one pane of the same glass; on older macOS the dropdown stays as it was.
- **Glass everywhere it floats (macOS 26 and later):** the volume slider is now glass that morphs like a droplet (a round speaker button forms, then a slider like Control Center's pulls out of it and splits off, and melts back in when you let go; while the volume moves, the small handle swells into a see-through drop that stretches out behind it like a raindrop and wobbles round when it stops), the short notifications are a glass pill with an icon, and the window switcher is a glass strip whose highlight glides from app to app. They all use the same dark frosted glass, which forms first, with its content just after.
- **Current macOS look:** the app now tells macOS which SDK it was built with, so on macOS 26 and later it gets the new look (Liquid Glass) in the menu bar dropdown and the settings window.
- **Modules removed:** the switches for action groups and gesture types are gone; Combos and Combo creator already decide what's on. Every module is switched on once with this update, so nothing stays switched off without a way back.
- **Advanced mode:** the pages to set every gesture, action and shortcut yourself and Combo creator now sit under their own Advanced heading in the sidebar, and only show in Advanced mode. Everything you set up before keeps working; changed rows show as "Custom" on the Combos page. Keyboard shortcuts now only work while Advanced mode is on.
- **Actions page** (Advanced mode): every action now has its own picture of a small Mac screen showing what it does. Click one to see it large, read what it does and see the gestures that run it, each as a picture. Add a gesture by picking its picture; if that gesture already does something else, you're asked before it's replaced. Take a gesture off with ×, and change the action's options.
- **Combo creator** (Advanced mode, was Combo files): the Create tab (Create and Ready-made in one) shows every row with your current setup as the first tile, then all its tiles: ready-made, your own and imported. Besides the five rows of Combos it has TipTap, edge swipes, force press and Shortcuts (the keyboard shortcuts of the Shortcuts page), each with a few built-in sets. Pick one tile per row, give the combo a name and save it; a row picked from your setup becomes a new tile named after the combo. "Save as tile" on Your setup saves just that row as a tile (or shortcut set) of your own. Every tile has an ⓘ and an eye to show or hide it; tiles of your own and imported ones also have a bin (ready-made ones can only be hidden). Import a .tpt file and its tiles and shortcuts show up too, after you've seen what they do. My combos and Imported list the combos themselves, which can be exported to share or deleted. Combo files saved with an earlier version become tiles automatically.
- **Load a set** (Advanced mode): on Combos, on every row and on TipTap, edge swipes and force press, and in the menu bar dropdown's bubbles, the sets are grouped in Built in, Yours and Imported, so what you save on Combo creator is right there. The Shortcuts page has "Load a set" too; loading one replaces your shortcuts (it asks first when yours aren't saved).
- **Stage Manager removed:** the Stage Manager page, its actions and its separate gesture setup are gone. Gestures set to a Stage Manager action go back to the macOS default, also in combo files you load.
- **Volume slider:** a new Media action for an up or down swipe (three or four fingers, or from the top or bottom edge). Swipe, keep your fingers down and the volume follows them until you lift them, with its own volume bubble. Choose how fast it slides.
- **Force press in the corners** (Advanced mode): each corner of the trackpad can have its own force press action. A corner left on "Same as Force press" does what Force press does.
- **Minimize the window under the pointer:** a new option for Minimize window, so it minimizes the window you point at instead of the front one. Off at first.
- **Bring back all minimized windows:** a new Windows action that brings every minimized window back from the Dock at once.
- **Calibrate force press** now opens in its own window, also straight from the menu bar dropdown.
- **Action menus** are grouped by what they do: Windows, Snapping, Apps & switching, Tabs, Editing, Media, Screenshots, Mission Control & Spaces, Stage Manager and Other.
- **Fix:** a force press in a corner no longer runs the corner click's action as well when you let go.

## 0.1.0 — 2026-11-27
First public release.

- **Gestures:** three- and four-finger swipes and clicks, TipTap, swipes in from the edge, corner clicks and (in Advanced mode) force press, each with its own action, also per app.
- **Windows:** hide and restore all apps, a ⌘Tab-style app switcher, minimize and bring back, snapping to halves, quarters, thirds and two-thirds, maximize, center, move to the next display.
- **More actions:** tabs, editing (copy, paste, undo, find…), media keys, screenshots, Mission Control, App Exposé, Show Desktop, Launchpad, Spaces, Spotlight, Stage Manager, middle click, a keyboard shortcut of your choice, or opening an app.
- **Keyboard shortcuts** (Advanced mode): run any action from anywhere, including Rectangle's window shortcuts with one click.
- **Combos:** save your setup, or parts of it, as a `.tpt` file to share; imported files are always shown for review first.
- **Welcome window** on first launch, with help allowing Accessibility and a choice between a Windows-style setup and starting empty.
- **Report a problem:** send a report by email or as a GitHub issue; your name, your Mac's name and your home folder are taken out, and you see the whole report first.
- **Private by design:** nothing is sent anywhere by itself; the error log only records errors, crashes and freezes.
- Numbering starts again at 0.1.0; the development versions before it are listed below.

## Development history (before 0.1.0)
These versions were only used during development.

### dev 0.13 — 2026-11-19
- **Report a problem:** new window (Settings › General › About, or from the "stopped unexpectedly" notice) to describe what went wrong and send a report by email or as a GitHub issue, or copy or save it. It holds the TrackpadTool and macOS version, Mac model, modules that are on and the last error-log lines; your name, your Mac's name and your home folder are taken out, and your settings are only included if you tick the box. "See exactly what's sent" shows the whole report first.
- **After a crash:** when TrackpadTool stopped unexpectedly last time, it asks once whether you want to send a report.

### dev 0.12 — 2026-11-19
- **Welcome:** a welcome window on first launch explains what TrackpadTool does, walks you through the Accessibility permission, and lets you choose the Windows-style setup or start empty. Settings › General › About can show it again (without touching your setup).
- **Advanced mode:** Middle click is now a normal module and action; Force press (gestures, module and its settings on General) moved to Advanced mode. A force press you already use keeps working and stays visible.
- **About:** new About section on General with version, developer, a link to GitHub, the welcome screen and Quit.
- **Privacy:** the error log no longer records every gesture and force press; what you do is only kept in memory and appears in a crash or freeze note. Only errors, crashes and freezes are written to the file.
- **App ID:** TrackpadTool's ID is now `com.sherrysideburns.TrackpadTool` (and its `.tpt` file type ID too). After updating, allow Accessibility once more, and switch Open at login on again if you use it. Settings, combos and old `.tpt` files are unaffected.
- **Energy:** the status checks (Accessibility, Stage Manager) only run while a TrackpadTool window or the dropdown is open.
- **Combos:** using a combo that was placed straight into the Imported folder now also lists what to check first (apps it opens, keys it presses).
- **README:** rewritten for people installing the app: features, install steps, privacy, building it yourself.

### dev 0.11.2 — 2026-11-19
- **Screenshots, Spotlight, Spaces:** these actions use your own shortcut from System Settings › Keyboard › Keyboard Shortcuts (for example a changed “Copy area to clipboard”), not always the standard one. A switched-off screenshot shortcut is taken directly instead; for Spotlight and Spaces a note says it's switched off.
- **Force Quit, Spotlight:** ⌘, ⌥, ⌃ and ⇧ are now pressed as real keys around these shortcuts, because macOS checks that they're held down.

### dev 0.11.1 — 2026-11-19
- **General:** removed the action self-test again (it was only used to check 0.11).

### dev 0.11 — 2026-11-19
- **Keyboard layouts:** editing, tab and Lock Screen actions press the right key on AZERTY, QWERTZ and Dvorak (Select all no longer quits apps on AZERTY, Undo no longer closes windows).
- **Trackpads:** a trackpad connected after login (Bluetooth, desktop Macs) is picked up; two trackpads can't confuse the gesture reader; the trackpad list is checked every 10 s instead of every 2 s (less energy).
- **Swipes:** after a swipe, the next two-finger scroll is no longer swallowed.
- **Accessibility:** when Accessibility is allowed again after being taken away, clicks, force press and scroll holding work again without restarting.
- **Shortcuts:** shortcuts need ⌘, ⌥ or ⌃ (or an F-key) to work everywhere, so a plain key can't block typing; combos with such shortcuts are refused and the import review lists every keyboard shortcut; shortcuts are only re-registered when they change.
- **Screenshots:** Screenshot of a window starts in window mode directly, so a stray Space can't reach the front app.
- **App switcher:** jumping to the previous app no longer flashes the switcher.
- **Edit menu:** TrackpadTool's own Edit menu has Undo, Redo, Cut, Paste and Match Style, and Find.
- **Error log:** no more false “Not responding” lines after the Mac sleeps.
- **Combos:** import hardening: hidden zero-width characters refused, repeated shortcut ids renumbered, only ordinary files read.

### dev 0.10.1 — 2026-11-19
- **Three/four-finger swipes:** the page no longer scrolls before a swipe's action. Trackpad scrolling is held back while 3 or 4 fingers are down (only for finger counts that have a swipe set), until all fingers lift, including the momentum after. A scroll already under way is ended cleanly. A mouse wheel is never affected.

### dev 0.10 — 2026-11-19
- **Screenshots:** new module: area (moved from Editing), whole screen, a window, area or screen to the clipboard, and the screenshot & recording toolbar (⇧⌘5).
- **Mission Control and Spaces:** new module: Mission Control, App Exposé, Show Desktop and Launchpad / Apps (sent straight to the Dock, no shortcut needed), Space to the left/right (⌃← / ⌃→), Spotlight and Lock Screen.

### dev 0.9.1 — 2026-11-19
- **Settings:** Gesture settings (corners, force press, clashes with macOS) and Permissions moved onto the General page; both left the sidebar. Links on the Gestures page now point to General.
- **Shortcuts:** the Shortcuts page only shows in Advanced mode. Shortcuts you already set keep working when Advanced mode is off.

### dev 0.9 — 2026-11-19
- **Shortcuts:** new Shortcuts page (Rectangle clone): keyboard shortcuts that run any action from any app, each with an action menu like the Gestures page; one button adds Rectangle's window shortcuts (⌃⌥ arrows, U/I/J/K quarters, D/F/G thirds, E/T two-thirds, ↩ maximize, C center, ⌫ restore, ⌃⌥⌘→ next display); shortcuts taken by another app are flagged.
- **Actions:** window snapping: left, center and right third, left and right two-thirds; all snapping actions are now available in simple mode.
- **Shortcuts:** Advanced mode: gap between snapped windows (0–40 pt) and “When an app opens”, which snaps an app's first window into a chosen place each time it starts.
- **Actions:** more editing actions: Find, Find next, Save, New document, Delete word, Go to start/end of line, Go to top/bottom, Emoji & symbols, Screenshot of an area.
- **Combos:** keyboard shortcuts are a combo part (export, import, cheat sheet); the import review lists every gesture a per-app setup changes, e.g. “In Spotify · Three fingers · Swipe left → Next track”.

### dev 0.8 — 2026-11-19
- **Actions:** Editing module: Copy, Paste, Cut, Undo, Redo, Paste without formatting, Select all (Cut, Undo, Redo, Paste without formatting and Select all in Advanced mode).
- **Actions:** Media module: Play/Pause, Next track, Previous track, Volume up, Volume down, Mute, sent like the keyboard's media keys (next/previous track in Advanced mode).
- **Settings:** new Gesture settings page with corner sizes, force press strength and calibration, and clashes with macOS gestures; the Gestures page now only lists gestures, with one-line notes.
- **Settings:** the Stage Manager page only shows in Advanced mode (its options and Stage Manager gestures keep working).
- **Combos:** cleaner Combos page: Save as combo… and Import… with a ⋯ menu for the rest, tabs at the top, Ready-made split into complete setups and small combos, rows with Use and a ⋯ menu that fold open for details, and messages as a banner that fades.
- **Combos:** apps not on this Mac: the import review marks each app Installed or Not on this Mac and lets you untick it; setups for missing apps are kept and start working once the app is installed (shown as “waiting until installed”).

### dev 0.7.4 — 2026-11-19
- **Fix:** no more 6-second freezes: requests to other apps' windows give up after half a second, TrackpadTool never sends them to itself, and the app switcher no longer asks every app for its windows on each swipe.
- **Fix:** the click watcher runs on its own thread with its own copy of the settings, so clicks and drags never wait for TrackpadTool; if macOS pauses it anyway, a held click is dropped instead of getting stuck.
- **Fix:** Magic Mice are no longer read as trackpads; with two trackpads, each keeps its own fingers; a trackpad connected later is picked up within a few seconds; the trackpad reader's shared values are thread-safe.
- **Fix:** a thumb resting in a trackpad corner no longer turns an external-mouse click into a corner click; a light tap-and-drag no longer counts as a force press.
- **Security:** imported combos: shortcut labels are rebuilt from the actual keys (a file can't show ⌘C while pressing ⌘⌫); at most 256 KB is ever read; names, notes and version labels with hidden or text-direction characters are refused.
- **Error log:** crash notes only use crash-safe calls; the log rotates while running at 1 MB and no longer repeats the same warning every few seconds.
- **Fix:** using two combos within a second no longer overwrites a backup; one action an older version doesn't know drops only that gesture instead of resetting all settings.
- **Speed:** less work on the Combos page and import review per redraw, one shared status timer, reused date formats in the log, log notes written in the background, cheat sheets and the log open without waiting.

### dev 0.7.3 — 2026-11-18
- **Gestures:** force press calibration: Calibrate… opens a pad you force click three times; TrackpadTool measures the pressure at which your Mac gives its force-click buzz, and “Force needed: Match macOS” then runs the action together with that buzz.
- **Fix:** force press checks the pressure on every trackpad reading, so it reacts sooner; the unused pressure monitors are gone.

### dev 0.7.2 — 2026-11-18
- **Fix:** force press is read from the trackpad's own pressure data (macOS only sends force-click events to the app under the pointer). Pressing on to about 1.8× the pressure of your click, while still holding, is a force press.
- **Gestures:** “Force needed” (Light, Medium, Firm) sets how much harder than a normal click you have to press.
- **Error log:** the pressure of the first 30 clicks per session is logged, so the force press threshold can be tuned.

### dev 0.7.1 — 2026-11-18
- **Fix:** force press is caught three ways, whichever comes first; the log notes which way works on your Mac.
- **Settings:** force press is no longer hidden in the simple view.
- **Modules:** Three fingers and Four fingers are gesture modules: switch one off to hand all those gestures back to macOS.
- **Combos:** the cheat sheet explains what each action does.
- **App:** Settings › General names SherrySideBurns as the developer (also in the app's copyright line).
- **Error log:** the Combos page notes its actions in the log.

### dev 0.7 — 2026-11-18
- **App:** new icon: a white three-finger hand on a navy-to-azure gradient. The menu bar shows the same hand, following light and dark mode, dimmed while gestures are paused.
- **Combos:** Profiles are now Combos (page, tabs and buttons): Ready-made, My combos, Imported.
- **Combos:** save and export per part: click icon tiles (Three fingers, Four fingers, TipTap, Edge swipes, Corner clicks, Force press, Stage Manager, Per-app setups) to choose what goes in; a summary says what the combo holds and which modules it needs.
- **Combos:** import per part: the review shows the parts in the file, lists every gesture it changes and the modules it switches on, and lets you keep the rest of your setup or reset it to macOS default.
- **Combos:** using a combo replaces only the parts it holds; combo rows show part icons and what's inside.
- **Combos:** three small ready-made combos: Corner snapping, Snap on four fingers, Stage Manager flow.
- **Combos:** .tpt format version 2 records the parts in a file; older files still import as complete combos.

### dev 0.6.2 — 2026-11-18
- **Gestures:** corner clicks: new Tiny size, and an “All corners” picker that sets all four at once.
- **Error log:** being stopped by a rebuild, logout or Activity Monitor counts as quitting normally.

### dev 0.6.1 — 2026-11-18
- **Fix:** opening the Stage Manager page no longer freezes TrackpadTool.
- **Fix:** Stage Manager changes run in the background, and settings pages only redraw when something actually changed.
- **Error log:** new error log in ~/Library/Logs/TrackpadTool: errors, crashes, freezes longer than 4 seconds, and an unexpected end of the previous session. Settings › General › Error log: Open, Show in Finder, Copy, Clear.
- **Error log:** after an unexpected stop, the dropdown and the General page say so, with a Show log button.
- **Fix:** a settings file that can't be read is kept as a copy and logged, instead of being silently replaced.

### dev 0.6 — 2026-11-18
- **Settings:** Advanced mode (General page, off by default): the simple view leaves out rarely used actions and modules. Anything already set up keeps working and stays visible.
- **Menu bar:** calmer dropdown: shows only gestures that do something, with “Show all gestures” for the rest.
- **Menu bar:** action menus are grouped: macOS default and Do nothing on top, one submenu per module; actions that don't fit a gesture aren't offered.
- **Gestures:** corner clicks: set each trackpad corner to Off, Small, Medium or Large, with a drawing of the trackpad.
- **Stage Manager:** new Stage Manager page with its macOS options.
- **Stage Manager:** separate gesture setup while Stage Manager is on.
- **Profiles:** .tpt files also carry the Stage Manager gesture setup and corner sizes.

### dev 0.5.1 — 2026-11-18
- **Profiles:** importing a .tpt file no longer replaces your setup: after the review it is added to a new Imported tab.
- **Profiles:** the Profiles page has three tabs: Ready-made, My templates and Imported.
- **Profiles:** every profile has a Cheat sheet button; Show in Finder and Delete moved into a ⋯ menu.

### dev 0.5 — 2026-11-18
- **Switcher:** the window switcher is now a ⌘Tab-style app switcher, most recently used first.
- **Switcher:** switching brings the whole app forward, unhides it, and brings back a window if all were minimized; a quick swipe jumps to the previous app.
- **Profiles:** new Profiles page: four ready-made setups and your own templates.
- **Profiles:** export and import setups as .tpt files; double-clicking a .tpt opens a review before anything changes.
- **Security:** imported files are checked (size, format, known gestures and actions only); files never contain code or folder paths; a backup is made before every change, with Undo.
- **Profiles:** cheat sheet: a page listing what every gesture does.
- **Fix:** three- and four-finger clicks count again when fingers are placed at a relaxed pace.

### dev 0.4.1 — 2026-11-17
- **Fix:** click-and-drag works again while a multi-finger or corner click has an action.
- **Fix:** a three- or four-finger click only counts when those fingers land together.
- **Fix:** clicks ignore touch data older than 0.3 seconds.
- **Change:** multi-finger and corner click actions run when you let go, not when you press.

### dev 0.4 — 2026-11-17
- **Menu bar:** click the menu bar icon for a dropdown that lists every gesture and lets you change its action.
- **App:** lives in the menu bar only; the Dock icon is opt-in.
- **Actions:** Minimize window and Bring back minimized window.
- **Actions:** Maximize or restore window, and Maximize all windows.
- **Settings:** version number shown on the General page and in the dropdown.

### dev 0.3.1 — 2026-11-17
- **Setup:** setup-signing.command creates a “TrackpadTool Dev” signing certificate so the Accessibility permission survives rebuilds.

### dev 0.3 — 2026-11-17
- **Gestures:** new gesture types, each a module: TipTap left/right, two-finger edge swipes, one-finger corner clicks, force press actions.
- **Actions:** window snapping module: halves, quarters, maximize, center, restore size, move to next display.
- **Actions:** tabs module: next, previous, new, close, reopen tab.
- **Settings:** per-app gestures.
- **Fix:** gestures that need Accessibility show a reminder bubble instead of failing silently.
- **Fix:** the clash warning reads the built-in trackpad first and flags more clashes.

### dev 0.2.1 — 2026-11-17
- **Fix:** the clash warning no longer flags Mission Control or App Exposé when they're set to Off.
- **Look:** settings window back to the standard macOS look.

### dev 0.2 — 2026-11-17
- **Actions:** Stage Manager module: stage switcher, previous stage, Stage Manager on/off, recent apps strip on/off.
- **App:** app icon, optional Dock icon, confirmation bubble.

### dev 0.1.1 — 2026-11-17
- **Fix:** builds with Apple's Command Line Tools alone (no full Xcode needed).

### dev 0.1 — 2026-11-17
- First version: menu bar app with a dropdown per gesture: three/four-finger swipes and clicks, hide all apps and restore, window switcher, modules, shortcuts and open app, middle click.
