# dbar prototype: feedback to carry into the polished version

Started 2026-12-22. The owner is iterating on the throwaway prototype in fast rounds and will say when it is right. Only then does the polished rebuild start: engineered properly, more beautiful, and with less memory use.

## What the owner said

1. **Music shows Spotify only.** A film playing in IINA appeared in the music widget (its file name, with a pause icon). Other players and browsers must never appear there.
2. **Tray icons are broken.** Once the real icons replaced the grey app icons, they were cut off at the top, sat at different heights, and one icon (the grid of dots) appeared twice.
3. **The tray approach itself is not good enough.** Showing app icons as a stand-in does not look right. Find a smarter way that does not depend on the macOS menu bar.
4. **The polish isn't there yet.** The overall direction is good.
5. **The owner wants to test something else** before the polished version. Not yet said what.
6. **Screen brightness must be a widget, included by default.** The prototype has none.

## Round 2 (2026-12-22): done in the prototype

- Music follows Spotify only; no helper stays running for it.
- Tray icons come from inside each app (or a system symbol, or one chosen in settings), never the app icon. An icon is copied from the macOS menu bar only as a fallback, once that bar has stopped moving. A letter is the last resort.
- Brightness widget and slider added. Volume and brightness show their number only while changing.
- Layout chosen by the owner. Left: day and date with time, workspaces, song. Right, from the screen edge inwards: battery, control center, Wi-Fi, volume, apps. Bluetooth only inside the control center.
- Font: CaskaydiaMono Nerd Font Mono, the same as the terminal.

## Round 3 (2026-12-22): asked for

- **Everything configurable**, with one place to change everything and overrides for anything special. Done in the prototype: a widget's state, then the widget, then its group, then the shared style, then the look. Every option is listed in `prototype/config/all-settings.toml`.
- **Workspaces** can have their own height, width, font, weight and spacing, with a different gap between each pair, and a separate look for current, in use and empty. Done.
- **Named groups** with their own spacing and box. Done; brightness, volume and Wi-Fi are grouped.
- **All four edges and several wallpapers** shown in `dbar-round-3-preview.png`.
- **Extensions:** the owner's base stays fixed, and anyone can add to it easily. Design being discussed, not built.
- **raymarch:** the bar must work well alone, and connect easily to raymarch. Being discussed, not built.
- **Settings app (replaces the "theming app" idea):** one light app, like Noctalia's settings, where anything the settings file can do is easier to do visually: bar layout, looks, widgets, workspaces, wallpaper theming, and finding and installing extensions and themes. Being discussed, not built.

## Ideas noted before round 2

### Spotify only
- Listen to Spotify directly: it announces song changes to other apps, and can be told to skip or pause. This would also remove the general music helper (about 7 MB).
- Keep the allowed player in settings, with Spotify as the default, so other people can choose theirs.

### Tray icons
- Likely cause of the broken icons (not confirmed): they were copied while the macOS menu bar was still sliding into view, so each copy was cut at a different height, and one was matched to the wrong app.
- The menus do not have this problem. They are read straight from each app and work with the macOS menu bar hidden. Only the pictures are missing.
- Possible order for finding each picture:
  1. An icon the user chose in settings.
  2. The small menu bar icon stored inside the app itself, read once and tinted to the theme. Needs checking per app.
  3. A small built-in set of matching icons for popular apps.
  4. A plain themed symbol or letter. Never the full app icon.
- Trade-off: a stored icon does not change when the app changes its own, such as a connected or disconnected state.

### Screen brightness
- Work like the volume widget: icon and percentage, scroll to change, click for a slider, and a slider in the control panel too.
- Apple has no official way for apps to set the built-in screen's brightness, so this needs an unofficial system call. External monitors need a different method. Neither is tested.

## Known gaps from the build

- Windows are only kept clear of the bar for the flat look at the top. Other edges and looks cover window edges until OmniWM's gaps are changed.
- Not tried yet: skipping a song, switching to another workspace, changing volume, turning Wi-Fi or Bluetooth on or off, showing the Wi-Fi name.

## Round 4: settings app, extensions, full customization, raymarch (2026-12-22)

What the owner wants, in their terms:
- The idea is Noctalia's, for a Mac and smaller: the window manager (OmniWM) stays separate. dbar's part is theming, the bar and its extensions; raymarch is the launcher. Nothing more is needed.
- Everything can be changed to the last detail (whole bar, a group, one widget: background, transparency and so on), but a good result must need no effort. Take Noctalia's list of what exists, not its engineering.
- Show when the microphone or camera is in use.
- Not satisfied yet; keep iterating until told to do the polished rebuild.

Built:
- Settings app (separate, runs only while open): Layout, Look, Widgets, Colours, Extensions. Writes the same dbar.toml and keeps comments. Rarely used settings are folded under "Show every setting".
- One settings list (Resources/settings.toml) drives defaults, the check for misspelt names, the app's controls and all-settings.toml.
- Extensions in Lua, each in a macOS sandbox limited to what it asked for. Three examples; the store is a local folder for now.
- Mic and camera widget, folding groups, text on hover, auto-hide, extra clocks with time zones, spacers, text buttons, 5 looks, 5 palettes.
- raymarch: six commands in ~/.config/raymarch/commands (dbar-*.lua), and a click action that opens raymarch.

Not tested: camera icon, applying a wallpaper from the app, dragging widgets with a real mouse, running the commands inside raymarch, opening raymarch from a bar click.
Not built: downloading extensions from the internet, a different radius per corner.
Lesson: a failed build must stop the script. It once left an old app that opened the wrong settings file.

## Round 5: after the owner used the settings app (2026-12-22)

What the owner said:
- Very happy with the extensions.
- Get as much of Noctalia as possible (bar, launcher, settings app, notifications). Look for a workaround first; give up only on what can never work.
- Sliders felt janky. Transparency did not seem to work. Settings needs a search. Apps that follow the wallpaper must be selectable. The mic icon must offer voice isolation and input settings.
- E-ink mode is off for now, at the owner's request.

Built:
- Sliders: the bar changes once, on release or after holding still for a second. Before, every step rebuilt the whole bar with a fade.
- "Bar opacity" is first under Look, Bar and works with every look. The slider that did nothing only fades boxes behind widgets; it is now called "Box opacity" and says when there is no box.
- Search (Cmd F): results are the real controls. Everyday words work, small typing mistakes are forgiven.
- Apps that follow the wallpaper: click to switch off or on. Off marks the app's lines in ~/.config/matugen/config.toml as notes; on restores them exactly. The first change saves config.toml.before-dbar. The file shared by the bar and Claude's desktop app always stays on.
- Mic panel: input, level, mute, and voice modes per app. Apple has no way to set the mode, so dbar presses Apple's own panel, which shows for a moment.

Measured: three extensions together use about 4 MB and 0.01 s of processor time in 30 s; the bar itself is not slower with them.
Notifications: a test banner could be read after 0.3 s and offers close and show. Hiding Apple's banner is not tried yet.
Next, in this order (proposed): notifications, volume and brightness pop-ups with a session menu, extension downloads, then the rest of Noctalia's list.


## Round 6: the real product, built overnight (2026-12-23)

What the owner asked for:
- Build the actual product from the prototype, without a restart. Beautiful, solid engineering and the lowest idle memory.
- As few settings as possible on screen, yet everything can be changed, as in Noctalia and Vim.
- A polished control center with its own settings page, volume for each app, and a choice of speaker and microphone.
- All of Noctalia's themes, lyrics, and the ten most wanted bar extensions.
- Extra care for other apps' menu bar icons and for microphone and camera use, because no other bar gets them right.
- Left out on purpose: dock, desktop widgets, lock screen, window management.

Built and what is still open: see `dbar-overnight-build-report.pdf`.

Lessons:
- Opening every panel hundreds of times found a crash that no single test did.
- Memory that macOS does not take back by itself can be handed back when a panel closes. In the bar this made no difference; in the panel program it kept 34 MB instead of 50.
- macOS draws ordinary menu bar icons at 85% strength. A copy must be measured against the others, or a greyed icon looks active.
