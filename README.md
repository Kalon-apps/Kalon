<img src="docs/icon.png" width="128" alt="A hand holds a round mirror, and the face of a woman fills it">

# Kalon

A status bar for the Mac that takes its colours from your wallpaper. *Kalon* (καλόν) is Greek for beautiful, noble and good.

- **The bar** sits at any edge of the screen, and there can be several. What is on it, and how it looks, is up to you.
- **Panels** open from it: sound, network, Bluetooth, battery, calendar, notifications, wallpapers and more.
- **Colours** come from the wallpaper or from a palette. Your terminal, editor and other apps can follow them.
- **Extensions** add to it: weather, a timer, a to-do list, lyrics, world clock. You can write your own in Lua.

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
| Screen Recording | pictures of those menu bar icons |
| Bluetooth | the devices in the bar |
| Location | the name of the Wi-Fi network, which macOS gives only with it |
| Audio recording | the volume of a single app; nothing is recorded |
| Automation | logging out, restarting and shutting down |

macOS asks when you first use one of them. Kalon works without; what needs a permission stays off. A bar that `run.sh` started
uses the Accessibility and Screen Recording permissions of your terminal.

## Family

Kalon works alone, and together with [Galene](https://github.com/Kalon-apps/Galene), the window manager,
[Thyra](https://github.com/Kalon-apps/Thyra), the launcher, and [Theke](https://github.com/Kalon-apps/Theke), the file manager.
While a window fills a whole display in a workspace of Galene, the bar on that display makes way, as in the full screen of macOS.

## With thanks to

[Lua](https://www.lua.org), [Noctalia](https://github.com/noctalia-dev) for palettes and app themes,
[mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) by Jonas van den Berg, and LobeHub for the logos of AI usage.
Their licences lie beside the parts they belong to.
