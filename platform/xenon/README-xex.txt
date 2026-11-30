RAPTUA FOR THE XBOX 360 (.XEX)
==============================

Raptua (a Lua recompilation of Raptor: Call of the Shadows) built as an
Xbox 360 title (raptua.xex) with xsdk (openpak/x360-sdk). It runs on a
console that runs unsigned code: BadUpdate with FreeMyXe (or XeUnshackle),
an RGH or a JTAG. Launch it from the dashboard, Aurora or a file manager.

No game data is included. You need your own copy of Raptor v1.2 (shareware
or registered).

1. Copy this whole "raptua" folder to a USB stick (FAT32) or the hard
   drive, so it holds  raptua.xex  and  scripts/ ...
2. Copy FILE0000.GLB and FILE0001.GLB from your Raptor into  raptua/data/
   (in the shareware zip they're inside RAPSW12.SHR, which unzips like a
   normal .zip).
3. Launch raptua.xex.

Controls
--------
  Left stick / D-pad     fly, move in menus
  A, X or right trigger  fire (A also chooses in menus)
  B                      next special weapon
  Y                      megabomb
  START                  pause / continue
  RB                     help
  BACK                   choose in menus

To leave, choose QUIT on the main menu (or press B there) and answer YES to
"Return to the dashboard?". The title stops its sound and ends; the console
goes to its default dashboard (Aurora or FreeStyle if DashLaunch makes it
the default).

By default QUIT goes back to whatever started Raptua, wherever it lives and
whatever its .xex is called. The console keeps no path for that, so when
Raptua starts it reads the title ID in every .xex on the USB sticks and the
hard drive (a few folders deep) and goes back to the one with the ID the
console gives for the title before it, or, when the console gives none (as
on BadUpdate), the dashboard's (FFFE07D1, the ID custom dashboards run as).
raptua.log lists every .xex it saw, with its ID, and which one QUIT will
start.

To leave somewhere else, give QUIT exit commands, tried in order:
"back" (what started Raptua, found at start-up), "launch <path>" starts that .xex
(any homebrew .xex while BadUpdate / FreeMyXe's patches are in place; a
missing file moves on to the next command) and "dashboard" ends the title
(on BadUpdate the stock dashboard, where the softmod is gone). They come from
raptua.xex's command line if whatever starts it passes one:
    raptua.xex --exit "launch Usb0:\Aurora\default.xex; dashboard"
or else from dashboard.txt next to raptua.xex, one command per line (a line
with just a path still means "launch" it). Drives: Usb0:, Usb1:, Usb2:, Hdd:,
game: (the raptua folder) or a full \Device\... path.

If QUIT doesn't get to Aurora, raptua.log (next to raptua.xex) has the story:
the command line, the commands, which title started Raptua and where its
.xex was found, each launch tried,
and whether the console refused it ("came back: not launched").

Settings (volumes, game speed) are saved next to raptua.xex.

Aurora art
----------
The aurora/ folder has Raptua's own pictures at Aurora's asset sizes:
icon.png (64x64), banner.png (420x96), boxart.png (900x600) and
background.png (1280x720). Raptua has its own title ID (52415054), so in
Aurora you can give it these as its assets (from the game's asset options,
loading the images from the USB stick) without them showing on other
homebrew titles.

If something goes wrong
-----------------------
If the data files aren't found, the screen says so and shows the folder it
looked in. A script error is shown on screen too (START exits). Both, and the
folders used, are written to raptua.log next to raptua.xex.

Smooth motion and controller setup
----------------------------------
Options > ADVANCED > SMOOTH MOTION draws 60 frames a second: the map,
enemies and shots glide between the game's own frames (about 17 to 23 a
second, as in the original). Where enemies go, how fast and when they fire
doesn't change; only the in-between pictures are new, a fraction of a frame
behind. Off by default. MUSIC TEMPO plays the music a little faster (+3% to
+15%, same pitch), and GAME SPEED is there too.

Options > ADVANCED > CONTROLLER SETUP sets which buttons fire, change the special weapon and
drop a megabomb (A, B, X, Y, LB, RB, LT, RT or the sticks pressed in):
press a button for each in turn, then any button to keep them, or BACK to
put the old ones back. The stick and D-pad always fly; START is the menu.

On the new pilot screen, press A on the name or callsign box for the
on-screen keyboard: the D-pad moves, A types, B rubs out, X is a space and
START is done.
