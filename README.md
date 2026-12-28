<img src="docs/icon.png" width="128" alt="A hand holds a round mirror, and the face of a woman fills it">

# Kalon

A status bar for the Mac that takes its colours from your wallpaper. *Kalon* (καλόν) is Greek for beautiful.

<table>
<tr><td width="50%"><img src="docs/pictures/screenshot.jpg" alt="The control center"><br>The control center</td><td width="50%"><img src="docs/pictures/colours.jpg" alt="One bar, four wallpapers"><br>One bar, four wallpapers</td></tr>
<tr><td width="50%"><img src="docs/pictures/pick.jpg" alt="The wallpaper picker"><br>The wallpaper picker</td><td width="50%"><img src="docs/pictures/settings.jpg" alt="Every size, space and corner"><br>Every size, space and corner</td></tr>
</table>

## Features

- **Widgets:** workspaces, music, clock, volume, brightness, Wi-Fi, Bluetooth, battery, privacy dots, menu bar icons
- **Fully customizable:** font, size, color, margin, padding, corner radius, opacity and click action for each widget
- **Drag and drop layout:** left, center, right, or another bar
- **Multiple bars** on any edge, with saved bars to switch between
- **Dynamic theming** from the wallpaper, or palettes such as Catppuccin, Gruvbox, Nord, Tokyo Night and Rosé Pine
- **App theming:** Ghostty, kitty, Neovim, VS Code, Zed, Obsidian, Firefox, Spotify and more
- **Wallpaper picker** with four layouts
- **Control center:** Wi-Fi, Bluetooth, Night Shift, Do Not Disturb, sound output, per-app volume, media controls
- **Calendar** with your events and holidays
- **Notifications** with reply and actions
- **Notch shelf** for drag and drop, with AirDrop
- **Extensions:** AI usage, GitHub, lyrics, weather, air quality (AQI), Pomodoro timer, to-do, screenshots, screen recording, system monitor, network speed, VPN, world clock, exchange rates and more
- **Lua API** for your own widgets
- **Auto-hide**, and hides the macOS menu bar
- **Concave corners** where the bar meets the screen edge
- **Panel animations** in six styles, with adjustable speed
- **Screen zoom** in steps of your own, around the pointer, with keyboard shortcuts
- **Keep awake**, also with the lid closed
- **Window manager integration** with Galene, and gaps that follow the bar
- **Settings app**, plus one TOML file with live reload

## Install

You need a Mac with Apple Silicon and macOS 15 or later.

```sh
brew tap kalon-apps/tap
brew trust kalon-apps/tap
brew install --cask kalon
```

Or take the disk image from the [releases](https://github.com/Kalon-apps/Kalon/releases) and drag the app into Applications.

macOS stops it the first time, because it is not registered with Apple. Open it once, then go to System Settings, Privacy & Security, and click **Open Anyway**.

Kalon asks for a permission only when something needs it. The [guide](docs/guide.md) says which and why.

To build it yourself, see the [guide](docs/guide.md).

## Where it comes from

Kalon would not exist without [Noctalia](https://github.com/noctalia-dev), the shell for Linux that showed how good this can feel. Its palettes and app themes are used here.

Thanks also to [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) by Jonas van den Berg, [Lua](https://www.lua.org), and LobeHub for the logos of AI usage. Their licences lie beside the parts they belong to.

## Family

Works alone. Better together.

<table><tr><td align="center"><a href="https://github.com/Kalon-apps/Kalon"><img src="docs/family/kalon.png" width="56" alt=""><br>Kalon</a><br><sub>the bar</sub></td><td align="center"><a href="https://github.com/Kalon-apps/Thyra"><img src="docs/family/thyra.png" width="56" alt=""><br>Thyra</a><br><sub>the launcher</sub></td><td align="center"><a href="https://github.com/Kalon-apps/Theke"><img src="docs/family/theke.png" width="56" alt=""><br>Theke</a><br><sub>the file manager</sub></td><td align="center"><a href="https://github.com/Kalon-apps/Galene"><img src="docs/family/galene.png" width="56" alt=""><br>Galene</a><br><sub>the window manager</sub></td></tr></table>

## Licence

[PolyForm Noncommercial 1.0.0](LICENSE.md). You may use Kalon, change it and share it for free, but not sell it or use it commercially. The parts that come from others keep their own licences.
