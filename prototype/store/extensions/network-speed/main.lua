local function amount(bytes)                                   -- always as wide, so the bar does not move
  if bytes < 1e6 then return string.format("%3.0f KB", bytes / 1e3) end
  if bytes < 1e8 then return string.format("%3.1f MB", bytes / 1e6) end
  return string.format("%3.0f MB", bytes / 1e6)
end
local total = { down = 0, up = 0 }
kalon.on("system", function(now)
  total.down, total.up = total.down + now.down * 2, total.up + now.up * 2
  local parts, show = {}, kalon.settings.show or "both"
  if show ~= "up" then parts[1] = "↓" .. amount(now.down) end
  if show ~= "down" then parts[#parts + 1] = "↑" .. amount(now.up) end
  local quiet = kalon.settings.quiet and now.down + now.up < 20e3
  kalon.show { text = quiet and "" or table.concat(parts, " "), panel = {
    { type = "text", icon = "arrow.down", text = "Coming in", detail = amount(now.down) .. "/s" },
    { type = "text", icon = "arrow.up", text = "Going out", detail = amount(now.up) .. "/s" },
    { type = "note", text = "About " .. amount(total.down) .. " in and " .. amount(total.up) .. " out since the bar started." },
  } }
end)
