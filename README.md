<img src="docs/icon.png" width="128" alt="A hand holds a round mirror, and the face of a woman fills it">

# Kalon

A status bar for the Mac that takes its colours from your wallpaper. *Kalon* (καλόν) is Greek for beautiful.

<img src="docs/screenshot.jpg" width="820" alt="The bar with its control centre open, in the colours of an old painting">

- Change the wallpaper and the bar changes with it. Your terminal, editor and other apps can follow
- Any edge of the screen, any shape, more than one bar if you like
- Drop a file at the notch and it waits there until you need it
- Weather, timer, lyrics, screen recorder. If something is missing, write it: twenty lines of Lua are enough

## What it looks like

<table>
<tr><td width="50%"><img src="docs/pictures/colours.jpg" alt="One bar, four wallpapers"><br>One bar, four wallpapers</td><td width="50%"><img src="docs/pictures/pick.jpg" alt="Pick a wallpaper with the arrow keys"><br>Pick a wallpaper with the arrow keys</td></tr>
<tr><td width="50%"><img src="docs/pictures/edges.jpg" alt="Any edge, and as many bars as you like"><br>Any edge, and as many bars as you like</td><td width="50%"><img src="docs/pictures/shelf.jpg" alt="Files wait at the notch"><br>Files wait at the notch</td></tr>
<tr><td width="50%"><img src="docs/pictures/calendar.jpg" alt="Calendar, weather, sound and battery in one place"><br>Calendar, weather, sound and battery in one place</td><td width="50%"><img src="docs/pictures/message.jpg" alt="Notifications you can answer"><br>Notifications you can answer</td></tr>
<tr><td width="50%"><img src="docs/pictures/timer.jpg" alt="A focus timer, a to-do list, a cat"><br>A focus timer, a to-do list, a cat</td><td width="50%"><img src="docs/pictures/coffee.jpg" alt="Or count your cups"><br>Or count your cups</td></tr>
<tr><td width="50%"><img src="docs/pictures/extensions.jpg" alt="Turn on only what you need"><br>Turn on only what you need</td><td width="50%"><img src="docs/pictures/settings.jpg" alt="Every size, space and corner is yours"><br>Every size, space and corner is yours</td></tr>
</table>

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
