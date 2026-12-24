--[[@LAUNCHER@
name = "Kalon"
description = "Change any setting of the Kalon status bar by typing it, such as: top gap 20, clock text size 14, blur off, look islands, edge left, colours nord."
symbol = "slider.horizontal.3"
app = "@ICON@"
words = "bar settings"
argument = "top gap 20, clock text size 14, look islands…"
output = "notify"
]]
return (@LAUNCHER@.exec({"@SETTINGS@", "change", @LAUNCHER@.query}))
