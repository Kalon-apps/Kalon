--[[@LAUNCHER@
name = "Kalon Colours"
description = "Colour the Kalon status bar from the wallpaper or a palette such as Nord, Gruvbox or Catppuccin."
symbol = "paintpalette"
app = "@ICON@"
words = "bar"
argument = "wallpaper, nord, gruvbox…"
output = "notify"
choices = @PALETTE_CHOICES@
]]
local typed = @LAUNCHER@.query:lower():gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", "-")
local names = {@PALETTES@}
-- A few letters are enough, as long as they fit only one name.
local hit, count = nil, 0
for _, n in ipairs(names) do
  local plain = n:lower():gsub("%s+", "-")
  if plain == typed then hit, count = n, 1; break end
  if typed ~= "" and plain:sub(1, #typed) == typed then hit, count = n, count + 1 end
end
if count ~= 1 then return "Choose one of: " .. table.concat(names, ", ") end
@LAUNCHER@.exec({"@KALON@", "do", "bar.colors." .. hit})
return "Kalon colours: " .. hit
