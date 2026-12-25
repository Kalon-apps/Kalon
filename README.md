<img src="docs/icon.png" width="128" alt="A hand holds a round mirror, and the face of a woman fills it">

# Kalon

A status bar for the Mac that takes its colours from your wallpaper. *Kalon* (καλόν) is Greek for beautiful.

<table>
<tr><td width="50%"><img src="docs/pictures/screenshot.jpg" alt="The control center"><br>The control center</td><td width="50%"><img src="docs/pictures/colours.jpg" alt="One bar, four wallpapers"><br>One bar, four wallpapers</td></tr>
<tr><td width="50%"><img src="docs/pictures/pick.jpg" alt="The wallpaper picker"><br>The wallpaper picker</td><td width="50%"><img src="docs/pictures/settings.jpg" alt="Every size, space and corner"><br>Every size, space and corner</td></tr>
</table>

## Features

- Every widget is yours to change: what it shows, its font, size, colours and what a click does
- Drag widgets to the left, the middle or the right, or into another bar
- Any margin, any thickness, any corner, any space between things
- Any edge of the screen, and several bars at once
- Make your own widget in a few lines of Lua, or turn on a ready one: weather, timer, to-do list, lyrics, AI usage
- Colours come from your wallpaper, and your terminal, editor and other apps can follow
- Hides Apple's menu bar and shows its icons in the bar
- The bar can hide too, until the pointer touches the edge
- Smooth animations, as fast as you like, or none
- One control center for sound, network, Bluetooth, calendar and notifications, and a shelf for files at the notch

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
