local city = kalon.settings.city or ""
local european = kalon.settings.scale == "European"
local index = european and "european_aqi" or "us_aqi"
-- Each level: its highest number, name and colour.
local levels = european
  and { { 20, "Good", "teal" }, { 40, "Fair", "green" }, { 60, "Moderate", "yellow" }, { 80, "Poor", "orange" }, { 100, "Very poor", "red" }, { math.huge, "Extremely poor", "purple" } }
  or { { 50, "Good", "green" }, { 100, "Moderate", "yellow" }, { 150, "Unhealthy for Sensitive Groups", "orange" }, { 200, "Unhealthy", "red" }, { 300, "Very Unhealthy", "purple" }, { math.huge, "Hazardous", "pink" } }
local advice = { "A good day to be outside.", "Fine, unless dirty air easily bothers you.", "Sensitive people: take it easier outside.",
  "Cut down on hard exercise outside.", "Stay indoors if you can.", "Stay indoors with the windows closed." }
local pollutants = { { "pm2_5", "PM2.5" }, { "pm10", "PM10" }, { "ozone", "Ozone" }, { "nitrogen_dioxide", "Nitrogen dioxide" },
  { "sulphur_dioxide", "Sulfur dioxide" }, { "carbon_monoxide", "Carbon monoxide" } }
local fields = index
for _, p in ipairs(pollutants) do fields = fields .. "," .. p[1] end

local saved = kalon.load()
local place = saved.city == city and saved or nil             -- looked up once, then kept
local shown, retry, update

local function say(text, words, settings)
  local panel = { { type = "text", text = words } }
  if settings then panel[2] = { type = "button", text = "Open settings", action = "settings.widget.air-quality" } end
  kalon.show { icon = "aqi.medium", text = text, panel = panel }
end

-- Offline, for example before the Wi-Fi is there: ask again soon. What was shown stays.
local function offline()
  if not shown then say("Offline", "Cannot reach open-meteo.com. Trying again soon.") end
  retry = retry or kalon.after(60, function() retry = nil; update() end)
end

local function show(now)
  local number = now[index] and math.floor(now[index] + 0.5)
  local panel = { { type = "note", text = place.name } }
  local color
  if number then
    local i = 1
    while number > levels[i][1] do i = i + 1 end
    color = kalon.settings.color and levels[i][3] or nil
    panel[2] = { type = "text", text = tostring(number), size = "big", strong = true }
    panel[3] = { type = "text", text = levels[i][2], size = "big", strong = true }
    panel[4] = { type = "note", text = advice[i] }
  else
    panel[2] = { type = "note", text = "No air quality data for this place right now." }
  end
  for _, p in ipairs(pollutants) do
    local value = now[p[1]]
    panel[#panel + 1] = { type = "text", text = p[2], detail = value and string.format("%.0f µg/m³", value) or "–", size = "small" }
  end
  kalon.show { icon = "aqi.medium", text = number and tostring(number) or "No data", color = color, panel = panel }
  shown = true
end

function update()
  if city == "" then say("Set a city", "Choose your city in Settings", true); return end
  if not place then
    local found = kalon.json.read(kalon.http("https://geocoding-api.open-meteo.com/v1/search?count=1&name=" .. kalon.escape(city)))
    if not found then offline(); return end
    local first = (found.results or {})[1]
    if not first then say("No such city", "Check the spelling of the city.", true); return end
    place = { city = city, name = first.name, latitude = first.latitude, longitude = first.longitude }
    kalon.save(place)
  end
  local air = kalon.json.read(kalon.http(string.format("https://air-quality-api.open-meteo.com/v1/air-quality?latitude=%.2f&longitude=%.2f&current=%s",
    place.latitude, place.longitude, fields)))
  if not air or not air.current then offline(); return end
  if retry then kalon.cancel(retry); retry = nil end
  show(air.current)
end
kalon.every((kalon.settings.minutes or 30) * 60, update)
