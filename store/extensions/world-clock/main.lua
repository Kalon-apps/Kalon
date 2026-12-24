local clock = kalon.settings.format == "12" and "%I:%M %p" or "%H:%M"
local function name(zone) return (zone:match("[^/]+$"):gsub("_", " ")) end

local function show()
  local panel, short = {}, {}
  local sign, hours, minutes = os.date("%z"):match("([+-])(%d%d)(%d%d)")
  local here = (hours * 60 + minutes) * (sign == "-" and -60 or 60)     -- seconds between here and Greenwich, summer time included
  for i, zone in ipairs(kalon.settings.places or {}) do
    local time, offset = kalon.time(zone, clock)
    if not time then panel[#panel + 1] = { type = "note", text = "“" .. zone .. "” is not a time zone." } else
      local apart, day = (offset - here) / 3600, kalon.time(zone, "%A")
      panel[#panel + 1] = { type = "text", text = name(zone), detail = time, strong = i == 1 }
      panel[#panel + 1] = { type = "note", text = string.format("%s, %s", day, apart == 0 and "same as here" or string.format("%+g hours", apart)) }
      if #short < (kalon.settings.bar or 1) then short[#short + 1] = name(zone):sub(1, 3):upper() .. " " .. time end
    end
  end
  kalon.show { icon = "globe", text = table.concat(short, "  "), panel = panel }
  kalon.after(60 - os.date("*t").sec + 0.05, show)
end
show()
