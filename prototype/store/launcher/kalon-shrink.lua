--[[@LAUNCHER@
name = "Shrink Picture or Video"
description = "Make a copied picture or video small enough to send by mail or chat, compress it, reduce its file size, and copy the small one."
symbol = "arrow.down.right.and.arrow.up.left"
argument = "Largest size in MB, or nothing for 10"
output = "notify"
timeout = 900
]]
-- Copy the file in Finder first (⌘C). The small copy lands beside it and is ready to paste.
local said, why, partly = @LAUNCHER@.exec({"@KALON@", "shrink", @LAUNCHER@.query})
return said or (partly and partly ~= "" and partly) or why
