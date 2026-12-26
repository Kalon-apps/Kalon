local city, place = kalon.settings.city or ""
local icons = { [0] = "sun.max.fill", [1] = "sun.max.fill", [2] = "cloud.sun.fill", [3] = "cloud.fill", [45] = "cloud.fog.fill", [48] = "cloud.fog.fill",
  [71] = "cloud.snow.fill", [73] = "cloud.snow.fill", [75] = "cloud.snow.fill", [95] = "cloud.bolt.rain.fill", [96] = "cloud.bolt.rain.fill", [99] = "cloud.bolt.rain.fill" }
local function icon(code) return icons[code] or "cloud.rain.fill" end

-- Offline, for example before the Wi-Fi is there: ask again soon, not only after the whole interval.
local shown, retry, update
local function offline()
  if not shown then kalon.show { icon = "cloud.slash.fill", text = "Offline" } end
  retry = retry or kalon.after(60, function() retry = nil; update() end)
end

function update()
  if city == "" then
    kalon.show { icon = "cloud.sun.fill", text = "Set a city", panel = { { type = "text", text = "Choose your city in Settings" }, { type = "button", text = "Open settings", action = "settings.widget.weather" } } }
    return
  end
  if not place then
    local found = kalon.json.read(kalon.http("https://geocoding-api.open-meteo.com/v1/search?count=1&name=" .. kalon.escape(city)))
    place = found and (found.results or {})[1]
    if not found then offline(); return end
    if not place then kalon.show { icon = "cloud.slash.fill", text = "No such city" }; return end
  end
  local w = kalon.json.read(kalon.http(string.format("https://api.open-meteo.com/v1/forecast?latitude=%.2f&longitude=%.2f&current=temperature_2m,weather_code&daily=weather_code,temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=5&temperature_unit=%s",
    place.latitude, place.longitude, kalon.settings.units)))
  if not w or not w.current then offline(); return end         -- the last weather stays
  local panel = { { type = "text", text = place.name, detail = string.format("%.0f°", w.current.temperature_2m) } }
  for i, day in ipairs(w.daily.time) do
    local y, m, d = day:match("(%d+)-(%d+)-(%d+)")
    panel[#panel + 1] = { type = "text", icon = icon(w.daily.weather_code[i]), text = i == 1 and "Today" or os.date("%A", os.time { year = y, month = m, day = d, hour = 12 }),
      detail = string.format("%.0f°  %.0f°", w.daily.temperature_2m_min[i], w.daily.temperature_2m_max[i]) }
  end
  kalon.show { icon = icon(w.current.weather_code), text = string.format("%.0f°", w.current.temperature_2m), panel = panel }
  shown = true
end
kalon.every((kalon.settings.minutes or 30) * 60, update)
