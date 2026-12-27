--[[@LAUNCHER@
name = "Kalon Look"
description = "Change the style of the Kalon status bar: flat, capsules, floating, islands, outline."
symbol = "paintbrush"
app = "@ICON@"
words = "bar"
argument = "flat, capsules, floating…"
output = "notify"
choices = @LOOK_CHOICES@
]]
local typed = @LAUNCHER@.query:lower():gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", "-")
local names = {@LOOKS@}
-- A few letters are enough, as long as they fit only one name.
local hit, count = nil, 0
for _, n in ipairs(names) do
  local plain = n:lower():gsub("%s+", "-")
  if plain == typed then hit, count = n, 1; break end
  if typed ~= "" and plain:sub(1, #typed) == typed then hit, count = n, count + 1 end
end
if count ~= 1 then return "Choose one of: " .. table.concat(names, ", ") end
@LAUNCHER@.exec({"@KALON@", "do", "bar.look." .. hit})
return "Kalon look: " .. hit
