-- Two pictures for each mood, one after the other.
local moods = {
  cat    = { { "(=-ω-=) z", "(=-ω-=) zZ" }, { "(=^･ω･^=)", "(=･ω･=)" }, { "(=^･o･^=)ﾉ", "ヽ(=^･o･^=)" }, { "(=°Д°=)", "(=>Д<=)" } },
  dog    = { { "U-ω-U z", "U-ω-U zZ" }, { "U･ω･U", "U^ω^U" }, { "U･o･Uﾉ", "ヽU･o･U" }, { "U°Д°U", "U>Д<U" } },
  rabbit = { { "(-x-) z", "(-x-) zZ" }, { "(･x･)", "(^x^)" }, { "(･x･)ﾉ", "ヽ(･x･)" }, { "(°x°)", "(>x<)" } },
}
local words = { "Sleeping", "Looking around", "Running", "Out of breath" }
local turn = 0
kalon.on("system", function(now)
  local mood = now.processor < 0.08 and 1 or now.processor < 0.35 and 2 or now.processor < 0.75 and 3 or 4
  turn = 1 - turn
  kalon.show { text = (moods[kalon.settings.animal] or moods.cat)[mood][turn + 1], panel = {
    { type = "text", text = words[mood], detail = string.format("%.0f%% busy", now.processor * 100) } } }
end)
