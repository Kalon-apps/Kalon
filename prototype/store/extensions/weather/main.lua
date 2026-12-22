local city, place = dbar.settings.city or ""
local icons = { [0] = "sun.max.fill", [1] = "sun.max.fill", [2] = "cloud.sun.fill", [3] = "cloud.fill", [45] = "cloud.fog.fill", [48] = "cloud.fog.fill",
  [71] = "cloud.snow.fill", [73] = "cloud.snow.fill", [75] = "cloud.snow.fill", [95] = "cloud.bolt.rain.fill", [96] = "cloud.bolt.rain.fill", [99] = "cloud.bolt.rain.fill" }
local function icon(code) return icons[code] or "cloud.rain.fill" end

local function update()
  if city == "" then
    dbar.show { icon = "cloud.sun.fill", text = "Set a city", panel = { { type = "text", text = "Choose your city in Settings" }, { type = "button", text = "Open settings", action = "settings.widget.weather" } } }
    return
  end
  if not place then
    local found = dbar.http("https://geocoding-api.open-meteo.com/v1/search?count=1&name=" .. dbar.escape(city))
    place = found and (dbar.json.decode(found).results or {})[1]
    if not place then dbar.show { icon = "cloud.slash.fill", text = found and "No such city" or "Offline" }; return end
  end
  local body = dbar.http(string.format("https://api.open-meteo.com/v1/forecast?latitude=%.2f&longitude=%.2f&current=temperature_2m,weather_code&daily=weather_code,temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=5&temperature_unit=%s",
    place.latitude, place.longitude, dbar.settings.units))
  if not body then return end                                  -- offline: keep the last weather
  local w = dbar.json.decode(body)
  local panel = { { type = "text", text = place.name, detail = string.format("%.0f°", w.current.temperature_2m) } }
  for i, day in ipairs(w.daily.time) do
    local y, m, d = day:match("(%d+)-(%d+)-(%d+)")
    panel[#panel + 1] = { type = "text", icon = icon(w.daily.weather_code[i]), text = i == 1 and "Today" or os.date("%A", os.time { year = y, month = m, day = d, hour = 12 }),
      detail = string.format("%.0f°  %.0f°", w.daily.temperature_2m_min[i], w.daily.temperature_2m_max[i]) }
  end
  dbar.show { icon = icon(w.current.weather_code), text = string.format("%.0f°", w.current.temperature_2m), panel = panel }
end
dbar.every((dbar.settings.minutes or 30) * 60, update)
