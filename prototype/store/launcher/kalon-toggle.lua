--[[@LAUNCHER@
name = "Hide or Show Bar"
description = "Hide the Kalon status bar, or bring it back."
symbol = "menubar.rectangle"
output = "silent"
]]
@LAUNCHER@.exec({"@KALON@", "do", "bar.toggle"})
