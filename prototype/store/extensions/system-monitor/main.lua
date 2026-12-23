local function percent(x) return string.format("%2.0f%%", x * 100) end
local function size(bytes) return string.format("%.1f GB", bytes / 2^30) end
kalon.on("system", function(now)
  local show = kalon.settings.show or "processor"
  local text = show == "both" and percent(now.processor) .. " " .. percent(now.memory) or percent(now[show])
  local high = show == "both" and math.max(now.processor, now.memory) or now[show]
  kalon.show { icon = show == "memory" and "memorychip" or "cpu", text = text, color = high * 100 >= (kalon.settings.warn or 90) and "error" or nil, panel = {
    { type = "progress", text = "Processor", value = now.processor },
    { type = "progress", text = "Memory", value = now.memory },
    { type = "progress", text = "Disk", value = now.disk },
    { type = "text", text = "Memory in use", detail = size(now.memory_used) .. " of " .. string.format("%.0f GB", now.memory_total / 2^30) },
    { type = "text", text = "Free on disk", detail = string.format("%.0f GB", now.disk_free / 1e9) },
    { type = "button", text = "More…", action = "panel.control.system" },
  } }
end)
