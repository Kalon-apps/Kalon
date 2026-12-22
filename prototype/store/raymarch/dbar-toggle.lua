--[[raymarch
name = "Hide or Show Bar"
description = "Hide the dbar status bar, or bring it back."
symbol = "menubar.rectangle"
output = "silent"
]]
raymarch.exec({"@DBAR@", "do", "bar.toggle"})
