# Frost theme

Settings > Appearance > Look > **Frost theme** (owner, 2026-12-14: users find VesperTV "not very modern").
Per viewer (`vesper_frost_theme` through `_vk`, off by default), copied by profile copy. Mockups the owner picked
from: `C:/Users/aarse/frost-mockups/` (guide variant 3, "TiviMate-like").

## What it changes

Only the TV home and Home (`FrostScope`, `utils/frost_look.dart`); off = the screens as before, untouched.
- Behind everything: a soft glow in the palette's colours, or the viewer's Home wallpaper blurred and veiled once
  (`FrostBackdrop`: a 160 px copy, `SettingsBackdrop.blurred` sigma 3.5 + the veil painted in).
- The tabs column / top pill, the groups column, the preview + guide sit on frosted glass panels (`FrostGlass`).
  Over full-screen video or the What's New art the panels are smoked (darker), and the glow isn't drawn at all.
- Focused row / programme / tab: a solid white tile; selected: a lighter glass tile. The guide is flat: square
  blocks, light tint, 2 px apart.
- With **Refined finish** on as well, the focus tiles and guide blocks are "bubbles": glass with an edge light and
  a soft shadow (`FrostKind.bubble*`).
- Cards and posters keep their gold ring; Focus style Quiet keeps its own focus look; OLED black and phones never
  get it.

## How it stays cheap (Homatics, weak Mali GPU)

No live `BackdropFilter` anywhere: over an already blurred backdrop a see-through tint *is* frosted glass.
- Glass images are painted once per kind + radius (+ height for bubbles) at the TV home's first frame
  (`FrostGlass.warm`), never on a remote press.
- Flat kinds (guide blocks, flat focus) are plain rounded rectangles, no image.
- A panel draws its rim from the image (8 patches) and its middle as a plain fill.
- A bubble is 3 slices of a full-height image.
- Shadow margins are cut where the shadow stops showing: at most 4/255 left outside over the panels, 2/255 over
  video (`tool/frost_bubble_margin_test.dart`). They were 28 px all round, more than the bubble itself.

### The bake: backdrop + still panels as one picture (`widgets/frost_bake.dart`)

On the box a frame costs about the pixels it blends. One 1080p layer is ~3.5 ms, and the TextureView compose
costs one more screen. Frost put the panels over the backdrop: a second full-screen layer under the guide. The
bake draws the backdrop and every panel lying still on it into ONE picture (`toImageSync`, 1920x1080 at most),
shown by the background instead of the backdrop. The panels (`FrostGlass(bake: true)` under `FrostBakeScope`)
then draw nothing.
- **When it's made:** 600 ms after the last change (`FrostBake.settle`), and only if every panel is where it was
  at a second look 150 ms later. A remote press moves nothing, so it never makes one. A column slide changes the
  layout signature: the picture is dropped in that frame, the panels draw live through the slide, and the picture
  is made once after it lands.
- **Signature** (`FrostBake.update` in TvHomeScreen's build): screen size, pixel ratio, tab, focus depth, groups
  held open, top pill + slides away, Timeline, Timeline filter, Interface size (compact / large), short screen,
  palette, Refined finish, the profile.
- **The backdrop's own picture:** `FrostBackdrop` reports it (`reportBackdrop`); a new wallpaper or palette drops
  the picture.
- **A panel that moves without notice** (or comes or goes): its paint compares its place and clip with the
  picture's. Any difference = it draws itself, the picture is dropped after that frame, and it's made again.
  Log: `FrostBake: a panel moved or came and went, made again`.
- **Clips:** a passed column is laid out 56 px wide and clipped away (`_collapsible`'s OverflowBox +
  ClipRect). Each panel goes into the picture cut by its parents' clips (`describeApproximatePaintClip` up the
  tree), or it showed as a glass strip over the guide.
- **Not baked:** full video, the What's New art (things move behind the panels there), phones' compact layout.
  The top pill and the full-video now card aren't `bake: true`.
- **Cost of making it:** 0 ms on the UI thread (`toImageSync` queues the drawing). The raster thread draws it
  once, outside any frame. No timer or frame stays scheduled after it (test: 30 s at rest, no frame asked for).
- **Log:** `FrostBake: made, N panels, WxH`, one per slide or look change, none on a press.
- **Tests** (test/frost_theme_test.dart "the backdrop and the still panels as one picture"):
  - made once at rest, panels draw nothing;
  - baked vs live screenshot at tabs / groups / guide: at most 1 level apart (`FrostBake.debugLive`; without the
    clip fix the groups / guide views differ by up to 128 levels);
  - presses bake nothing; a slide is live at once and baked once landed;
  - made again for palette, Refined finish, Interface size, a new wallpaper picture;
  - full video bakes nothing;
  - nothing scheduled once made;
  - a panel moved without notice is drawn live and baked again.

## Measurements

Box = owner's Homatics, El Capitain's run.sh, Android p90 per D-pad step (`dumpsys gfxinfo`), frost-perf data in
`C:/Users/aarse/perf-frost/`.

| Build | Guide off / Frost / Frost + Refined | Notes |
|---|---|---|
| 1301 (before Frost) | 10 | baseline, `baseline2-1301/table.md` |
| 1305 (same build, 3 passes) | 11 / 13 / 18 (janky 1.4 / 2.8 / 12.7 %) | hold menu 40 / 48 / 44 |
| 1306 with the bake | 8 / 13 / 15 (janky 1.4 / 1.3 / 1.6 %) | groups 6 / 7 / 7, hold menu 40 / 44 / 42, idle guide 1-2 frames / 12 s, idle Home 221-226 / 60 s (with claude/slide-fade), 6 bakes a pass, none during presses or idle, none "made again", no CLIENT layer |
| 1306, same build without the bake | - / 17 / 20 (27.6 % janky) | `VESPER_NO_BAKE` measurement build (the define is gone from the code) |

Emulator (AVD, software GPU: pays per blended pixel), guide part with the preview playing, bake / no bake:
- warm pass: 54 / 52 frames (0.9 a press both), raster mean 5.8 / 7.6 ms;
- first pass: p90 8.8 / 16.4, frames over 16 ms 0 / 12.

## Left

- The hold menu's own raster with Frost: Flutter p90 23-26 ms vs 19 without (box, 1305 / 1306). The page under it
  keeps its bake (the menu moves nothing), so what's left is the menu's glass and dim over the smoked panels. Not
  a blocker.
- No docs/remote.html row for the Frost theme yet.

## Tools

- `tool/frost_raster_bench_test.dart`: CPU raster per frame of the TV home's layers (a proxy: overstates image
  draws).
- `tool/frost_bubble_margin_test.dart`: how far each kind's shadow reaches per side.
- `tool/frost_bubble_scene_test.dart`: a fixed bubble scene as a PNG (`--dart-define=OUT=<file>`): a look diff
  that doesn't move with the clock.
- `tool/frost_tv_screens_test.dart`: TV home screens as PNGs (`OUT=<existing folder>`; the guide follows the clock,
  so two runs never diff clean).
