-- macOS brings the test itself. It takes about 15 seconds, and this waits for it.
local icon = "gauge.with.dots.needle.67percent"
local last, finished = kalon.load(), -10

local function speed(bits)
  local mega = (bits or 0) / 1e6
  return string.format(mega < 100 and "%.1f Mbps" or "%.0f Mbps", mega)
end
local function show(trouble)
  local panel = {}
  if last.down then
    panel = {
      { type = "text", icon = "arrow.down", text = "Download", detail = speed(last.down) },
      { type = "text", icon = "arrow.up", text = "Upload", detail = speed(last.up) },
      { type = "text", icon = "timer", text = "Delay", detail = string.format("%.0f ms", last.delay or 0) },
      { type = "note", text = "Measured " .. os.date("%d %b, %H:%M", last.at) },
    }
  end
  if trouble then panel[#panel + 1] = { type = "note", text = trouble } end
  panel[#panel + 1] = { type = "button", text = last.down and "Test again" or "Test now", action = "send.test" }
  panel[#panel + 1] = { type = "note", text = "One test uses about 200 MB or more, the faster the line the more." }
  kalon.show { icon = icon, text = last.down and kalon.settings.result and speed(last.down) or "", panel = panel }
end

kalon.on("test", function()
  if kalon.now() - finished < 1 then return end                 -- pressed twice while it was measuring
  kalon.show { icon = icon, text = "…", panel = { { type = "note", text = "Measuring, about 15 seconds…" } } }
  local now = kalon.json.read(kalon.run("/usr/bin/networkQuality -c -M 25 2>/dev/null"))
  finished = kalon.now()
  if now and (now.dl_throughput or 0) > 0 then
    last = { down = now.dl_throughput, up = now.ul_throughput, delay = now.base_rtt, at = os.time() }
    kalon.save(last)
    show()
  else
    show("It could not be measured. Is this Mac online?")
  end
end)
show()
