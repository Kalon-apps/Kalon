-- Lyrics come from lrclib.net, a free collection that needs no account. It is sent the title, the artist and the length of the song.
local song, lines, began, timer, known, failed = nil, nil, 0, nil, {}, false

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
  if known[key] then return known[key], true end
  local url = string.format("https://lrclib.net/api/get?artist_name=%s&track_name=%s&album_name=%s&duration=%.0f",
    kalon.escape(s.artist), kalon.escape(s.title), kalon.escape(s.album or ""), s.length or 0)
  local body, others = kalon.http(url), nil
  if not body then                                             -- another edition of the song will do
    body = kalon.http(string.format("https://lrclib.net/api/search?artist_name=%s&track_name=%s", kalon.escape(s.artist), kalon.escape((s.title:gsub("%s*[%(%-%[].*$", "")))))
    others = kalon.json.read(body)
    for _, one in ipairs(others or {}) do
      if one.syncedLyrics and math.abs((one.duration or 0) - s.length) < 4 then body = kalon.json.encode(one); break end
    end
  end
  local found = kalon.json.read(body)
  local list = parse(found and found.syncedLyrics)
  local answered = (found or others) ~= nil
  if answered then known[key] = list end                        -- offline is not "no lyrics": ask again next time
  return list, answered
end

local pictures = { wave = "wave", cover = "cover", note = "music.note", bubble = "quote.bubble" }

local function step()
  if timer then kalon.cancel(timer); timer = nil end
  if not song or not song.title then kalon.show {}; return end
  if #lines == 0 then
    kalon.show { panel = { { type = "note", align = "center", text = "No lyrics for this song." } }, wave = song.playing }; return
  end
  local now = song.position + (song.playing and kalon.now() - began or 0) + (kalon.settings.early or 0)
  local at = 0
  for i, line in ipairs(lines) do if line.at <= now then at = i else break end end
  local around = math.floor(kalon.settings.around or 10)
  local first = math.max(1, math.min(at - around // 3, #lines - around + 1))
  local panel = { { type = "note", align = "center", text = song.title .. " · " .. song.artist } }
  for i = first, math.min(#lines, first + around - 1) do
    panel[#panel + 1] = { type = i == at and "text" or "note", strong = i == at, align = "center", text = lines[i].text ~= "" and lines[i].text or "♪" }
  end
  local text = at > 0 and lines[at].text or ""                  -- between two lines only the picture is there
  -- How long the line is sung, so a long one can glide to its end in that time.
  local left = song.playing and kalon.settings.glide and (lines[at + 1] and lines[at + 1].at - now or 6) or nil
  kalon.show { icon = pictures[kalon.settings.picture], text = text, panel = panel, wave = song.playing, seconds = left }
  if song.playing and lines[at + 1] then timer = kalon.after(math.max(0.05, lines[at + 1].at - now), step) end
end

kalon.on("music", function(s)
  local new = not song or song.title ~= s.title or song.artist ~= s.artist
  song, began = s, kalon.now()
  if s.title and (new or not lines or failed) then
    lines = {}; kalon.show { wave = s.playing }
    local answered
    lines, answered = find(s)
    failed = not answered
  end
  step()
end)
