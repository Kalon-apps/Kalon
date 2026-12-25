<img src="docs/icon.png" width="128" alt="A hand holds a round mirror, and the face of a woman fills it">

# Kalon

A status bar for the Mac that takes its colours from your wallpaper. *Kalon* (καλόν) is Greek for beautiful.

<img src="docs/screenshot.jpg" width="820" alt="The bar with its control centre open, in the colours of an old painting">

- Change the wallpaper and the bar changes with it. Your terminal, editor and other apps can follow
- Any edge of the screen, any shape, more than one bar if you like
- Drop a file at the notch and it waits there until you need it
- Weather, timer, lyrics, screen recorder. If something is missing, write it: twenty lines of Lua are enough

## Install

You need a Mac with Apple Silicon and macOS 15 or later.

```sh
brew install --cask kalon-apps/tap/kalon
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
