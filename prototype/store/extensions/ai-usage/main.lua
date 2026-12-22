-- Counts from the logs these programs keep on your Mac. Nothing leaves it: this extension may not use the internet.
local home, read, seen, day = os.getenv("HOME"), {}, {}, nil
local function quoted(s) return "'" .. s:gsub("'", "'\\''") .. "'" end
local function amount(n) return n >= 1e6 and string.format("%.1fM", n / 1e6) or n >= 1e3 and string.format("%.0fK", n / 1e3) or tostring(n) end

-- The logs are large, so Perl picks out the few numbers. It gets files with the place to start from, and says where it stopped.
local reader = [[
  while (my ($path, $from) = splice @ARGV, 0, 2) {
    open my $file, "<", $path or next; seek $file, $from, 0;
    while (my $line = <$file>) {
      last unless $line =~ /\n\z/; $from += length $line;
      my ($at) = $line =~ /"timestamp":"([^"]+)"/;
      if (index($line, "\"output_tokens\"") >= 0 && $line =~ /"id":"(msg_\w+)"/) {
        my $id = $1; my ($model) = $line =~ /"model":"([^"]+)"/;
        my @n = map { $line =~ /"$_":(\d+)/ ? $1 : 0 } qw(input_tokens cache_creation_input_tokens cache_read_input_tokens output_tokens);
        print join("\t", $id, $at // "", $model // "Claude", $n[0] + $n[1], $n[2], $n[3]), "\n";
      } elsif ($line =~ /"last_token_usage":(\{[^}]*\})/) {
        my $last = $1; my @n = map { $last =~ /"$_":(\d+)/ ? $1 : 0 } qw(input_tokens cached_input_tokens output_tokens);
        print join("\t", "$at @n", $at // "", "Codex", $n[0] > $n[1] ? $n[0] - $n[1] : 0, $n[1], $n[2]), "\n";
      }
    }
    print join("\t", "read", $from, $path), "\n";
  }
]]

local function count()
  local today = os.date("%Y-%m-%d")
  if day ~= today then day, read, seen = today, {}, {} end
  local t = os.date("*t"); local start = os.date("!%Y-%m-%dT%H:%M:%S", os.time { year = t.year, month = t.month, day = t.day, hour = 0 })
  local files = {}
  for size, path in dbar.run("/usr/bin/find " .. quoted(home .. "/.claude/projects") .. " " .. quoted(home .. "/.codex/sessions") .. " -name '*.jsonl' -mtime -1 -exec /usr/bin/stat -f '%z %N' {} + 2>/dev/null"):gmatch("(%d+) ([^\n]+)") do
    if tonumber(size) > (read[path] or 0) then files[#files + 1] = quoted(path) .. " " .. (read[path] or 0) end
  end
  if #files == 0 then return end
  for line in dbar.run("/usr/bin/perl -e " .. quoted(reader) .. " " .. table.concat(files, " ") .. " 2>/dev/null"):gmatch("[^\n]+") do
    local id, at, model, new, again, out = line:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t?(%d*)\t?(%d*)\t?(%d*)$")
    if id == "read" then read[model] = tonumber(at)
    elseif id and at >= start then                             -- one answer is written several times; the last one counts
      seen[id] = { model = model, new = tonumber(new), again = tonumber(again), out = tonumber(out) }
    end
  end
end

local function show()
  count()
  local models, order, all = {}, {}, { new = 0, out = 0, again = 0 }
  for _, one in pairs(seen) do
    if not models[one.model] then models[one.model] = { new = 0, out = 0, again = 0 }; order[#order + 1] = one.model end
    for key in pairs(all) do models[one.model][key] = models[one.model][key] + one[key]; all[key] = all[key] + one[key] end
  end
  table.sort(order, function(a, b) return models[a].out > models[b].out end)
  local panel = { { type = "text", text = "Written today", detail = amount(all.out), strong = true } }
  for i, name in ipairs(order) do if i <= 8 then panel[#panel + 1] = { type = "text", text = (name:gsub("^claude%-", ""):gsub("%-(%d+)%-(%d%d?)%f[%D].*$", " %1.%2"):gsub("^%l", string.upper)), detail = amount(models[name].out) } end end
  panel[#panel + 1] = { type = "text", text = "Read", detail = amount(all.new) }
  panel[#panel + 1] = { type = "text", text = "Read again from memory", detail = amount(all.again) }
  panel[#panel + 1] = { type = "note", text = "In tokens, which are pieces of words." }
  dbar.show { icon = "sparkles", text = all.out > 0 and amount(all.out) or "", panel = panel }
end
dbar.every((dbar.settings.minutes or 5) * 60, show)
