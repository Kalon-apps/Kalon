--[[@LAUNCHER@
name = "Bar Settings"
description = "Open Kalon's settings: layout, look, widgets, colours, wallpaper and extensions of the status bar."
symbol = "slider.horizontal.3"
output = "silent"
]]
@LAUNCHER@.exec({"@KALON@", "do", "settings.open"})
