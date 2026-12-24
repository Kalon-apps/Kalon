--[[@LAUNCHER@
name = "Record Screen"
description = "Start a video recording of the whole screen, or stop the one that runs. Screen recording, record video, stop recording."
symbol = "record.circle"
output = "silent"
timeout = 30
]]
-- The same command starts and stops. The bar records, with the settings of its Screen recorder extension, which has to be on.
local said, why = @LAUNCHER@.exec({"@KALON@", "do", "record.toggle"})
return why
