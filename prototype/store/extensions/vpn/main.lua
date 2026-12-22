-- Every VPN that macOS knows appears here, whichever app made it.
local function quoted(s) return "'" .. s:gsub("'", "'\\''") .. "'" end
local function read()
  local all = {}
  for state, id, name in dbar.run("/usr/sbin/scutil --nc list"):gmatch("%*%s+%((%a+)%)%s+([%x%-]+)[^\n]-\"([^\n\"]+)\"") do
    all[#all + 1] = { state = state, id = id, name = name }
  end
  return all
end
local function show()
  local all, on, panel = read(), {}, {}
  for i, vpn in ipairs(all) do
    local up = vpn.state == "Connected"
    if up then on[#on + 1] = vpn.name end
    panel[#panel + 1] = { type = "switch", text = vpn.name, detail = vpn.state:match("ing$") and vpn.state .. "…" or nil, value = up and 1 or 0, action = "send.vpn" .. i }
    dbar.on("vpn" .. i, function()
      dbar.run("/usr/sbin/scutil --nc " .. (up and "stop " or "start ") .. quoted(vpn.id) .. " 2>&1")
      for _, wait in ipairs { 0.5, 2, 5 } do dbar.after(wait, show) end
    end)
  end
  if #all == 0 then panel[1] = { type = "note", text = "macOS knows no VPN yet. Add one in its app or in System Settings." } end
  if #on == 0 and dbar.settings.hide then dbar.show { panel = panel } else
    dbar.show { icon = #on > 0 and "lock.shield.fill" or "shield.slash", text = #on > 0 and table.concat(on, ", ") or "", panel = panel }
  end
end
dbar.every(15, show)
