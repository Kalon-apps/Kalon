local total = tonumber(dbar.run("/usr/sbin/sysctl -n hw.memsize"))

local function memory()
  local s = dbar.run("/usr/bin/vm_stat")
  local page = tonumber(s:match("page size of (%d+)"))
  local function n(k) return tonumber(s:match(k .. ":%s+(%d+)")) or 0 end
  return (n("Anonymous pages") - n("Pages purgeable") + n("Pages wired down") + n("Pages occupied by compressor")) * page
end

dbar.every(dbar.settings.seconds or 5, function()
  local idle                                                   -- the second line covers the last second only
  for line in dbar.run("/usr/sbin/iostat -n 0 -w 1 -c 2"):gmatch("[^\n]+") do
    local _, _, i = line:match("^%s*(%d+)%s+(%d+)%s+(%d+)"); idle = tonumber(i) or idle
  end
  local busy, used = 1 - (idle or 100) / 100, memory()
  local value = dbar.settings.show == "memory" and used / total or busy
  dbar.show {
    icon = dbar.settings.show == "memory" and "memorychip" or "cpu", text = string.format("%.0f%%", value * 100),
    panel = {
      { type = "progress", text = "Processor", value = busy },
      { type = "progress", text = "Memory", value = used / total },
      { type = "text", text = "In use", detail = string.format("%.1f of %.0f GB", used / 2^30, total / 2^30) },
    },
  }
end)
