--[[@LAUNCHER@
name = "Bar Control Center"
description = "Open Kalon's control center: Wi-Fi, Bluetooth, volume, brightness and music."
symbol = "switch.2"
output = "silent"
]]
@LAUNCHER@.exec({"@KALON@", "do", "panel.control"})
