-- One mission: scrolling map, player, enemies, HUD.
local scenes = require("core.scenes")
local util = require("core.util")
local smooth = require("game.smooth")
local Level = require("game.level")
local Player = require("game.player")
local Shots = require("game.shots")
local Enemies = require("game.enemies")
local Bonus = require("game.bonus")
local Weapons = require("game.weapons")

local settings = require("core.settings")
local music = require("game.music")
local dialogs = require("ui.dialogs")
local pilot = require("game.pilot")

-- The world, enemies, shots and scrolling run on game frames: one every
-- `settings.cadence` vertical blanks (3 = the original's ceiling of
-- 23.3 fps, 4 = 17.5, 5 = 14; see core/settings.lua). Input and drawing
-- run every 70 Hz tick.

local M = {}

function M.enter(arg)
  util.take_pad(true)   -- the 360's bound buttons are the controls only (game/controls.lua)
  arg = arg or {}
  M.sector = arg.sector or 1
  M.map = arg.map or 1
  M.difficulty = arg.difficulty or 1   -- 0 training, 1 rookie, 2 veteran, 3 elite
  M.pilot = arg.pilot
  M.demo = arg.demo          -- a game/demo.lua recording to replay
  M.demo_i = 0
  M.secret = arg.secret or {}
  M.player = arg.player or Player.new()
  if M.pilot then pilot.equip(M.pilot, M.player) end
  M.player.shield, M.player.dead = math.max(M.player.shield, 100), false
  -- A ship carried on from the last wave (no pilot: --autoplay) starts over
  -- at the bottom, not still flying off the top.
  M.player.flyoff, M.player.boomed = nil, nil
  M.player.x, M.player.y = rap.W / 2 - M.player.w / 2, rap.H - M.player.h - 16
  local lv, err = Level.new(("MAP%dG%d_MAP"):format(M.map, M.sector), M.secret)
  if not lv then io.stderr:write(err, "\n"); scenes.switch(require("scenes.mainmenu")); return end
  M.level = lv
  M.shots = Shots.new()
  M.enemies = Enemies.new("SPRITE1_ITM", M.difficulty)
  M.bonus = Bonus.new()
  M.weapons = Weapons.new()
  M.player.weapons = M.weapons
  M.ships = { M.player }
  util.pad_port = 0
  -- Co-op (Options > ADVANCED > CO-OP PLAYERS): up to four ships on the same
  -- pilot. They share the ship's stores (the same items table: weapons,
  -- specials and megabombs) and the pilot's money; each ship has its own
  -- shield and its own guns. Player shots only ever hit enemies, so the
  -- ships can't hurt each other, and they are kept from overlapping.
  -- A pilot flies as many ships as its campaign was started for
  -- (scenes/register.lua; no more than the setting allows now), each in the
  -- colour picked then.
  local shipcolors = require("game.shipcolors")
  shipcolors.reset()
  M.player.color, M.player.tag = nil, nil
  local n = 1
  if not M.demo then
    if M.pilot then n = settings.ships_for(M.pilot.players)
    elseif settings.coop then n = settings.coop_max end   -- --autoplay
  end
  if n > 1 then
    local colors = (M.pilot and M.pilot.colors) or shipcolors.DEFAULT
    local pl = M.player
    for i = 2, n do
      local s = Player.new()
      s.input = util.players[i]
      s.items, s.special, s.money = pl.items, pl.special, 0
      s.autofire = arg.autofire   -- --autoplay: every ship fires and can't die
      s.weapons = Weapons.new()
      M.ships[i] = s
    end
    -- Side by side across the bottom, 40 pixels apart, player one leftmost.
    local cx = pl.x
    for i, s in ipairs(M.ships) do
      local c = colors[i] or shipcolors.DEFAULT[i]
      s.color, s.tag, s.number = c, shipcolors.swatch(c), i
      s.x = cx + (i - (n + 1) / 2) * 40
    end
    -- The 360: players two to four's pads are only theirs. They make no
    -- keys, and player one's fire, special and megabomb read the first pad.
    rap.pad_keys_first_only(true)
    util.pad_port = 1
  end
  M.tick = 0
  M.font = rap.find("GAME_FNT")
  M.pause = nil
  M.autofire = arg.autofire
  if M.demo then M.player.autofire = true; M.player.demo = true end
  music.wave(M.sector, M.map)
  M.snd_warn = rap.sound("WARN_FX")
  M.snd_crash = rap.sound("CRASH_FX")
  M.snd_gun = rap.sound("GUN_FX")
  M.snd_gexplo = rap.sound("GEXPLO_FX")
  M.snd_airexplo = rap.sound("EXPLO_FX")
  M.mega_frames = util.frames("MEGABM_BLK")
  M.megas = {}        -- megabombs in flight
  M.flash_t = nil     -- game frames into a megabomb's flash and shake
  M.shake = 0
  rap.flash(0)
  M.snd_swep = rap.sound("SWEP_FX")
  M.snd_boss = rap.sound("BOSS_FX")
  M.snd_flyby = rap.sound("FLYBY_FX")
  M.warn_t = 0
  M.end_t = nil
  M.wave_over = nil   -- game frames left once the wave is won (the original's 60)
  M.fade = 0
  rap.grab_mouse(not rap.headless())
end

function M.leave() rap.grab_mouse(false); rap.fade(1); rap.flash(0); util.take_pad(false); rap.pad_keys_first_only(false); util.pad_port = 0 end

-- The ships in play (one, or up to four in co-op).
local function ships() return M.ships end

-- Every ship is down.
local function lost()
  for _, s in ipairs(M.ships) do if not s.dead then return false end end
  return true
end

-- The first ship still flying (player one's if it is), or nil.
local function first_alive()
  for _, s in ipairs(M.ships) do if not s.dead then return s end end
end

-- ---- megabomb -----------------------------------------------------------------
-- As the original's (S_MEGA_BOMB): the bomb (MEGABM_BLK, four frames) flies
-- from the ship to the middle of the screen's upper part (160, 75), two
-- pixels a game frame, and goes off there: every enemy shot is gone, every
-- enemy takes 50 damage (ground ones too), every map tile on screen that
-- can be hurt takes 20, the screen flashes white and fades back over 20 game
-- frames while the map shakes, with the ground and air explosion sounds.
local MEGA_TARGET_X, MEGA_TARGET_Y, MEGA_SPEED = 160, 75, 2
local MEGA_DMG, MEGA_TILE_DMG, FLASH_FRAMES = 50, 20, 20
local SHAKES = { -4, 4, -3, 3, -2, 2, -1, 1, -1, 1, -1, 1, -1, 1, -1, 1, -1, 1, 0, 0 }

local function launch_megabomb(pl)
  pl.items[Weapons.MEGABOMB] = pl:bombs() - 1
  M.megas[#M.megas + 1] = { x = pl.x + pl.w / 2, y = pl.y + pl.h / 2, owner = pl, t = 0 }
  rap.play(M.snd_gun, 1.0)
end

M.launch_megabomb = launch_megabomb   -- (for tests and tools)

local function megabomb_off(owner)
  for _, s in ipairs(M.shots.enemy) do s.dead = true end
  for _, t in ipairs(M.level:damage_all(MEGA_TILE_DMG)) do
    if t.destroyed then
      owner.money = owner.money + t.bounty
      M.shots:ground_explode(t.x, t.y)
    end
  end
  for _, e in ipairs(M.enemies.list) do
    if not e.dead then M.enemies:damage(e, MEGA_DMG, owner, M.shots, M.bonus) end
  end
  rap.play(M.snd_gexplo, 1.0)
  rap.play(M.snd_airexplo, 1.0)
  M.flash_t, M.shake = 0, SHAKES[1]
  rap.flash(1)
end

-- One game frame of the bombs in flight, and of the flash.
local function step_megabombs()
  -- The flash first, so a bomb going off this frame shows it at full white.
  if M.flash_t then
    M.flash_t = M.flash_t + 1
    if M.flash_t >= FLASH_FRAMES then
      M.flash_t, M.shake = nil, 0
      rap.flash(0)
    else
      rap.flash(1 - M.flash_t / FLASH_FRAMES)
      M.shake = SHAKES[M.flash_t + 1] or 0
    end
  end
  local j = 1
  for i = 1, #M.megas do
    local b = M.megas[i]
    b.t = b.t + 1
    local dx, dy = MEGA_TARGET_X - b.x, MEGA_TARGET_Y - b.y
    local d = math.sqrt(dx * dx + dy * dy)
    if d <= MEGA_SPEED then
      megabomb_off(b.owner)
    else
      b.x, b.y = b.x + dx / d * MEGA_SPEED, b.y + dy / d * MEGA_SPEED
      M.megas[j] = b; j = j + 1
    end
  end
  for i = j, #M.megas do M.megas[i] = nil end
end

local function draw_megabombs()
  local f = M.mega_frames
  if #f == 0 then return end
  for _, b in ipairs(M.megas) do
    local pic = f[b.t % #f + 1]
    local w, h = rap.pic_info(pic)
    rap.pic(pic, math.floor(b.x - w / 2), math.floor(b.y - h / 2))
  end
end

-- A ship's own controls, read every tick: special-weapon select and megabomb.
local function buttons(pl)
  if pl.dead then return end
  if pl.input.pressed("special") and pl:next_special(Weapons.FIRST_SPECIAL, Weapons.LAST_SPECIAL) then
    rap.play(M.snd_swep, 0.7)
    M.bonus.message, M.bonus.message_t = Weapons.LIB[pl.special].name, 50
  end
  if pl.input.pressed("bomb") and pl:bombs() > 0 then launch_megabomb(pl) end
end

-- Called by the main menu's RETURN: back to the wave where it was.
function M.resumed()
  rap.palette("PALETTE_DAT")
  require("game.shipcolors").reset()
  util.reset_colors()
  rap.grab_mouse(not rap.headless())
  music.wave(M.sector, M.map)
end

function M.update()
  if M.pause then
    if M.pause:update() then M.pause = nil; rap.grab_mouse(not rap.headless()) end
    return
  end
  if M.demo and (rap.pressed("Escape") or rap.pressed("Return") or rap.pressed("Space") or rap.pressed("mouse_left")
      or rap.pressed("pad_a") or rap.pressed("pad_start") or rap.pressed("Left Alt")) then
    scenes.switch(require("scenes.mainmenu"))
    return
  end
  -- Esc (START on a pad / the Xbox 360) opens the main menu over the game,
  -- with RETURN, as in the original.
  if rap.pressed("Escape") or rap.pressed("pad_start") then
    rap.flash(0)   -- a megabomb's flash doesn't whiten the menu (it picks up on return)
    scenes.push(require("scenes.mainmenu"), { resume = M })
    return
  end
  if rap.pressed("P") or rap.pressed("Pause") or rap.pressed("pad_back") then
    M.pause = dialogs.message("PAUSED - PRESS ANY KEY")
    return
  end
  if rap.pressed("F1") then
    rap.grab_mouse(false)
    M.pause = dialogs.help("GAMEHLP1_TXT")
    return
  end
  M.fade = math.min(1, M.fade + 1 / 35)
  local lv, pl = M.level, M.player
  pl.autofire = M.autofire or M.demo ~= nil
  if M.autofire and not M.demo and not pl.autopilot then
    pl.autopilot = function()
      local best, by
      for _, b in ipairs(M.bonus.list) do return b.x + b.w / 2 end   -- pickups first
      for _, e in ipairs(M.enemies.list) do
        if not e.dead and e.y > 0 and e.y < pl.y and (not by or e.y > by) then best, by = e.x + e.w / 2, e.y end
      end
      return best
    end
  end
  local many = #M.ships > 1
  for _, s in ipairs(ships()) do
    s._px, s._py = s.x, s.y     -- for smooth motion: the ships move every tick
    s:update()
  end
  -- Co-op: no two ships overlap.
  for i = 1, #M.ships - 1 do
    for j = i + 1, #M.ships do Player.separate(M.ships[i], M.ships[j]) end
  end
  -- Edge-triggered controls are read every tick so presses aren't lost.
  for _, s in ipairs(ships()) do buttons(s) end

  M.tick = M.tick + 1
  if M.tick % settings.cadence == 0 then
    -- ---- one game frame -------------------------------------------------
    if settings.smooth then smooth.mark(M.moving()); lv._pcam = lv.cam end
    local before = lv.cam
    lv:update()                                   -- 1 pixel per frame
    local scroll = before - lv.cam
    for _, a in ipairs(lv:take_spawns(M.difficulty)) do M.enemies:spawn(a, a.y * 32 - lv.cam) end
    if M.demo then
      -- Replay: the recorded ship position, bank and buttons for this frame.
      M.demo_i = M.demo_i + 1
      local r = M.demo.frames[M.demo_i]
      if not r then scenes.switch(require("scenes.mainmenu")); return end
      pl.x, pl.y = r.x, r.y
      pl.bank = r.bank - 3
      if r.special and not M.demo_special then pl:next_special(Weapons.FIRST_SPECIAL, Weapons.LAST_SPECIAL) end
      M.demo_special = r.special
      if r.bomb and not M.demo_bomb and pl:bombs() > 0 then launch_megabomb(pl) end
      M.demo_bomb = r.bomb
      if r.fire then M.weapons:fire_all(pl, M.enemies) end
    else
      for _, s in ipairs(M.ships) do
        if not s.dead and not s.flyoff and (s.input.held("fire") or s.autofire) then s.weapons:fire_all(s, M.enemies) end
      end
    end
    M.enemies:step(scroll, M.ships, M.shots)
    -- The wave is won, as in the original, once the map's last enemy has
    -- appeared and every enemy is gone (the boss included): reaching the top
    -- of the map isn't enough. Then 60 game frames: for the last 40 the
    -- controls are taken away and the ship lines up with the middle and
    -- flies off the top of the screen.
    -- In co-op the wave goes on while either ship flies.
    if not M.wave_over and not lost() and lv:all_spawned() and #M.enemies.list == 0 then M.wave_over = 60 end
    if M.wave_over and not lost() then
      M.wave_over = M.wave_over - 1
      if M.wave_over < 40 then
        for i, s in ipairs(ships()) do
          if not s.dead then
            if not s.flyoff then s.flyoff = true; if i == 1 or pl.dead then rap.play(M.snd_flyby, 1.0) end end
            -- Two ships line up side by side either side of the middle.
            -- The live ships line up side by side, 40 apart, about the middle.
            local k, live = 0, 0
            for m, o in ipairs(M.ships) do
              if not o.dead then live = live + 1; if m <= i then k = k + 1 end end
            end
            local mid = 160 + (k - (live + 1) / 2) * 40
            local cx = s.x + s.w / 2
            s.x = s.x + (cx < mid - 8 and 8 or cx > mid + 8 and -8 or 0)
            s.y = s.y - 4
          end
        end
      end
    end
    -- A boss on screen (an enemy whose record names a song) keeps the boss
    -- sound going, as the original does.
    if M.enemies:boss_present() and not rap.sound_playing(M.snd_boss) then rap.play(M.snd_boss, 0.8) end
    for _, s in ipairs(M.ships) do s.weapons:step(s, M.enemies, M.shots, lv, M.bonus) end
    step_megabombs()
    M.shots:update(scroll)
    M.bonus:update(scroll, M.ships)
    for _, s in ipairs(ships()) do M.enemies:collide_player(s, M.shots) end
    if many then
      -- One purse: what the other players earn goes to the pilot's (player
      -- one's) money.
      for i = 2, #M.ships do
        local s = M.ships[i]
        pl.money, s.money = pl.money + s.money, 0
      end
      -- The first special picked up is selected on every ship.
      local sp = pl.special
      for _, s in ipairs(M.ships) do sp = sp or s.special end
      for _, s in ipairs(M.ships) do s.special = s.special or sp end
    end
    if M.autofire and rap.headless() and math.floor(lv.cam) % 400 == 0 and scroll > 0 then
      rap.screenshot(("autoplay_%05d.bmp"):format(math.floor(lv.cam)))
    end
  end
  -- Low shield: the warning beep, once a second.
  M.warn_t = math.max(0, M.warn_t - 1)
  for _, s in ipairs(ships()) do
    if not s.dead and s.shield > 0 and s.shield <= 25 and M.warn_t == 0 then
      rap.play(M.snd_warn, 0.8)
      M.warn_t = 70
    end
  end
  -- A ship going down explodes (in co-op the other flies on).
  for _, s in ipairs(ships()) do
    if s.dead and not s.boomed then
      s.boomed = true
      if os.getenv("RAPTUA_TRACE") then io.stderr:write(("ship %d down\n"):format(s == M.player and 1 or 2)) end
      rap.play(M.snd_crash, 1.0)
      M.shots:explode(s.x + s.w / 2, s.y + s.h / 2, true)
    end
  end

  if (lost() or (M.wave_over and M.wave_over <= 0)) and not M.end_t then
    M.end_t = 0
    if lost() then music.death() end
    if os.getenv("RAPTUA_TRACE") then
      io.stderr:write(("wave %d %s (%d ship%s)\n"):format(M.map, lost() and "lost" or "won", #M.ships, #M.ships > 1 and "s" or ""))
    end
  end
  if M.end_t then
    M.end_t = M.end_t + 1
    M.fade = math.max(0, 1 - M.end_t / 140)
    if M.end_t > 160 then
      if lost() then
        -- The death movie, then the main menu (the last save stands).
        local menu = function() scenes.switch(require("scenes.mainmenu")) end
        if M.autofire then menu() else scenes.switch(require("scenes.movie"), { sequence = "death", done = menu }) end
      elseif M.pilot then
        -- Wave flown: the pilot keeps what the ship has, moves on a wave,
        -- and lands at the hangar (the landing movie first; the sector's
        -- end movie too after its last wave), as in the original.
        pilot.collect(M.pilot, pl)
        local home = first_alive()
        if home and home ~= pl then   -- co-op: another player brought the ship home
          M.pilot.shield, M.pilot.super = home.shield, home.super
        end
        pilot.wave_done(M.pilot, M.sector)
        local p, sector = M.pilot, M.sector
        local hangar = function() scenes.switch(require("scenes.hangar"), { pilot = p }) end
        local land = function() scenes.switch(require("scenes.movie"), { sequence = "landing", done = hangar }) end
        if pilot.sector_done(p, sector) then
          scenes.switch(require("scenes.movie"), { sequence = "sector_end", done = land })
        else
          land()
        end
      else
        local nxt = M.map + 1
        if rap.find(("MAP%dG1_MAP"):format(nxt)) then
          local home = first_alive()
          if home and home ~= pl then pl.shield, pl.super = home.shield, home.super end
          pl.boomed = nil
          scenes.switch(M, { sector = M.sector, map = nxt, difficulty = M.difficulty, player = pl, autofire = M.autofire })
        else
          scenes.switch(require("scenes.mainmenu"))
        end
      end
      return   -- the next scene owns the screen (and its fade) now
    end
  end
  rap.fade(M.fade)
end

-- A ship's shield bar (and its phase shield beside it, when one is up), on
-- the right edge (player one) or the left, from y, h pixels tall; in co-op
-- the player's colour under it.
local function shield_bar(s, right, y, h)
  local x = right and rap.W - 9 or 3
  local sx = right and rap.W - 15 or 9
  local fill = math.floor(s.shield / 100 * (h - 2))
  rap.rect(x, y, 6, h, util.color(30, 30, 30))
  rap.rect(x + 1, y + h - 1 - fill, 4, fill, s.shield > 25 and util.color(60, 200, 80) or util.color(230, 50, 40))
  if s.super > 0 then
    local sh = math.floor(s.super / 100 * (h - 2))
    rap.rect(sx, y, 4, h, util.color(30, 30, 30))
    rap.rect(sx + 1, y + h - 1 - sh, 2, sh, util.color(90, 160, 255))
  end
  if #M.ships > 1 then rap.rect(x, y + h + 2, 6, 2, s.tag) end
end

-- Where each ship's bar goes: one or two ships full height (player one on
-- the right, two on the left), three or four half height (one and four on
-- the right, two and three on the left).
local BARS = {
  [1] = { { true, 10, 92 } },
  [2] = { { true, 10, 92 }, { false, 10, 92 } },
  [3] = { { true, 10, 44 }, { false, 10, 44 }, { false, 62, 44 } },
  [4] = { { true, 10, 44 }, { false, 10, 44 }, { false, 62, 44 }, { true, 62, 44 } },
}

local function hud()
  local pl = M.player
  -- Shield bars along the edges, money top-left (as in the original HUD).
  local layout = BARS[#M.ships] or BARS[1]
  for i, s in ipairs(M.ships) do
    local b = layout[i]
    if b then shield_bar(s, b[1], b[2], b[3]) end
  end
  rap.text(M.font, ("$%d"):format(pl.money), 4, 2, util.color(255, 230, 90))
  rap.text(M.font, ("WAVE %d"):format(M.map), 4, rap.H - 10, util.color(150, 150, 150))
  if pl:bombs() > 0 then
    rap.text(M.font, ("BOMBS %d"):format(pl:bombs()), rap.W - 60, rap.H - 10, util.color(255, 150, 40))
  end
  if pl.special then
    local name = Weapons.LIB[pl.special].name
    local w = rap.text_size(M.font, name)
    rap.text(M.font, name, (rap.W - w) // 2, rap.H - 20, util.color(140, 200, 255))   -- above WAVE / BOMBS
  end
  -- Co-op: another player's special, when it isn't player one's, above
  -- that, in the player's colour.
  local y = rap.H - 30
  for i = 2, #M.ships do
    local s = M.ships[i]
    if not s.dead and s.special and s.special ~= pl.special then
      local name = Weapons.LIB[s.special].name
      local w = rap.text_size(M.font, name)
      rap.text(M.font, name, (rap.W - w) // 2, y, s.tag)
      y = y - 10
    end
  end
  M.bonus:draw_message(M.font)
end

-- What moves on game frames (smooth motion places these between frames).
function M.moving()
  local w = M.weapons
  local t = { M.enemies.list, M.shots.player, M.shots.enemy, M.shots.fx, M.bonus.list,
              w.shots or {}, w.puffs or {}, w.smoke or {}, M.megas }
  for i = 2, #M.ships do
    local w2 = M.ships[i].weapons
    t[#t + 1] = w2.shots or {}; t[#t + 1] = w2.puffs or {}; t[#t + 1] = w2.smoke or {}
  end
  return t
end

function M.draw()
  if not M.level then return end
  -- Smooth motion: draw everything part-way from the last game frame to
  -- this one (game/smooth.lua); the game state is put back afterwards.
  local lists, cam, sx, sy
  if settings.smooth and not M.pause then
    local a = smooth.fraction(M.tick, settings.cadence, rap.alpha())
    lists = M.moving()
    smooth.place(lists, a)
    cam = M.level.cam
    if M.level._pcam and math.abs(cam - M.level._pcam) <= smooth.JUMP then
      M.level.cam = M.level._pcam + (cam - M.level._pcam) * a
    end
    sx, sy = {}, {}
    for i, pl in ipairs(ships()) do
      sx[i], sy[i] = pl.x, pl.y
      if pl._px and math.abs(pl.x - pl._px) <= smooth.JUMP and math.abs(pl.y - pl._py) <= smooth.JUMP then
        local t = rap.alpha()
        pl.x, pl.y = pl._px + (pl.x - pl._px) * t, pl._py + (pl.y - pl._py) * t
      end
    end
  end
  M.draw_scene()
  if lists then
    smooth.restore(lists)
    M.level.cam = cam
    for i, pl in ipairs(ships()) do pl.x, pl.y = sx[i], sy[i] end
  end
end

function M.draw_scene()
  rap.clear(0)
  M.level:draw(M.shake)
  rap.clip(Level.X0, 0, 288, rap.H)
  M.enemies:draw(true)
  M.shots:draw_ground_fx()
  M.bonus:draw()
  M.enemies:draw(false)
  M.player:draw()
  M.weapons:draw(M.player)
  for i = 2, #M.ships do M.ships[i]:draw(); M.ships[i].weapons:draw(M.ships[i]) end
  draw_megabombs()
  M.shots:draw()
  rap.clip()
  hud()
  local msg = M.end_t and (lost() and (#M.ships > 1 and "SHIPS DESTROYED" or "SHIP DESTROYED") or "SECTOR CLEARED")
  if msg then
    -- One centred line per "\n", so long messages fit the 288-pixel playfield.
    local y = 88
    for line in msg:gmatch("[^\n]+") do
      local w = rap.text_size(M.font, line)
      rap.text(M.font, line, (rap.W - w) // 2, y, util.color(255, 255, 255))
      y = y + 10
    end
  end

  if M.pause then M.pause:draw() end
end

return M
