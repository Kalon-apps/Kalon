-- Rates from Coinbase's public list. It is sent only the name of the currency.
local function short(x)
  if x >= 10000 then return string.format("%.0f", x) elseif x >= 100 then return string.format("%.1f", x) elseif x >= 1 then return string.format("%.2f", x) end
  return string.format("%.4g", x)
end
local first = kalon.load()                                      -- the first rate of the day, to compare with

local retry
local function show()
  local today, panel, text, got = os.date("%Y-%m-%d"), {}, nil, {}
  if first.day ~= today then first = { day = today, rates = {} } end
  for _, pair in ipairs(kalon.settings.pairs or {}) do
    local from, to = pair:upper():match("^%s*(%w+)%s*/%s*(%w+)%s*$")
    if not from then panel[#panel + 1] = { type = "note", text = "“" .. pair .. "” should look like USD/EUR." } else
      if got[from] == nil then
        local body = kalon.http("https://api.coinbase.com/v2/exchange-rates?currency=" .. kalon.escape(from))
        local ok, t = pcall(kalon.json.decode, body or ""); got[from] = ok and t.data and t.data.rates or false
      end
      local rate = got[from] and tonumber(got[from][to])
      if rate then
        first.rates[pair] = first.rates[pair] or rate
        local change = (rate / first.rates[pair] - 1) * 100
        panel[#panel + 1] = { type = "text", text = from .. " in " .. to, detail = short(rate) .. (math.abs(change) >= 0.01 and string.format("  %+.2f%%", change) or "") }
        text = text or from .. " " .. short(rate)
      else panel[#panel + 1] = { type = "text", text = from .. " in " .. to, detail = got[from] and "unknown" or "offline" } end
    end
  end
  kalon.save(first)
  local asked, answered = false, false
  for _, rates in pairs(got) do asked, answered = true, answered or rates ~= false end
  if asked and not answered then                               -- offline: ask again soon
    retry = retry or kalon.after(60, function() retry = nil; show() end)
  end
  panel[#panel + 1] = { type = "note", text = "Change since this morning." .. (asked and not answered and "" or os.date(" Read at %H:%M.")) }
  kalon.show { icon = "dollarsign.arrow.circlepath", text = text or "", panel = panel }
end
kalon.every((kalon.settings.minutes or 30) * 60, show)
