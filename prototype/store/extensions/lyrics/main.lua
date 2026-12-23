-- Lyrics come from lrclib.net, a free collection that needs no account. It is sent the title, the artist and the length of the song.
local song, lines, began, timer, known = nil, nil, 0, nil, {}

local function parse(text)
  local out = {}
  for line in (text or ""):gmatch("[^\n\r]+") do                -- a chorus has all its times in front of one line
    local words = line:gsub("%[[^%]]*%]", ""):match("^%s*(.-)%s*$")
    for minute, second in line:gmatch("%[(%d+):([%d%.]+)%]") do out[#out + 1] = { at = minute * 60 + second, text = words } end
  end
  table.sort(out, function(a, b) return a.at < b.at end)
  return out
end

local function find(s)
  local key = s.artist .. "\n" .. s.title
  if known[key] then return known[key] end
  local url = string.format("https://lrclib.net/api/get?artist_name=%s&track_name=%s&album_name=%s&duration=%.0f",
    dbar.escape(s.artist), dbar.escape(s.title), dbar.escape(s.album or ""), s.length or 0)
  local body = dbar.http(url)
  if not body then                                             -- another edition of the song will do
    body = dbar.http(string.format("https://lrclib.net/api/search?artist_name=%s&track_name=%s", dbar.escape(s.artist), dbar.escape((s.title:gsub("%s*[%(%-%[].*$", "")))))
    for _, one in ipairs(dbar.json.read(body) or {}) do
      if one.syncedLyrics and math.abs((one.duration or 0) - s.length) < 4 then body = dbar.json.encode(one); break end
    end
  end
  local found = dbar.json.read(body)
  local list = parse(found and found.syncedLyrics)
  if found then known[key] = list end                           -- offline is not "no lyrics": ask again next time
  return list
end

local pictures = { wave = "wave", cover = "cover", note = "music.note", bubble = "quote.bubble" }

local function step()
  if timer then dbar.cancel(timer); timer = nil end
  if not song or not song.title then dbar.show {}; return end
  if #lines == 0 then
    dbar.show { panel = { { type = "note", align = "center", text = "No lyrics for this song." } }, wave = song.playing }; return
  end
  local now = song.position + (song.playing and dbar.now() - began or 0) + (dbar.settings.early or 0)
  local at = 0
  for i, line in ipairs(lines) do if line.at <= now then at = i else break end end
  local around = math.floor(dbar.settings.around or 10)
  local first = math.max(1, math.min(at - around // 3, #lines - around + 1))
  local panel = { { type = "note", align = "center", text = song.title .. " · " .. song.artist } }
  for i = first, math.min(#lines, first + around - 1) do
    panel[#panel + 1] = { type = i == at and "text" or "note", strong = i == at, align = "center", text = lines[i].text ~= "" and lines[i].text or "♪" }
  end
  local text = at > 0 and lines[at].text or ""                  -- between two lines only the picture is there
  -- How long the line is sung, so a long one can glide to its end in that time.
  local left = song.playing and dbar.settings.glide and (lines[at + 1] and lines[at + 1].at - now or 6) or nil
  dbar.show { icon = pictures[dbar.settings.picture], text = text, panel = panel, wave = song.playing, seconds = left }
  if song.playing and lines[at + 1] then timer = dbar.after(math.max(0.05, lines[at + 1].at - now), step) end
end

dbar.on("music", function(s)
  local new = not song or song.title ~= s.title or song.artist ~= s.artist
  song, began = s, dbar.now()
  if s.title and (new or not lines) then
    lines = {}; dbar.show { wave = s.playing }
    lines = find(s)
  end
  step()
end)
