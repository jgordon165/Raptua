# Raptor v1.2 data formats

Everything is little-endian. Status: **known** = checked against the v1.2 shareware data by the decoders and tests. **guess** = consistent with the data but not yet confirmed against `RAP.EXE`.

## Distribution (shareware `1rap12.zip`)

`RAPSW12.SHR` is a PKZIP archive with a PKLITE-packed self-extractor stub in front, so `unzip` reads it directly. It holds `RAP.EXE`, `SETUP.EXE`, `RAPHELP.EXE`, `FILE0000.GLB` (text, sounds, music) and `FILE0001.GLB` (graphics, levels).

## GLB archive (known)

- A table of 28-byte entries at offset 0: `u32 flags, u32 offset, u32 length, char name[16]`.
- Entry 0 is a header. Its `offset` field holds the item count.
- Each table entry is encrypted on its own. Item data is encrypted when `flags & 1`, as one stream.
- Cipher: key `32768GLB`, starting at position `25 % 8`. "Previous" starts as that key byte. `plain = cipher - key[pos] - previous_cipher` (mod 256), then the position advances and wraps. Encrypting an all-zero header gives the signature `64 9B D1 09`.
- Names are not unique. Animation frames share one name and sit next to each other, so frame *n* of `NAME` is `find(NAME) + n`. Some items have no name (tiles, sound variants).
- Item handle = `(file_number << 16) | index`.

## Images: `*_PIC`, `*_BLK`, tiles (known)

The header is five `u32`: `a, b, spans, width, height`.

- `spans == 0`: `width*height` raw palette indices follow (full screens, tiles).
- otherwise: runs `{i32 x, i32 y, i32 linear, i32 n, u8 pixels[n]}` (`linear = x + 320*y`), ending with a run where `linear == n == -1`. Pixels not in a run are transparent.
- `a`/`b` (guess): full screens have `1, 1`. On sprites they vary and may be a hotspot or a draw mode.

## Player ship `LPLAYER_PIC` (known)

Seven 32×32 sprite frames: banked hard left (0), level (3), banked hard right (6). `SHIPGLOW_BLK` (4 frames, 56×56) is an expanding ring around the ship, probably the shield flash (guess).

## Palettes `*_DAT` (known)

768 bytes of 6-bit VGA RGB. `PALETTE_DAT` is the game palette. `POGPAL`, `CYGPAL` and `TAIPAL` are for the Apogee, Cygnus and warning screens.

## Fonts `*_FNT` (known)

`i32 height, i16 offset[256] (-1 = missing), u8 width[256]`, then glyph bitmaps (`width*height` bytes each, 0 = transparent).

## Tiles (known)

Tiles are the unnamed items between `STARTGnTILES` and `ENDGnTILES`, each a raw 32×32 image. Map cell (tile *t*, set *s*) draws item `STARTG{s+1}TILES + 1 + t`.

## Levels `MAPnGn_MAP` (known)

- `u32 file_size, u32 actor_offset (0x1524), u32 actor_count`
- `9 × 150` cells of `u16 tile, u16 tileset`, top row first. Play starts at the bottom and scrolls up.
- Actors: 24 bytes each: `link, slib, x (column 0–8), y (row), game (sprite bank), level (difficulty gate: 3/4/5 = easy/medium/hard; other values are special)`.

## Sprite library `SPRITEn_ITM` (known)

There are 131 records of 528 bytes in the shareware data.

| Bytes | Field |
|---|---|
| 0–15 | name of the first frame (`SHIP01G1_PIC`) |
| 16–119 | 26 × i32, Lua `f[1..26]`: item, bonus, explosion type, shot spacing, (ground, unused), suck, frame rate, frame count, countdown, rewind, anim type, shadow, boss flag, hit points, bounty, shoot start, volleys per burst, burst rest, move speed, flight point count, repeat-from point, flight type, gun count, engine count, (sfx, unused), song |
| 120–407 | six `i16[24]` per-gun tables: shot type, engine flame x, y, width, shot origin x, y |
| 408–467 | `i16[30]` flight path x |
| 468–527 | `i16[30]` flight path y |

`item` is a GLB handle in the original build (it doesn't match v1.2's handles), so frames are looked up by name. `bonus` is an object number (see `scripts/game/weapons.lua`). Flight types: 0 repeat, 1 linear, 2 kamikaze, 3 ground, 4 ground moving left, 5 ground moving right. Air paths are offsets from the spawn column and the screen's middle line (y = 100). The game logic runs once every 3 vertical blanks (70/3 ≈ 23.3 Hz), and the map scrolls 1 pixel per frame. An actor spawns when its row is 3 rows above the top of the screen.

## Tile damage `FLATSGn_ITM` (known)

8 bytes per tile of the set (672 for G1): `i16 linkflat, i16 unused (0), i16 hits, i16 bounty`. `hits == -1` means the tile is indestructible, and its `linkflat` is itself. Otherwise, when its hit points run out, the tile becomes `linkflat`, its wrecked version (rubble, a broken bridge), and pays `bounty`. 156 of the 672 G1 tiles are destructible.

## Sounds `*_FX` (known)

Each `NAME_FX` is an empty marker. It is followed by unnamed items, one per sound device, each starting with a `u16` format: 0 = PC speaker, 1 and 2 = the FM/AdLib versions, 3 = digitized. The digitized one is a DMX sound: `u16 3, u16 rate (11025), u32 samples`, then unsigned 8-bit mono PCM. All 26 effects have a digitized version. Raptua uses only those.

## Music `*_MUS` (known)

DMX MUS: `"MUS\x1A", u16 score_len, u16 score_start, u16 channels, u16 secondary, u16 instrument_count, u16 reserved, u16 instruments[]`, then the score. Each event byte holds: bit 7 = a delay follows, bits 4–6 = type (release, play, pitch bend, system, controller, measure end, score end), bits 0–3 = channel. The delay is a variable-length run of 7-bit groups, in ticks of Raptor's 70 Hz music service (Doom plays MUS at 140 Hz; Raptor at half that). Channel 15 is percussion. v1.2 has 16 songs: `APOGEE`, `RINTRO`, `MAINMENU`, `HANGAR`, `RAP1`–`RAP8` and `BOSS1`–`BOSS4`.

`GENMIDI_OP2` is the OPL bank: `"#OPL_II#"`, then 175 instruments of 36 bytes (`u16 flags` (1 = fixed pitch, 4 = double voice), `u8 finetune`, `u8 fixed_note`, then two 16-byte voices of modulator/feedback/carrier registers and an `i16` note offset), then 175 names of 32 bytes. Instruments 0–127 are melodic; 128–174 are percussion for keys 35–81.

Raptua plays them on an emulated OPL3 (ymfm's YMF262), 18 voices, with left/right from the MUS pan controller.

## Movies `*_AGX` (known)

A movie is a run of consecutive `_AGX` items sharing one name, one per frame. Each frame is a list of runs: `u16 marker` (0 ends the frame), `u16 unused`, `u16 offset`, `u16 length`, then `length` palette indices copied to that offset in the 320×200 screen. Anything not in a run stays as it was, so later frames hold only what changed, and an 8-byte all-zero frame changes nothing. A movie's first frame starts with one extra byte, the colour to clear the screen to before its runs. Movies are drawn in the game palette (`PALETTE_DAT`).

The original's sequences (frame rates in 70 Hz vertical blanks; `scripts/game/movies.lua`):

- **Intro:** `CHASE` (8, fly-bys on frames 4 and 9), `SHIPSD1` twice (18, jet loop), `PILOT` (10), `SHIPSD1` then `SHIPSD2` (18, gunfire), `EXPLO` (12, hits then explosions, fading out).
- **Landing:** `BASE` (not in the shareware), then `LANDING` (10).
- **Death:** `DOWN` (11), then `SDEATH` (3, eight times).
- **Sector cleared:** `GAME1END` (4, eight times).

## Pickups and the end of a wave (known)

- **Pickup pictures:** each object has its own `BONUSnn_PIC` by the original's object table, not by object number. Objects 0–8 match their numbers. After that: bomb 9 → `BONUS21`, energy grab 10 → `09`, megabomb 11 → `10`, pulse cannon 12 → `11`, laser 13 → `12`, death ray 14 → `13`, phase shield 15 → `14`, shield energy 16 → `15`, detector 17 and cash 18 → `16`, cash 19–22 → `17`–`20`, energy orb 23 → `22`.
- **Drops:** a destroyed enemy with a bonus number (sprite lib `f[2]`) drops that object. An "energy" ship (explosion type 8, nine in `SPRITE1_ITM`) also drops the energy orb, object 23, worth $50. At most 9 orbs are about at once.
- **End of a wave:** the wave is won once the map's last actor has appeared and every enemy is gone, the boss included. Reaching the top of the map isn't enough. After that come 60 game frames. For the last 40, the controls are taken away, the fly-by sound plays, and the ship moves 8 px a frame toward the middle and 4 px a frame up, off the top of the screen.

## Help pages (known)

The help pages are the text items between the `STARTHELP` and `ENDHELP` markers in `FILE0000.GLB`. They're drawn in `HELP_SWD`'s text field by its layout script. F1 opens help at the page for the current screen (`HELP1` main menu, `GAMEHLP1` in a mission, `HANGHLP1`, `COMPHLP1`, `STORHLP1`), and Up and Down cycle through all of them.

## Pilot saves `CHAR0000.FIL`–`CHAR0009.FIL` (known)

These are loose files next to the GLBs, not in an archive. They use the GLB cipher keyed `CASTLE` (starting at 25 mod 6). The 88-byte pilot record and the item records after it are each enciphered separately, with the cipher restarting for each part.

- **Pilot record:** `char name[20]`, `char callsign[12]`, `i32` photo (0–3), `u32` credits, `i32` current special weapon (object number), `i32` sector (from 0), `i32` next wave in each of the 3 sectors (from 0), `i32` item count, `i32` difficulty per sector [4], `i32` training flag, `i32` training finished.
- **Item records:** 24 bytes each: two unused pointers, `i32` amount, `i32` object number, an unused pointer, `i32` equipped. Shield energy (16) and super shield (15) carry their level as the amount. The original refuses to load a pilot with no shield energy.

Raptua lists these pilots in Load alongside its own. Loading one carries it on in Raptua's save format, and the `.FIL` file is never written. Deleting one only hides it from the list.

## Demo recordings `DEMOnG1_REC` (known)

12 bytes per game frame: four `i8` buttons (fire, next special, megabomb, unused), `i16` x and y (the ship's top-left in screen pixels), `i16` bank frame (0–6, 3 = level), `i16` unused. Record 0 is a header: frame count in the bank field, sector (from 0) in x, wave (from 0) in y. The three shareware demos fly sector 1, waves 3, 5 and 7. Raptua replays the recorded ship position and buttons. The enemies are Raptua's own, so a replay isn't a frame-exact copy of the original demo.

## Window layouts `*_SWD` (known)

The menus and dialogs. Each starts with a 120-byte window header: eight `i32` (version, size, arrow-key flag, display, two unused, id, type), the window's name and fill item as `char[16]` each, then `i32` item, fill (0 colour, 1 texture tiled, 2 picture, 3 see-through), lock, offset of the first field, text offset, first focused field, option, colour, field count, x, y, width, height, shadow.

Fields follow, 148 bytes each: `i32` type (1 text, 2 button, 3 input, 4 mark, 5 close, 6 drag bar / title, 7 sunken box, 8 raised box, 9 picture, 11 slider), id, hot key, keyboard flag, two unused, input options, button state; name, item and font name (`char[16]` each, with an `i32` item number after the item name); then `i32` font id, base colour, max characters, fill, colour, highlight colour, mark, save-under, shadow, selectable, x, y, width, height, text offset, unused.

A field's text is `maxchars` bytes at (field start + text offset), in a text area after the last field. Text is drawn as glyph shade plus the field's base colour. A text field whose item is a `_TXT` item shows that text through its layout script: `TEXT_POS x y`, `TEXT_RIGHT dx`, `TEXT_DOWN dy`, `TEXT_COLOR c` and `TEXT_IMAGE name x y`, with other lines printed one font height + 3 pixels apart, ending at byte `0x1A`. Bevels shade the pixels underneath darker or lighter rather than drawing a fixed colour. Some labels (the detail button, a yes/no question, a message) were filled in by the program, so Raptua supplies its own wording for those.

## Music cues (known)

Apogee logo `APOGEE`, intro `RINTRO`, main menu `MAINMENU` (`RINTRO` when opened over a game), hangar and sector pick `HANGAR`, death `RAP5`, credits `BOSS4`, `BOSS2`, `BOSS3` in turn. Each wave plays from a per-sector table (`scripts/game/music.lua`); sector 1 is `RAP8, RAP2, RAP4, RAP7, RAP6, RAP2, RAP3, RAP4, RAP6`. An enemy whose sprite record names a song keeps the boss sound effect going while it's on screen.

## Hangar, ship computer and store (known flow)

- **New Mission** opens registration (`REGISTER_SWD`): name, callsign and one of four photos, then the difficulty. **Load Mission** opens the pilot list (`LOAD_SWD`). Both lead to the hangar.
- **Hangar** (`HANGAR_SWD`): four view areas (type 11 fields): fly a mission, the supply room, main menu, save. The selection starts on the supply room.
- **Ship computer** (`SHIPCOMP_SWD`): pick a sector (each needs its data file: `FILE0001.GLB` for sector 1, `FILE0002/3.GLB` for 2 and 3), or auto-select the first one not cleared. Its three buttons toggle lights that switch on the secret enemies (actor levels 0–2). `LOADCOMP_SWD` shows the sector and wave while the mission loads.
- **Store** (`STORE_SWD`): buy and sell modes, previous/next, accept. Object *n*'s description is `ITEMnn_TXT`. Selling pays half the price. Energy is sold in lots of 25 shield points, megabombs and phase shields one at a time (up to 5 each; as in the original, phase shields stack: one is up at a time, at 100, and takes whole hits; a spent one is gone and the next comes up). The shareware store sells objects 0–4, 6–8, 11, 12 and 15–17.
- After each wave the pilot lands back at the hangar. Raptua saves pilots in its own format (`pilotN.lua` in the preferences folder), not the original's.

## Difficulty (known)

Map actors carry a level: 3 easy, 4 medium, 5 hard, 0–2 secret. Training and Rookie spawn level 3 only, Veteran 3–4, Elite 3–5. On Training and Rookie, bosses get half their hit points and a quarter fewer volleys.

## Open questions

- Enemy movement and firing rules (sprite library tables and paths).
- AGX cutscene frames, SWD window layouts, REC demo macros.
