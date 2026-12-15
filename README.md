# Screen Savior

A menu-bar-only background app that acts as a small screensaver *manager*:
after your Mac sits idle (or you trigger it manually), it takes over the
screen with whichever screensaver you've selected, then eases back to your
real desktop on any input.

Screensavers included (listed alphabetically in the menu):

- **3D Photos** — your photos fly through 3D space into spheres, cubes,
  spirals, rings, a clock, a city block, words and more. Uses the Photos
  library or a folder you choose.
- **Bouncing Windows** — captures screenshots of your real open windows and
  sends them bouncing around the screen, DVD-logo style, then eases them
  back to their exact original positions on wake.
- **Bulge** — takes one screenshot of the screen exactly as it looks right
  now, then bounces a lens-like bulge distortion across it, as if a ball
  were rolling underneath.
- **Christmas Lights** — strings glowing bulbs (C9, Tomato, Mini, Icicle or
  Globe) around the edges of a dimmed screenshot of your screen.
- **Fenêtres Volantes** — the desktop pulls back onto a reflective floor in
  a dark 3D space while your frontmost windows peel off and tumble around
  it; on wake everything flies back into place.
- **Flying Objects** — a starfield: white stars, or bubbles, balloons,
  leaves, emojis or your own pictures, flying toward you (or away) through
  the dark.
- **Hills** — a flight over rolling, fogged, grass-textured hills.
- **Jet Setter** — your flights from the Jet Setter app, flown again one route
  at a time on a globe, with a few photos from each trip. Listed once Jet Setter
  has installed its screen saver (Jet Setter › Settings › Screen Saver). Options…
  picks a globe or a flat map, day or night, and whether to show photos; these are
  the screen saver's own options, the same ones System Settings › Screen Saver shows.
- **Lattice** — a flight through an endless grid of shiny torus clusters.
- **Lotsa Glass** — a tumbling, morphing blob of refractive glass.
- **Lotsa Snow** — every snowflake is grown by a crystal-growth simulation
  before it falls, over a coloured sky or your desktop.
- **Lotsa Water** — ripples a screenshot of your screen like the surface of
  a pool, with random drops landing over time.
- **Maze** — a first-person walk through random brick (or stone, or hedge)
  mazes, past spinning items that flip the world or speed you up, to a
  smiley waiting at the exit.
- **Photo Mosaic** — a photo fills the screen, then the camera pulls back to
  reveal it's one tile of a mosaic of another photo, and so on.
- **Pipes** — 3D plastic pipes grow through space, turning at random.
- **Plasma Tunnel** — an endless flight down a twisting plasma-textured tube.
- **Water Tank** — water pours from the top of the screen (from the camera
  notch, if there is one) and fills it like a glass tank, then fish swim in —
  its own built-in fish, or 3D models you add.

(**Photo Tower**, which stacks your photos into rotating shapes, is still in
the project but hidden from the menu for now.)

## Download

Get `Screen-Savior-<version>.zip` from the
[latest release](https://github.com/pjmercurio/screen-savior/releases/latest),
unzip it and drag **Screen Savior** into Applications. It needs macOS 14 or
later and runs on Apple silicon and Intel Macs.

The app isn't notarized by Apple yet, so the first time you open it macOS says
it can't verify it. Click **Done**, then go to **System Settings → Privacy &
Security**, scroll down, and click **Open Anyway** next to the message about
Screen Savior. After that it opens normally. It lives in the menu bar, with no
Dock icon.

Screensavers that use your screen (Bouncing Windows, Bulge, Christmas Lights,
Fenêtres Volantes, Lotsa Water, Water Tank, and Lotsa Snow over your desktop)
ask for **Screen Recording** permission, and the photo ones ask for access to **Photos**.

## Screenshots

<!-- screenshots:start -->
<table>
  <tr>
    <td align="center" width="33%"><img src="docs/screenshots/3d-photos.jpg" alt="3D Photos"><br><sub><b>3D Photos</b></sub></td>
    <td align="center" width="33%"><img src="docs/screenshots/bulge.jpg" alt="Bulge"><br><sub><b>Bulge</b></sub></td>
    <td align="center" width="33%"><img src="docs/screenshots/christmas-lights.jpg" alt="Christmas Lights"><br><sub><b>Christmas Lights</b></sub></td>
  </tr>
  <tr>
    <td align="center" width="33%"><img src="docs/screenshots/fenetres-volantes.jpg" alt="Fenêtres Volantes"><br><sub><b>Fenêtres Volantes</b></sub></td>
    <td align="center" width="33%"><img src="docs/screenshots/flying-objects.jpg" alt="Flying Objects"><br><sub><b>Flying Objects</b></sub></td>
    <td align="center" width="33%"><img src="docs/screenshots/hills.jpg" alt="Hills"><br><sub><b>Hills</b></sub></td>
  </tr>
  <tr>
    <td align="center" width="33%"><img src="docs/screenshots/jet-setter.jpg" alt="Jet Setter"><br><sub><b>Jet Setter</b></sub></td>
    <td align="center" width="33%"><img src="docs/screenshots/lattice.jpg" alt="Lattice"><br><sub><b>Lattice</b></sub></td>
    <td align="center" width="33%"><img src="docs/screenshots/lotsa-glass.jpg" alt="Lotsa Glass"><br><sub><b>Lotsa Glass</b></sub></td>
  </tr>
  <tr>
    <td align="center" width="33%"><img src="docs/screenshots/lotsa-snow.jpg" alt="Lotsa Snow"><br><sub><b>Lotsa Snow</b></sub></td>
    <td align="center" width="33%"><img src="docs/screenshots/lotsa-water.jpg" alt="Lotsa Water"><br><sub><b>Lotsa Water</b></sub></td>
    <td align="center" width="33%"><img src="docs/screenshots/photo-mosaic.jpg" alt="Photo Mosaic"><br><sub><b>Photo Mosaic</b></sub></td>
  </tr>
  <tr>
    <td align="center" width="33%"><img src="docs/screenshots/pipes.jpg" alt="Pipes"><br><sub><b>Pipes</b></sub></td>
    <td align="center" width="33%"><img src="docs/screenshots/plasma-tunnel.jpg" alt="Plasma Tunnel"><br><sub><b>Plasma Tunnel</b></sub></td>
    <td align="center" width="33%"><img src="docs/screenshots/water-tank.jpg" alt="Water Tank"><br><sub><b>Water Tank</b></sub></td>
  </tr>
</table>
<!-- screenshots:end -->

## Project layout

<pre>
ScreenSavior/
  App/                        — shared infrastructure, used by every screensaver
    main.swift
    AppDelegate.swift
    AppSettings.swift
    SettingsMigration.swift        — carries settings over from the old Flying Windows bundle ID
    StatusItemController.swift
    IdleMonitor.swift
    OverlayWindow.swift
    ScreensaverOverlayView.swift   — shared base class (lifecycle, timer, wake detection)
    PassthroughView.swift
    Screensaver.swift              — the module protocol + registry
    DesktopBackgroundCapture.swift
    Info.plist
  Screensavers/
    <i>Screensaver-Specific Code</i>
</pre>

### Adding another screensaver

1. Add a case to `ScreensaverKind` in `App/Screensaver.swift`.
2. Create a `Screensavers/<Name>/` folder with a class conforming to the
   `Screensaver` protocol, plus an overlay view subclassing
   `ScreensaverOverlayView` (override `contentDidLaunch`,
   `contentShouldReturnHome`, `contentStep`, and optionally
   `contentIsAllHome` if the content has real "home" positions to return
   to, like Bouncing Windows does and Photo Tower/Bulge don't). Set
   `needsScreenRecordingPermission` to whether the module captures
   anything via ScreenCaptureKit — `AppDelegate` only prompts for the
   permission when the selected screensaver actually needs it.
3. Register the module in `ScreensaverRegistry.all`.
4. Add the new files to the Xcode target (see below) inside a matching
   `Screensavers/<Name>` group.

Everything else — the menu bar entry, the idle timer, the overlay window,
mouse/keyboard wake detection, the fade-out — is handled by the shared
`App/` code automatically.

## Using it

Everything is in the menu bar icon:

<p align="center"><img src="docs/menu.png" alt="The Screen Savior menu, with the Screensaver submenu open" width="420"></p>

- **Start Now** — trigger immediately, useful for testing.
- **Start After** — how long your Mac sits idle before it kicks in.
- **Screensaver** submenu — pick any screensaver (listed alphabetically,
  each with its icon), or Random. Photo Tower is hidden for now
  (`ScreensaverKind.isHidden`): it's left out of the menu and the random pick.
- **Options…** — opens settings for whichever screensaver is currently
  selected. Grayed out if that screensaver has no settings.
- **Open Screen Savior at login** — a checkbox at the bottom of every
  Options window; it takes effect right away (no need to Save).
- Move the mouse or press any key to send it home early.

### Screen Recording permission

First trigger of a screensaver that uses your screen (Bouncing Windows,
Bulge, Christmas Lights, Fenêtres Volantes, Lotsa Water, Water Tank, and
Lotsa Snow when it falls on the desktop) prompts for Screen Recording access (or shows an alert pointing you to System Settings).
After granting it, **fully quit and relaunch** the app — macOS doesn't
apply a newly granted permission to an already-running process. The other
screensavers don't need this permission at all.

### Photo Tower folder

Click **Options…** with Photo Tower selected, then **Choose Folder…** to
point it at a folder of photos. No folder chosen yet → it falls back to
colored placeholder tiles rather than looking broken.

### Lotsa Water

Ported from a real open-source screensaver of the same name (source
provided directly, not written from scratch) — its `Water.c` is a genuine
2D wave-equation solver via Fourier mode synthesis (a superposition of
`cos(pπx/lx)cos(qπy/ly)` standing waves with time-oscillating/decaying
amplitudes), with each raindrop added as a localized impulse superimposed
onto the running wave state. `WaterSurface.swift` is a line-for-line
Swift translation of that solver, keeping its exact formulas/constants;
only the rendering technique changed. The original rendered by warping a
coarse OpenGL vertex mesh with a Snell's-law refraction calculation per
vertex, plus a sphere-mapped specular pass. This port instead builds a
small per-frame "field map" image (`WaterFieldMapBuilder`) encoding that
same refraction math, then warps + shades the full-res screenshot with it
in one custom Core Image kernel (`WaterRefractionKernel`) — no OpenGL,
consistent with how Bulge already uses Core Image. The specular
"reflections.png" glint pass from the original was left out of this first
version; the Detail/Accuracy/Slow motion/Rainfall/Water depth slider
ranges and defaults match the original's config sheet exactly.

### Pipes

The classic 3D pipes: lit plastic tubes grow cell by cell through a
24×18×36 grid seen in perspective, turning at random, never crossing
themselves or each other. Each pipe starts with a ball, bends with a
rounded elbow (or ball joints — "Joints" option), and ends rounded when it
gets boxed in or reaches its length; a new color then takes over. After
"Start over after" seconds the scene fades to black and begins again.

- `PipesScene` — the grid, the growth rules, and the tube/elbow/sphere
  meshes. A pipe lays out its next half-cell only when its head gets there,
  so a turn always knows both directions.
- `PipesRenderer` — finished geometry is appended once to a persistent
  buffer; only the growing heads are rebuilt each frame. 4× MSAA.
- Options: speed, pipes at once (1–6), start-over time, joint style, and
  **3D Review** — when the pipes finish, the whole structure turns 270°
  about its vertical center (eased over 12 s, camera backing off a little,
  a slight tilt) before the fade.

### Christmas Lights

Takes one screenshot of the screen as it looks right now (needs Screen
Recording, like Bulge), dims it, and strings old-fashioned C9 bulbs around
the edges — yellow, red, blue, green — on a green cord with ribbed sockets.
The bulbs switch on one after another around the string, and their colored
light falls on the dimmed screen: it multiplies what's underneath (so
light-colored windows pick up the glow most, like a lit wall) plus a little
added color so it still shows over black. On wake the lights go out and the
screen brightens back.

The options include the bulb shape — classic C9 glass; Tomato (squat, ribbed
globes of lightly frosted red glass with a green leafy calyx over the
socket); Mini (slim cylinders with a little sealing tip, in square plastic
bases); Icicle (minis on strands hanging from a cord along the top of the
screen, dipping under the notch, now and then one much longer); or Globe
(faceted LED balls, like berries, on slim bases) — and the colors: Rainbow,
Soft White (clear glass with warm-white filaments; minis and icicles get a
white cord and bases; globes glow warm white), Red, Blue or Green. Tomatoes are
always red, so the color choice is greyed out for them. A live preview in
the Options window shows the choices before they're saved.

- `ChristmasLightsLayout` — bulb positions around a rounded rectangle
  (alternating tilts, flipped where they'd crowd a corner, count a multiple
  of 4 so colors stay in order), and the cord/socket artwork drawn once with
  Core Graphics. On screens with a camera notch (from `safeAreaInsets` and
  the auxiliary top areas) the string dips down around it.
- `ChristmasLightsShaders.metal` — the lit background, the cord lit by the
  bulbs, and each bulb shaded procedurally as colored glass with a hot core,
  a highlight and a halo.
- Options: pattern (Steady, Twinkle, Chase, Slow Fade), screen brightness,
  glow strength, bulb size.

## Water Tank

Takes one screenshot of the screen exactly as it is and fills it like a glass tank. A clear stream pours in from the top and the water level rises from the bottom. Waves and rings spread from where the stream lands, bubbles churn up and rise to pop at the surface, and spray splashes up. Underwater, the screen is seen bent and wobbling through the water, with a faint blue-green tint that deepens with depth and caustic light playing over it. The falling stream itself acts as a lens, flipping and magnifying what's behind it. On a screen with a camera notch, the water comes out of the notch: a few drops swell on its lip and fall first, then it gushes out across the lip and pinches into a stream; once full it trickles to a stop and drips now and then like a tap. Once the tank is about a third full (or reaches its fill level, if that's lower), fish start swimming in one by one from either side, always staying below the waterline as it rises. They wander about the water at different depths and are seen through the water like everything else (wobble, tint and caustics). The tank stays full; on wake, the water drains away quickly.

Options: fill level (20–100% of the screen), time to fill (20 s to 5 min), how many fish (0 to 20) and which ones, caustic strength and water tint. Needs Screen Recording permission, like Bulge.

### Fish

The **Fish type** pop-up picks which fish swim in:

- **Built-in Fish** — ten fish made in code (`WaterTankBuiltInFish`):
  a lofted body shaped for each species, see-through fins with rays and
  rippling edges, pectoral and pelvic fins that scull as they swim, and
  glossy domed eyes. The skin is a side-view painting projected through,
  with a relief map giving it real surface detail: overlapping scales, the
  gill cover's edge, lateral-line pores and fin rays all catch the light.
  Caustics from the water's surface play over them as they swim. Four of
  them are real fish, Melvin the betta, a clownfish, a leopard shark and a
  garibaldi:
  each body is traced from a video of the fish, and wears a frame of it,
  cut out, as its skin. They're always
  available.
- **My Fish** — your own 3D models (below).
- **All Fish** — everything available, mixed. The default.

If the choice has no fish (an empty folder, say), the built-in fish swim instead.

To look at the built-in fish up close, run `python3 scripts/fish_browser.py`
with a Debug build. It exports each one as a `.usdz` (which Xcode and Quick
Look open) and a `.glb`, and opens a web page where you can orbit around
them, watch them swim, and switch between them. The page is at
http://127.0.0.1:8765/ until you press Ctrl-C; everything goes in `build/fish-browser/`.

**Adding your own fish.** Click **Show Fish Folder** in Water Tank's options,
or open `~/Library/Application Support/Screen Savior/Water Tank Fish/`, and
drop in models:

- **Formats:** `.usdz`, `.usd`, `.usda`, `.usdc` or `.obj` (an OBJ's `.mtl`
  and textures go beside it). Each file is one kind of fish.
- **Facing:** nose toward **+x**, back up **+y**. A model whose longest side
  runs along z is turned so **+z** is the nose (the usual USDZ forward).
- **Size:** anything; every model is scaled to a typical fish's length. To
  change that, or how fast it swims, add tags to the file name:
  `Shark [size 2.5] [speed 0.6].usdz` (size and speed relative to a typical fish).
- **Swimming:** applied for you — a wave along the body that grows toward
  the tail and quickens with speed, curling into turns and leaning into them.
  Skinned or rigged animation in the file isn't used.
- Changes are picked up the next time the tank fills.

**Other fish sources.** Another module can add its own fish as a further
choice in the pop-up by appending a `WaterTankFishSource` to
`WaterTankFishSources.extra` (see `WaterTankFishKinds.swift`); its fish
conform to `WaterTankFish` and draw themselves.

## Flying Objects

A starfield of things: objects fly toward you out of the distance (or away
from you into it), growing as they near, fading in far off and spinning as
they go. Every object has a 3D position and is projected onto the screen;
all of them are drawn in one instanced Metal draw call, far to near, from a
single texture atlas.

The **Object** pop-up picks what flies:

- **Stars** — plain white points of light, the classic starfield. The default.
- **Bubbles, Balloons, Leaves** — drawn in code with Core Graphics
  (`FlyingObjectsArt`), each in a few colors. Bubbles flying toward you pop
  just before they'd reach the camera if they're near the middle of the
  screen, bursting into scraps of film and
  droplets that fly apart and fade.
- **Emojis** — whichever emojis you type or paste into the **Emojis** field
  (⌃⌘Space opens the emoji picker), drawn with the system's color emoji
  font. Flags, skin tones and joined emojis work; anything that isn't an
  emoji is ignored.
- **Mix of Everything** — all of the above at once, emojis included.
- **My Images** — your own pictures. Click **Add Images…** to copy some in,
  or **Show Folder** to open
  `~/Library/Application Support/Screen Savior/Flying Objects/` and manage
  them by hand. PNG, JPEG, HEIC, GIF, TIFF, WebP, BMP, PDF and SVG all work;
  pictures with transparent backgrounds look best. Up to 64 are used. With
  an empty folder, stars fly instead.

Options: direction (toward you or away), speed, density (20 to 2,000
objects in flight), size, falloff (how quickly distant objects fade into the
background; 0 keeps them all fully bright), spin, motion blur (each object
streaks behind it, drawn as fading copies along its recent path) and the
background color. A live preview at the top of the Options window runs the
real renderer and follows every control as you change it, before you Save.

## Maze

A first-person walk through a random maze, generated fresh each time (a
randomized depth-first search, so there's exactly one way through). You
keep your right hand on the wall, which in a maze like this always gets you
out, but you wander on the way, as if exploring. The corridors are lit by
a lamp you carry, so they fade into darkness down long passages. Waiting in
the exit room is a big yellow smiley that turns to watch you come in; after
a few seconds the view fades and a new maze begins.

Along the way are spinning items. Walking through a purple icosahedron turns
the world upside down (the next one turns it back), and a glowing blue orb
speeds you up for a few seconds.

All the textures (brick, stone and hedge walls, floor tiles, the plaster
ceiling and the smiley's face) are drawn in code with Core Graphics
(`MazeArt`); the maze is drawn with Metal.

Options: walls (brick, stone or hedge), maze size (5×5 to 25×25 cells),
walking speed, and whether items appear.

## Design notes worth knowing

- **Photo Tower, Bulge, and Lotsa Water have no "return home."** Photo
  Tower's tiles are synthetic photo content, and Bulge/Lotsa Water are a
  single screenshot with a moving distortion — none has a real position
  to ease back to. Waking any of them just stops new activity (Lotsa
  Water lets its existing ripples decay via the wave solver's own
  physical damping instead of just cutting them off) and lets the
  overlay's own fade-out reveal the desktop — snappier than Bouncing
  Windows' animated return, by design, not a bug.
- **Only screensavers that capture the screen need Screen Recording** —
  Bouncing Windows, Bulge, and Lotsa Water do, Photo Tower doesn't. Each
  module reports this via `needsScreenRecordingPermission`, and
  `AppDelegate` only prompts when the selected one actually needs it.
- **Bulge and Lotsa Water capture everything, `DesktopBackgroundCapture`
  capture everything but windows.** Both want "the screen exactly as it
  looks right now," so `DesktopBackgroundCapture.captureExactScreen(for:)`
  uses an empty window-exclusion list — deliberately different from the
  desktop-only capture Bouncing Windows and Photo Tower use for their
  backgrounds.
- **Every display, always** — each connected display runs its own copy of
  the selected screensaver. (There used to be a "Show on All Displays"
  menu toggle; it's gone, and the setting is always on.)

## Ending the screensaver with the keyboard

Any key (including a lone modifier) ends every screensaver immediately, skipping
its wrap-up animation (AppDelegate `killAll`): a local key monitor while the
overlay is key, plus a 20 Hz poll of `CGEventSource.secondsSinceLastEventType`
for key events, so it works even if another app kept keyboard focus and without
Input Monitoring permission. Mouse movement still wakes with the normal wrap-up.

**Command is for screenshots**: a combination with ⌘ (⌘⇧3, ⌘⇧4, ⌘⇧5)
never ends the screensaver, and while ⌘ is held nothing does. Hold ⌘ on its own
for a second and the screensaver is pinned: clicks, drags and keys are all
ignored until ⌘ is tapped on its own again. A lone tap of ⌘ ends it like any
other key.

## License

Screen Savior is free software, released under the GNU General Public
License, version 2 — see [LICENSE](LICENSE). It has to be: Hills and Lattice
are ported from GPL v2 code, and the license covers the whole app they ship
in. You may copy, change and share it under those terms.

## Credits

Several of these screensavers are ports or reimplementations of classic Mac
and OpenGL screensavers. Thanks to their original authors:

- **Hills** — ported from Hills by Nicolas P. Rougier, brought to Mac OS X
  by Chris Kent, released under the GNU General Public License (v2). The
  terrain heightmap, light map and grass texture come from that project.
- **Lattice** — ported from Lattice, one of Terence Welsh's Really Slick
  Screensavers (rssavers), released under the GNU General Public License
  (v2). The torus textures come from that project.
- **Lotsa Water, Lotsa Snow, Lotsa Glass** — ported from the Lotsa
  screensavers by Dag Ågren (WAHa.06x36, c3.cx). Lotsa Water's wave
  solver is a line-for-line translation of the original `Water.c`.
- **Plasma Tunnel** — a Metal port of Plasma Tunnel by awe^fruitz of dojo.
- **Fenêtres Volantes** — a port of Fenêtres Volantes from
  objective-cocoa.org.
- **3D Photos** — a reimplementation of David McNerney's MovingPhotos3D.
- **Pipes** — inspired by the classic 3D Pipes screensaver.
