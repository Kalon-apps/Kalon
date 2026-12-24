--[[@LAUNCHER@
name = "Hide or Show Bar"
description = "Hide the Kalon status bar, or bring it back."
symbol = "menubar.rectangle"
app = "@ICON@"
output = "silent"
]]
@LAUNCHER@.exec({"@KALON@", "do", "bar.toggle"})
