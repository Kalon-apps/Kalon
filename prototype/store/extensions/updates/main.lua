local brew
for _, path in ipairs { "/opt/homebrew/bin/brew", "/usr/local/bin/brew" } do
  local file = io.open(path); if file then file:close(); brew = path; break end
end
local function show()
  if not brew then kalon.show { icon = "shippingbox", panel = { { type = "note", text = "Homebrew is not installed." } } }; return end
  -- It only compares with the list Homebrew already has. Homebrew refreshes that itself when you use it.
  local ok, found = pcall(kalon.json.decode, kalon.run("HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1 " .. brew .. " outdated --json=v2 2>/dev/null"))
  local panel, count = {}, 0
  for _, kind in ipairs { "formulae", "casks" } do
    for _, one in ipairs(ok and found[kind] or {}) do
      count = count + 1
      if count <= 20 then
        local old = one.installed_versions; if type(old) == "table" then old = old[#old] end
        panel[#panel + 1] = { type = "text", text = one.name, detail = (old or "?") .. " → " .. (one.current_version or "?") }
      end
    end
  end
  if count > 20 then panel[#panel + 1] = { type = "note", text = "and " .. count - 20 .. " more" } end
  panel[#panel + 1] = { type = "note", text = not ok and "Homebrew did not answer." or count == 0 and "Everything is up to date." or "To update: brew upgrade" }
  panel[#panel + 1] = { type = "button", text = "Look again", action = "send.look" }
  if count == 0 and ok and kalon.settings.hide then kalon.show { panel = panel } else kalon.show { icon = "shippingbox", text = count > 0 and tostring(count) or "", panel = panel } end
end
kalon.on("look", show)
kalon.every((kalon.settings.hours or 6) * 3600, show)
