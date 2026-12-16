-- Player settings, kept in settings.lua in the user's preferences folder
-- (SDL's pref path for Raptua).
-- Volumes 0..127 (the original's slider scale), `detail` (true = HIGH
-- DETAIL: smoke trails and sparks drawn), and `cadence`: vertical retraces
-- (70 Hz) per game frame.
-- The original waits for at least 3 (23.3 fps, its ceiling on a fast PC);
-- on slower PCs a frame took 4 or 5 (17.5 / 14 fps) and the whole game ran
-- slower, as nothing scales movement by frame time.
local M = { music = 90, sound = 100, detail = true, cadence = 4, smooth = false, tempo = 100, coop = false, coop_max = 2,
            keys = {}, pad = {} }   -- bindings: game/controls.lua
M.CADENCES = { 3, 4, 5 }
-- Music tempo, percent of the original's (Options > ADVANCED > MUSIC TEMPO).
M.TEMPOS = { 100, 103, 106, 110, 115 }
M.TEMPOS_SET = {}
for _, t in ipairs(M.TEMPOS) do M.TEMPOS_SET[t] = true end

-- Step the music tempo through TEMPOS, apply and save.
function M.cycle_tempo(d)
  local i = 1
  for k, v in ipairs(M.TEMPOS) do if v == M.tempo then i = k end end
  M.tempo = M.TEMPOS[(i - 1 + d) % #M.TEMPOS + 1]
  M.apply()
  M.save()
end

local FILE = "settings.lua"

function M.apply()
  rap.music_volume(M.music / 127)
  rap.volume(M.sound / 127)
  rap.smooth(M.smooth)
  rap.music_tempo(M.tempo / 100)
end

function M.load()
  local src = rap.load_file(FILE)
  if src then
    local chunk = load(src, FILE, "t", {})
    local ok, t = pcall(chunk or function() end)
    if ok and type(t) == "table" then
      for k, v in pairs(t) do if type(v) == type(M[k]) then M[k] = v end end
      if M.cadence ~= 3 and M.cadence ~= 4 and M.cadence ~= 5 then M.cadence = 4 end
      -- Older saves kept volumes 0..10.
      if (t.version or 1) < 2 then
        M.music = math.floor((tonumber(t.music) or 7) * 127 / 10)
        M.sound = math.floor((tonumber(t.sound) or 8) * 127 / 10)
      end
      if not M.TEMPOS_SET[M.tempo] then M.tempo = 100 end
      M.coop_max = math.max(2, math.min(4, math.floor(M.coop_max)))
      M.music = math.max(0, math.min(127, M.music))
      M.sound = math.max(0, math.min(127, M.sound))
    end
  end
  M.apply()
end

-- A table of string bindings as Lua source.
local function binds(t)
  local names = {}
  for k in pairs(t) do names[#names + 1] = k end
  table.sort(names)
  local out = {}
  for _, k in ipairs(names) do
    if type(t[k]) == "string" then out[#out + 1] = ("%s = %q"):format(k, t[k]) end
  end
  return "{ " .. table.concat(out, ", ") .. " }"
end

function M.save()
  rap.save_file(FILE, ("return { version = 2, music = %d, sound = %d, detail = %s, cadence = %d, smooth = %s, tempo = %d, coop = %s, coop_max = %d,\n  keys = %s,\n  pad = %s }\n")
    :format(M.music, M.sound, tostring(M.detail), M.cadence, tostring(M.smooth), M.tempo, tostring(M.coop), M.coop_max, binds(M.keys), binds(M.pad)))
end

-- Co-op (Options > ADVANCED > CO-OP PLAYERS): OFF, then up to 2, 3 or 4
-- players; d steps through them, and saves.
function M.cycle_coop(d)
  local i = M.coop and M.coop_max - 1 or 0          -- 0 off, 1..3 = up to 2..4
  i = (i + d) % 4
  M.coop = i > 0
  if M.coop then M.coop_max = i + 1 end
  M.save()
end

-- How many ships a campaign started for `players` flies now (co-op off: one).
function M.ships_for(players)
  if not M.coop then return 1 end
  return math.max(1, math.min(players or 1, M.coop_max))
end

-- Cycle the game speed through 3/4/5 retraces per frame and save.
function M.cycle_cadence(d)
  local i = 1
  for k, v in ipairs(M.CADENCES) do if v == M.cadence then i = k end end
  M.cadence = M.CADENCES[(i - 1 + d) % #M.CADENCES + 1]
  M.save()
end

function M.cadence_label()
  local fps = 70 / M.cadence
  local tag = ({ [3] = "FAST PC", [4] = "486", [5] = "386" })[M.cadence] or ""
  return ("GAME SPEED  %.1f FPS %s"):format(fps, tag)
end

-- Step a volume by `d` (clamped 0..10), apply and save.
function M.step(key, d)
  M[key] = math.max(0, math.min(127, M[key] + d))
  M.apply()
  M.save()
end

return M
