# Kalon, the whole guide

A status bar for the Mac that takes its colours from your wallpaper. *Kalon* (καλόν) is Greek for beautiful, noble and good.

- **The bar** sits at any edge of the screen, and there can be several. What is on it, and how it looks, is up to you. With “Curve into the screen edge” it flows into that edge with hollow corners, as large as “Rounded corners”; a floating bar has none.
- **Panels** open from it: sound, network, Bluetooth, battery, calendar, notifications, wallpapers and more.
- **Colours** come from the wallpaper or from a palette. Your terminal, editor and other apps can follow them.
- **Extensions** add to it: weather, air quality (AQI), a Pomodoro timer, screen capture, a to-do list, lyrics, world clock. You can write your own in Lua.

## Build and install

You need macOS 15 or later and Apple's Command Line Tools (`xcode-select --install`). Xcode is not needed.

```sh
git clone https://github.com/Kalon-apps/Kalon.git
cd Kalon
./build.sh      # makes Kalon.app and Kalon Settings.app in build/
./install.sh    # puts both into /Applications
./run.sh        # starts the bar
```

The first build downloads [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter), which reads what is playing.
The apps are signed on your own Mac without a certificate, so macOS can ask for the permissions again after a new build.

## Settings

Open **Kalon Settings**, or click the bar with the right button. Everything is kept in `~/.config/kalon/kalon.toml`, which you can
also edit by hand: it is applied when you save it. `all-settings.toml` beside it explains every setting.

| Permission | What for |
| --- | --- |
| Accessibility | other apps' menu bar icons, the volume and brightness keys, notifications |
| Screen Recording | pictures of those menu bar icons, screenshots and screen recordings |
| Microphone | your voice in a screen recording, only when you choose it |
| Bluetooth | the devices in the bar |
| Location | the name of the Wi-Fi network, which macOS gives only with it |
| Audio recording | the volume of a single app; nothing is recorded |
| Automation | logging out, restarting and shutting down |
| Calendars | meetings and holidays in the calendar; only once you switch them on, and only reading |

macOS asks when you first use one of them. Kalon works without; what needs a permission stays off. A bar that `run.sh` started
uses the Accessibility and Screen Recording permissions of your terminal.

## Movement of panels

**Style**, under Look, Panels, "How they open", chooses how panels come, change and go. Click one to see it on a small panel.

| Style | What you see |
| --- | --- |
| Lively | The usual one: quick, and it settles with a little too much. |
| Smooth | A soft start and a soft stop, never past its place. |
| Flow | It comes out of the widget narrow and widens as it pours down. |
| Depth | The shape leads, and its content follows from a little behind. |
| Fade | It appears where it belongs and fades away. |
| Custom | A spring with your own **Damping**: 1 stops at its place, less swings past it first. |

**Movement** sets the speed of every style, and 0 turns movement off, as macOS's "Reduce motion" does. All but Lively are springs
that keep their speed when you turn them round halfway. Notifications arrive in the chosen style too; buttons, the wallpaper
picker and the pocket at the notch while you drag a file move as always.

```toml
[panel]
style = "flow"
animation = 0.45
```

## Control center

The button with the two switches in the bar opens it: a first page with buttons, volume, brightness and music, and a page each for
sound, network, battery and more. The arrow on a button, or a right click on it, opens its page.

**Arrange the buttons.** Click the pencil at the top. Now drag a button to move it, click it to switch between **Medium** (with words)
and **Small** (only the icon), and click the minus to remove it. The buttons that are not used are below, under **Add**. **Done** or
Escape ends it. With the keyboard: Tab and the arrow keys choose a button, Cmd + an arrow key moves it, Return changes its size or adds
it, and Delete removes it. "Edit the buttons of the control center" in the launcher, or `kalon do panel.control.edit`, opens it that way.

**Extensions** can be there too. Each has two switches in Kalon Settings, Extensions, under **Show in**: **Bar** and **Control
Center**. Use one or both. A right click on an extension in the bar has **Move to Control Center**. Its button opens the
extension's page inside the control center. In the file, a button of Kalon's own and an extension are both a name in one list; the
name of an extension is that of its folder:

```toml
[bar]
right = ["volume", "control", "battery", "clock"]

[control]
shortcuts = ["wifi", "bluetooth", "dark_mode", "recorder", "timer"]
small = ["dark_mode"]     # those of them with only their icon
```

An extension that is only in the control center does not run while that is closed, apart from the 45 seconds after. One that is in
the middle of something goes on, and shows in the bar until it is done: the red dot while you record, or a Pomodoro round. The
settings stay as they are.

## Wallpaper picker

**Pick a wallpaper** in the launcher, or `kalon do wallpaper.pick`, shows your wallpapers to choose from. Its settings are in Kalon
Settings, Colours, **Picker** (a comma in the picker opens them), and in the file under `[picker]`:

```toml
[picker]
width = 20      # percent of the screen, 10 to 100
height = 20
rows = 3
columns = 4     # pictures in a row
```

With 100 for both, which is the start value, the pictures fill the screen. Anything less puts them in the middle, and the blur
behind them still covers the whole screen; a click beside them closes it. In the layouts honeycomb and wall, `rows` and
`columns` are kept at any size, and the pictures get the size that fits. With `rows = 0` there are as many as fit at
`tile_size`; with a number, `tile_size` does nothing there. In depth and slices, `beside` says how many stand on each side of
the large one. The other pictures are reached by scrolling or with the arrow keys.

## Zoom

Ctrl + Cmd + = makes the whole screen larger around the pointer, 2 times at first. Press it again for the next step, 3 and then 5
times. Everything goes on as usual: videos play, and you can click and type.

| Shortcut | What it does | Name |
| --- | --- | --- |
| Ctrl + Cmd + = | Zoom in, one step | `zoom.in` |
| Ctrl + Cmd + - | Zoom out, one step | `zoom.out` |
| Ctrl + Cmd + 0 | Back to normal | `zoom.reset` |
| Ctrl + Cmd + 8 | On or off: between normal and the first step | `zoom.toggle` |

All four are in the launcher too, can be the click of a widget, and work as a command, such as `kalon do zoom.in`. Kalon Settings,
**Zoom**, has the shortcuts and everything else, and so does the file:

```toml
[zoom]
steps = [2, 3, 5]     # over 1 and up to 20, as many as you like
animation = 0.15      # seconds for a step, 0 is at once
follow = "pointer"    # or "edge": only when you push the pointer against the edge of the screen. Or "still"
pixels = "smooth"     # or "sharp": each pixel is a square
zoom_in = "ctrl+cmd+="
zoom_out = "ctrl+cmd+-"
reset = "ctrl+cmd+0"
toggle = ""           # empty is no shortcut
```

A shortcut needs Cmd, Ctrl or Option in it, or is one of the keys F1 to F12, and no app gets those keys any more. In Pages, Keynote
and Numbers, Ctrl + Cmd + - is subscript, so change one of the two if you use it.

The screen goes back to normal when it locks or sleeps, when you reload or quit Kalon, and when you change these settings. Should
Kalon ever end without doing so, start it again, and it does it then. macOS has a zoom of its own (System Settings, Accessibility,
Zoom). Kalon leaves that alone and does not zoom while it is in use. The shortcuts of the two are different: that one has
Option + Cmd + =. Kalon needs no permission for this.

## Icons of other apps

Kalon shows the icons apps put in the menu bar of macOS, and a click opens that app's own menu. **Icon colors**, on the page of
App icons, has three choices: **One color**; **Status**, where a small coloured part such as a green or red dot keeps its
colour; and **macOS**, where everything that has a colour keeps it. An app tells nobody when its status changes, but its menu
often begins with it as a word, such as "Busy". Kalon learns which picture belongs to which word and then changes the icon as
soon as it reads another one: a moment after you used the menu in the bar, when you come to the bar, when you leave the app, and
otherwise within a minute. A word it does not know yet leaves the status out until the icon was copied once, which waits for the
pointer to leave the top of the screen; macOS shows its recording dot then. For an app without such a word, Kalon believes a
status for ten minutes after it last saw the icon, and looks again when you next come to the bar, when the app starts again and
when it says something new about its icon. With One color it does not look again for a status.

**Unread numbers** are those the app shows in the Dock, also when it is not in the Dock itself. An app that shows none there, or
whose badge is switched off under System Settings, Notifications, has none here.

## Meetings and holidays

Click the clock and choose **Show my events**. Kalon reads the calendars macOS has, so add Google, iCloud or Exchange under System
Settings, Internet Accounts, with Calendars switched on. For holidays, choose Calendar, Settings, General, **Show Holidays
calendar**, or File, **New Holiday Calendar** for another country. The next meeting beside the clock is off until you switch it on.
macOS gives the permission to the program that started Kalon: open it from Applications, or switch on **Start when you log in**,
rather than with `run.sh`, where your terminal would be the one asking.

## Screen capture

Switch on **Screen Capture** in Kalon Settings, Extensions. It is a button in the control center then, and can be in the bar as well
or instead. The button opens two tabs, **Screenshot** and **Record**. Both take the full screen, one window or a region.

**Screenshot.** A screenshot is copied to the clipboard and saved to a folder, or only one of the two: the switches **Copy to
Clipboard** and **Save to Folder** say which. **Delay** waits 5 or 10 seconds first, for example to open a menu. The panel shows the
last screenshot, with buttons to open it, show it in its folder or copy it. Screenshots are PNG files at full size, without the
mouse pointer.

**Drag it out.** Drag the picture of the last screenshot, or of the last recording, into a chat, a mail, Finder or any other app. That
gives a copy of the real file, and the file stays where it is. The panel stays open. A screenshot that is not saved to a folder is
kept in `~/Library/Application Support/Kalon/recorder` for this, until you take the next one.

**Record.** Two switches say whether your microphone and the sound of your Mac are recorded. A red dot and the time show in the bar
while it records, wherever the extension is otherwise; a click on them opens a panel with **Stop**. Everything on the screen is in the recording, notifications too. Your voice
and your Mac are one track of sound, so every player plays both. A smaller resolution makes a smaller file but does not spare the
Mac, which then has to scale every picture.

Both are saved to the Desktop unless you choose other folders in the settings of the extension.

While Screen Capture is on, any program on your Mac can start it, for example with `kalon do shot.screen` or
`kalon do record.screen` (the launcher's command does). Such a start never goes unnoticed: it counts down for at least three
seconds with words on the screen, and a click on them cancels it. Only a screenshot of a window or a region needs none, because you
choose it by hand. When no bar is in sight (hidden, or behind a full screen), a recording of your own says so on the screen for a
moment.

## Notch shelf

Drag a file towards the notch, let go on **Drop here to keep**, and it waits there. A dot under the notch stands for each file. Click the
notch to open the shelf, then drag the files to where they belong. They are not moved or copied while they wait: only a note of where each
one is gets kept. What arrives in another app leaves the shelf, unless you set it to stay. A file you let go on the shelf again stays.

**By keyboard.** Open the shelf with a click or with the command **Open the file shelf**.

| Key | What it does |
| --- | --- |
| Arrow keys | Choose a file |
| Return | Open it |
| Delete | Take it off the shelf. The file itself stays where it is |
| Cmd + A | Select all |
| Cmd + C | Copy, to paste into a chat or a folder. The files stay on the shelf |
| Cmd + V | Put copied files on the shelf |
| Escape | Close |

The command **Put copied files on the shelf** does what Cmd + V does without opening the shelf: copy files in any file manager, then run
it from the launcher.

**AirDrop.** While you drag a file, a smaller field **AirDrop** shows beside the shelf's. Let go on it and the AirDrop window of macOS
opens with those files. Nothing is sent until you choose who gets it, and they are not put on the shelf. **AirDrop beside the shelf** in
the settings switches the field off.

If something cannot be kept or sent, such as a mail attachment that does not arrive, a notification says so. With **Do not disturb** on
it waits among the notifications.

## App colours

Switch an app on in **Kalon Settings**, page **Apps**. Everywhere the theme has one name: **Kalon Light** and **Kalon Dark**
(where an app has one theme with both sides, **Kalon**). Apps that are not on your Mac are not listed.

| App | What you do once |
| --- | --- |
| Ghostty, kitty, btop, zellij, Helix, Yazi, superfile, Codex, eza, Theke | nothing |
| Zed | choose Kalon Light and Kalon Dark |
| Obsidian | choose Kalon under Settings, Appearance, if it shows another theme |
| Claude Code | `/theme`, choose Kalon; light and dark then follow |
| Rex | switch on Remote Control |
| Neovim | `vim.cmd.colorscheme('kalon')` in your settings |
| Visual Studio Code | "Developer: Install Extension from Location…", `~/Library/Application Support/Kalon/vscode-theme`, then choose the theme |
| Pi | set the theme to `Kalon Light/Kalon Dark` |
| Herdr | choose Kalon Light or Dark in the theme menu |
| OBS | choose Yami and Kalon Light or Dark; new colours show after OBS starts again |
| Firefox, Zen | set `toolkit.legacyUserProfileCustomizations.stylesheets` to true; new colours show after a restart |
| delta | `git config --global --add include.path ~/.config/delta/kalon.gitconfig` and `git config --global delta.features kalon` (if you use other features, name them there too) |
| fzf | `source ~/.config/fzf/kalon.sh` in your shell settings; new shells get new colours |
| bat, Sublime Text, OpenCode, WezTerm, Alacritty, cava | the Apps page says it |
| Spotify (Spicetify) | `spicetify config current_theme Kalon`, if another theme is set; start Spotify again once, then new colours show at once |
| Cmdr | only a Cmdr built to read `~/.config/cmdr/theme.css` shows it |

Kalon cannot colour these: Chrome and Helium (a theme is an extension that is loaded by hand), Discord (only through changed
clients, which its terms forbid), Claude desktop, ChatGPT, WhatsApp, Teams, Office and Zoom (no theme files), Telegram (a theme
file is applied by hand), Raycast (themes are a paid feature imported by hand), LM Studio, Readest and IINA (no theme file
another program can write).

### Adding an app

An app is data, not code: a table in `themes/apps.toml` and a template beside it, or a folder of your own with an `app.toml`
(button **Make your own…**). The head of `store/themes/apps.toml` explains every word. In a template, `{{colors.surface.default.hex}}`
is a colour, `{{name}}` and `{{name_file}}` are Kalon and kalon, `{{mode}}` is light or dark. If the app's theme had another name
before, its `was` table says so, and Kalon moves it, once: files it changes are first copied to
`~/Library/Application Support/Kalon/before-names/` (readable by your account only; some of them may hold keys, so delete
the folder when you no longer want it). The old theme goes last, and stays where a settings file still names it.

Switching an app off puts back what Kalon set there. A theme you chose inside the app yourself stays, and so does the file.
Rex keeps its choice to itself, so while Rex is switched on, every change of colours selects Kalon's theme there.

## Family

Kalon works alone, and together with [Galene](https://github.com/Kalon-apps/Galene), the window manager,
[Thyra](https://github.com/Kalon-apps/Thyra), the launcher, and [Theke](https://github.com/Kalon-apps/Theke), the file manager.
While a window fills a whole display in a workspace of Galene, the bar on that display makes way, as in the full screen of macOS.

Galene and Kalon look after each other: when one of them quits or crashes, the other opens it again after about three seconds,
as long as it is on the list **Always Keep Running** in the settings of Galene (General). Take it off that list to close it for good.
After three ends within a minute the other one stops and tells you. A script that replaces one of them first runs
`touch ~/Library/Caches/keep-running-paused`: for two minutes nothing is opened. `run.sh` and `install.sh` do that by themselves.

## With thanks to

[Lua](https://www.lua.org), [Noctalia](https://github.com/noctalia-dev) for palettes and app themes,
[mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) by Jonas van den Berg, and LobeHub for the logos of AI usage.
Their licences lie beside the parts they belong to.
