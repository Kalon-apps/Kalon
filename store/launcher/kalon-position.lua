--[[@LAUNCHER@
name = "Kalon Position"
description = "Move the Kalon status bar to another edge of the screen."
symbol = "rectangle.topthird.inset.filled"
app = "@ICON@"
words = "bar"
argument = "top, bottom, left or right"
output = "notify"
]]
local typed = @LAUNCHER@.query:lower():gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", "-")
local names = {@EDGES@}
-- A few letters are enough, as long as they fit only one name.
local hit, count = nil, 0
for _, n in ipairs(names) do
  if n == typed then hit, count = n, 1; break end
  if typed ~= "" and n:sub(1, #typed) == typed then hit, count = n, count + 1 end
end
if count ~= 1 then return "Choose one of: " .. table.concat(names, ", ") end
@LAUNCHER@.exec({"@KALON@", "do", "bar.position." .. hit})
return "Bar moved to " .. hit
