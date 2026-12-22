# Porting and behavior reference

This reference covers differences from the recovered Delphi source and
original behavior that the port preserves for compatibility.

## Compiler and Delphi semantics

- **Compiler settings.** `source/GameOptions.inc` centralizes wrapping arithmetic,
  short-circuit Boolean evaluation and maximum field alignment, plus the FPC fork's
  `LEGACYPC24`, `DELPHIORDER` and `DELPHIINTEGER32` directives. These preserve
  arithmetic boundaries and expression scheduling. `PC24COMPACT` shares rounding
  helpers across call sites without changing where arithmetic rounds.
  The build configuration selects the optimization level.
- **Floating-point environment.** `source/GR_Main.pas` and `source/game/ThreadCalc.pas`
  use FPC's `Math` unit to select masked exceptions, nearest rounding and 24-bit x87
  precision. CPUs without selectable precision retain their native mode. SDL startup in
  `platform/GameWindow.pas` masks exceptions before native drivers initialize.
- **Portable low-level operations.** Pascal replaces x86 assembly for memory access,
  CRC, UTF-16 comparison, buffer reads, script arrays and geometry. Fixed-width values,
  comparison results, float bit casts and signed seed arithmetic remain explicit. Start
  with `source/core/EC_Mem.pas`, `source/core/EC_Str.pas`, `source/core/CrcUnit.pas` and
  `source/core/aMyFunction.pas`.
- **Loop counters.** Searches explicitly reproduce Delphi Win32's exhausted `for`
  counters, matching indices on `Break`, and relevant skipped-loop values. This affects
  collision searches, script selection/filtering, weighted choices and text scans;
  representative code is in `source/script/aScriptFun.pas`, `source/game/aConst.pas` and
  `source/core/EC_Str.pas`. Do not simplify these back to loops whose final counter is
  compiler-dependent.
- **Shared strings.** `UpperCaseWideString` and `LowerCaseWideString` in
  `source/core/EC_Str.pas`, and `TVarEC.PackAnsiString` in
  `source/script/EC_Expression.pas`, detach `WideString` storage before raw writes. This
  preserves callers' strings and read-only literals while retaining the game's case
  table and script packing format.
- **Bézier precision.** `TSPath.ResampleBezierRange` in `source/core/aPath.pas` uses
  `source/core/aBezierPC24.pas` to keep a 24-bit significand with a separately scaled
  exponent. This avoids underflow on long paths where `Extended` is Double-sized, while
  preserving forward accumulation, intermediate rounding, heading unwrapping, sample
  timing and the final endpoint.

## Pointer widths, memory layouts and native interfaces

- **Script values.** `source/script/EC_Expression.pas` and
  `source/script/aScriptFun.pas` carry full object addresses through cells, references,
  assignments, comparisons, decimal strings and cross-script calls. Scalar integer/DWORD
  arithmetic and serialized scalar fields remain 32-bit, including overflow and masked
  shifts. Float-valued shifts use `ScriptShiftInt64` for Delphi's separate 64-bit helper
  count rules.
- **In-memory handles.** Dialog/timer payloads, film object handles, GAI cache entries
  and heap handles use native pointer widths. Film command overlays are sized for
  their pointer fields while the serialized film layout stays unchanged. See
  `source/ui/GI_MessageLoop.pas`, `source/scene/aEFilm.pas` and
  `source/resources/EC_CacheGAI.pas`. The current player and the galaxy retained
  during a planetary battle use typed references in `source/game/aPlayer.pas`
  and `source/game/aSaveLoad.pas`.
- **Fields instead of Win32 offsets.** Equipment and score access uses named fields;
  storage allocations use actual record sizes. `TGalaxy.XorProtectedState` in
  `source/game/aGalaxy.pas` preserves complete encoded pointers and excludes pointer
  fields using their real addresses and sizes.
- **Internal table alignment.** `TEconomyInfo`, `TGoodsInfo` and `TOwnerInfo` in
  `source/game/aConst.pas` use ordinary records so static string pointers are naturally
  aligned for Darwin chained fixups. These tables are accessed through fields, not
  serialized as raw records; packing is retained where an external layout requires it.
- **C ABI declarations.** OKGF clipping rectangles in `source/GR_Main.pas` and SDL
  message-box data in `platform/SDL2.pas` use `constref` for C pointer arguments.
  `OKGR_Planet2_TemplDel` is a procedure; its game-facing wrapper returns zero. Wasm
  uses the static C import namespace for OKGF.

## Platform runtime and media

- **Startup.** `source/Rangers.dpr` initializes thread and Unicode managers before game
  units. Android builds a shared library exporting `AndroidGameMain` as `sr_fpc_main`,
  called after SDL establishes application paths. Android/WASI use FPC's Unicode
  manager; their builds omit the desktop resource section.
- **OS services.** `platform/GameWindow.pas` and `platform/GameInput.pas` replace
  VCL/Win32 windowing and input with SDL2, preserving game message/key values. Clipboard
  and document opening also use SDL. `platform/GameSystem.pas` provides user paths,
  timestamps and OS-based CPU/memory queries; `platform/GameHeap.pas` uses FPC
  allocation while retaining private heaps' bulk destruction.
- **Graphics and sound interfaces.** `platform/GameGraphics.pas` keeps CPU pixel
  access and pixel placement in Pascal. The shared renderer in `native/gpu`
  batches adjacent sprites in draw order and applies gamma during presentation.
  SDL2 handles fallback drawing, PCM streaming and position notifications.
- **Planetary battles.** `source/game/Robot.pas` calls MatrixGame directly.
  Government and Terron missions suspend the galaxy until the result and
  statistics return. Scripted battles keep the requesting script alive.
  SDL-only builds skip battles and count campaign requests as victories.
- **Media codecs.** `source/audio/VorbisFile.pas` uses FPC's native ABI declarations.
  `TGraphBufGR.SaveJpeg` in `source/graphics/GR_GraphBuf.pas` uses FPC's image package.
  `platform/GameAVI.pas` reads AVI video streams from `.vdo` files and calls the
  Xvid decoder built into `sr_gpu`. Ship and station videos use the AVI frame
  rate and frame count, so shorter clips finish promptly and longer clips play
  past the original 30- and 138-second limits.

## Files, packages and saved state

- **Filesystem boundaries.** `source/resources/EC_File.pas` and
  `source/resources/EC_HsFile.pas` use FPC file I/O and convert separators at the
  filesystem boundary, keeping package lookup keys separate. `NativeGamePath` in
  `platform/GameSystem.pas` resolves case differences on Unix, including loose resources
  and existing output directories. Filename comparison preserves punctuation even
  with Android's Unicode collation, and search masks retain their wildcards. Exact
  paths win; ordinal spelling breaks ties when case correction is ambiguous.
  `ResolveGameRelativePath` uses the same matching rule to recover relative game
  keys below a known root without re-enumerating its ancestors. BMP/PNG paths
  retain Unicode names until passed to OKGF.
- **Profiles and discovery.** User paths preserve UTF-8 names and ignore relative
  `XDG_DATA_HOME`; a failed resource-directory change is reported. Saves consistently
  use `Save`, including temporary output. Languages, mod resources, saves and robot maps
  retain case-insensitive matching. Mod discovery and metadata loading in
  `source/resources/aModsInfo.pas` use explicit paths without changing the
  working directory; metadata includes retain their mod directory as their lookup
  root. Saved mod selections match folder names without case sensitivity, retain
  their order and selected state after reload, and ignore repeated entries. The
  original case-sensitive folder order (including equal-priority load order) is
  preserved. Physical folders differing only in case remain separate; saved
  selections use the same path resolution as resource loading.
- **Package layout and access.** `source/resources/EC_HsFile.pas` keeps
  `DiskPackEntrySize` at 158 bytes while allowing native pointers in memory. Read-only
  packages are supported; WASI uses its descriptor-close API. Per-entry next-block
  offsets avoid rescanning compressed chains during sequential reads; random/interleaved
  access still seeks correctly. Failed seeks and incomplete block headers return a read
  failure. A single mount list preserves loose-file and package priority. Open handles
  still encode the mount index and a four-bit slot. A truncated root offset now fails
  at open. Package and save formats are unchanged.
- **Compression.** Pascal zlib preserves compatibility with original saves and
  packages. Level 4 compression makes saving faster with slightly larger files.
- **Language settings.** `source/screens/fCfgSettings.pas` falls back to a language code
  when its install file or display name is missing or blank. An empty language list
  preserves the selected language; temporary configurations are released on errors.

## Drawing, presentation and desktop input

- **Profile defaults and Auto.** New desktop and Android profiles match the
  High preset's visual effects while keeping automatic resolution, 100% music
  volume and the retail limit of 7 turn replays. Build 2.1.1880 shortened
  replay history to reduce save size. Selecting High or Auto sets the limit
  to 30. Existing profiles keep their settings.
  Auto now selects High without measuring CPU speed. New profiles start
  `Wind`, `SpaceImage` and `Comet` at 2, the values the old Auto selected on
  fast PCs. Retail shipped all three at 1. Match `SpaceImage` when comparing
  gameplay across profiles because denser backgrounds consume more draws
  from the game's shared random number generator.
- **Faster loading.** Skips artificial progress-bar delays and loading-screen
  shutters. Enabled by default; can be disabled in game settings.
- **Software raster operations.** `source/graphics/GR_GraphBuf.pas`,
  `source/graphics/GR_gi.pas` and `source/resources/EC_CacheFont.pas` replace assembly
  while retaining lookup-table rounding, forward overlapping copies, RGB565/RGB555
  blending and saturated alpha addition. Empty pixel loops no longer wrap into buffer
  overruns; the original line-drawing register corruption is not reproduced. Saved-pixel
  restoration is also Pascal.
  UI and film colors use fixed RGB565 conversions with the original rounding
  and film byte layout. Background shading and grayscale use the 32-bit capture.
- **Presentation coordinates.** `GameWindow.TGamePresentation` shares the viewport
  between drawing and input, including high-DPI output and alternate viewports. Windowed
  mode remains available at desktop-sized or larger resolutions, and `OpenGameWindow`
  presents a cleared frame so Wayland can map the surface. Runtime reinitialization
  refreshes the detected display mode; canvas settings show the resolved dimensions for
  Auto resolution.
- **Desktop resolution and window sizing.** Resolution selects the logical game
  canvas. The renderer scales it to the window's backing pixels. Desktop choices
  and Auto use the current monitor's screen coordinates and usable client area.
  Oversized saved layouts are resolved before building controls and render buffers,
  and saved window positions are kept on screen. Retina density does not halve
  the window or double the game layout.
- **Frame pacing and device resets.** `source/ui/GI_MessageLoop.pas` lets
  vsync or browser callbacks pace presentation without the extra legacy delays and
  measures FPS from submitted frames. `platform/GameGraphics.pas` recreates textures
  after device loss, redraws discarded render targets and observes resets before reusing
  handles.
- **Scaling and captures.** Texture-filter changes preserve queued draws; clipping
  follows pixel-center coverage, rotated sprites retain smooth filtering, and text
  edges/small tiles avoid dark padding seams. Tall images use the correct tile-column
  stride. Cached backgrounds use Pascal bilinear resampling, avoiding SDL calls on
  workers; unchanged captures avoid writable pixel locks. See
  `source/graphics/GI_GraphBuf.pas` and `source/graphics/GR_GraphBuf.pas`.
- **Cursor and scrolling.** `source/ui/GI_Cursor.pas` updates artwork and hotspot
  together, padding images for outlying hotspots. Changing artwork preserves
  visibility. Hidden cursors stop animating. The campaign and planetary battles
  share SDL cursor refresh on pointer re-entry and focus return. On macOS, Cmd-Tab
  can replace SDL's transparent cursor image. `platform/GameCocoaCursor.pas` keeps
  the system pointer hidden while the focused game window draws its own cursor.
  The star map, arcade map and film viewer use `GetScrollMousePoint` to limit
  mouse-edge scrolling to the focused window, including its letterbox bars.
  Keyboard scrolling remains independent. Android uses touch panning.
- **Text wrapping.** `TCFontEC.WrapTaggedTextIntoLines` in
  `source/resources/EC_CacheFont.pas` explicitly advances the scan, including past
  oversized glyphs/tags, preventing stalled or unbounded wrapping.

## Worker lifetime and error reporting

- **Modded new-game startup.** Galaxy generation starts when
  `source/screens/fIntroduction.pas` opens, after the settings screen's closing
  scripts finish. Starting earlier lets `TGalaxy.Create` rebuild
  `SharedScriptVariables` while those scripts still use it.
- **Common worker contract.** `source/core/EC_Thread.pas` uses FPC threads and
  `platform/GameEvents.pas` uses SDL conditions for multi-event waits.
  Windows now inherits the host's CPU affinity. The former `MultiThread` option
  controlled process affinity. `GetGameOptions('MultiThread')` always returns
  the string `'False'`, even with an older config. `BeginCalcNextTurn` still controls
  overlap between turn calculation and movement playback.
  `TThreadEC.CheckFailure` transfers failures with worker backtraces before completion
  is accepted. Cache completion events and entries remain alive while callers wait.
- **Calculation and saves.** `source/game/ThreadCalc.pas` reports generation/simulation
  failures with stage and seed context on the main thread, cancels dependent work and
  exits instead of using a partially updated galaxy. `FinalizeSaveWriter` in
  `source/game/aSaveLoad.pas` drains queued saves, releases locks and reports pending
  failures; fatal cleanup logs secondary save errors without replacing the original
  failure.
- **Audio and resources.** `platform/GameAudio.pas` opens an SDL stereo float32
  stream at 44.1 kHz and validates each source format before allocating its buffer.
  It reports mixer failures on the main thread and joins the mixer before closing
  its device. Only the two streaming music buffers allocate playback events.
  `source/audio/GR_Music.pas` retains them across tracks and signals completion
  on decoder failure.
  Ether, music and file locks are released on exceptions; failed GAI loaders are joined
  before freeing images.
- **Script shutdown.** `StopScriptRequestThread` in `source/script/aScript.pas` cancels
  and joins requests before UI/calculation teardown. Calculation and script-dialog waits
  observe cancellation. The engine frees its worker, and `source/core/EC_Ether.pas`
  frees ether entries and their lock.
- **Exception context.** `GR_WinMessage` in `source/GR_Main.pas` and handlers in
  `source/ui/GI_MessageLoop.pas` add message, transition or drawing context while
  re-raising the original exception, preserving its class, address and backtrace.
- **Diagnostics.** `platform/GameDiagnostics.pas` rotates logs at 4 MiB and
  keeps three backups. Logs include build and renderer details, saves, loads,
  screen changes and script `SFT` output. Errors include script call history
  and the original stack, even for workers and callbacks.

## Mobile layout and interaction

The **Mobile UI** setting changes the layout independently of touch input.
**Automatic** enables it on Android and iOS, and on Switch in handheld mode.
The HUD and radar scale independently of the camera zoom.

- **Touch controls.** Tap to inspect equipment, destinations or floating cargo.
  Tap again to act. Drag inside a long tooltip to scroll its contents.
  Hold a quantity button to repeat the action.
- **Arcade.** Use the directional controls and fire weapon groups at the same time.
- **Planetary battles.** Drag to pan. Tap a friendly unit or building to select
  it, double-tap a robot for nearby robots, or hold and drag to select a group.
  With robots selected, tap to move, attack or capture. Pinch to zoom, twist to
  rotate, slide two fingers vertically to tilt or tap with two fingers to reset
  the view. Drag the minimap to look around or hold to send a group. In direct
  control, steer with your left thumb and hold elsewhere to aim and fire.
- **Text.** Mobile dialogue defaults to the second-largest text size and
  quests to the largest. Saved font choices take precedence.

| Area | Layout changes | Source files |
| --- | --- | --- |
| Menus and dialogs | Larger controls and fitted confirmation panels | `GI_SettingsLayout.pas`, `fMainForm.pas`, `fGameMenu.pas`, `fCount1.pas` |
| Inventory and shops | Paged items, separate ship services and storage | `fPanelMain.pas`, `GI_ShipLayout.pas`, `fShip2.pas`, `fEquipmentShop.pas` |
| Dialogue and space | Dialogue above the HUD, larger scanner panels and action markers | `GI_DialogueLayout.pas`, `fScaner.pas`, `fStarMap.pas`, `GI_Inspection.pas` |
| Text quests | Scrollable choices, compact toolbar and optional enlarged statistics | `TextQuestInterface.pas`, `TextFieldClass.pas`, `QuestArtwork.pas` |
| Arcade | Larger controls and results independent of the battle view | `ab_MainForm.pas`, `ArcadeControls.java` |

## Turn calculation

- **Ship bonuses.** `TShip.GetTotalStatBonus` in `source/game/aShip.pas` skips
  equipment that cannot contribute a bonus when the technology check is trivial.
  Each query reads the current loadout. The hull still counts with its equipped
  flag clear, and tranclucators can still use their owner's technology knowledge.
- **NPC equipment.** Daily inventory selection already refreshes ship stats.
  NPCs with no artefacts usually skip the second refresh. The original checks
  still run when the artefact pass can inspect unusable weapons or an extra
  hull can affect slot counts. Dominators score loose equipment once. Evaluating
  an equipped weapon can trigger scripts, so both evaluations remain.
- **Weapon selection.** During one search for a loose weapon, the ship reuses
  the leading score until a better or protected weapon replaces it. Each slot
  gets a fresh search. Chaotic random retains both evaluations per comparison
  because some ship types draw from the shared random stream.
- **Game scripts.** Repeated actions resolve names in one pass through the
  code and its nested declarations. Local names take priority over parent
  and shared names. Built-ins still shadow shared names on the call that
  links them. A miss keeps each slot's previous binding. The table expires before
  execution so a nested action can supply a different parent.
  In `source/script/EC_Expression.pas`, `LinkAll` skips empty scopes and
  `CopyFromFast` stops looking for a jump destination once it finds the matching
  instruction. Jumps outside the copied function keep their original targets.
- **Missiles.** `source/game/aMissile.pas` skips irrelevant collision scans while
  preserving target order and random draws. The overshoot delay uses the global
  random stream even with chaotic random disabled. Matching galaxy and ship
  seeds alone therefore cannot guarantee identical trajectories.

## Preserved gameplay quirks and targeted corrections

- **Scripts.** Script planet-list sorts release their score cells,
  dialog-rule cleanup finalizes managed strings, and Ether calls reject unsupported
  objects and missing custom text. Script integer parsing uses digit arithmetic with
  the same accepted inputs and wrapping behavior.
- **Custom weapon levels.** `SF_CreateCustomWeapon` explicitly keeps the low seven bits
  of the script level, matching the original executable. This avoids depending on Delphi's
  optimized subrange conversion; it is not a clamp to the usual eight equipment levels.
- **Planet surface loot.** When moving duplicate items, `source/game/aPlanet.pas`
  clears only the search's visited cells. Occupied cells stay reserved. This
  matches the November 2026 Universe build. The original code writes eight bytes
  past the array, so other Delphi builds can place loot differently depending
  on stack layout.
- **Native correctness fixes.** Captain portraits retain native zero initialization
  and player exclusion. Government portraits keep the original selection when
  multiple candidates exist and fall back to the first written face (or zero)
  for incomplete configurations. Satellite markers wrap exact trajectory endpoints.
  Empty planet filters accept all planets, and named state changes reject empty
  state lists. See `aPlanet.pas`, `aShip.pas`, `fPlanetNO.pas` and `aScriptFun.pas`.
- **Undefined UI and arcade values.** Buttons without normal artwork start sizing at
  zero. Unsupported CenterFill visual-center queries return zero before allocating or
  changing bounds, matching the drawing path's lack of CenterFill support. Arcade
  reflection no longer passes an always-zero heading output that was unwritten with no
  stop lines; ordinary bearing wrapping remains.
- **Shop quotas.** `LegacyPlanetShopQuota` in `source/game/aPlanet.pas` replaces reads
  past the race table with explicit next-race/station accesses. All weapon subtypes
  share one stock bucket.
- **Planet treasure hints.** The Analyzer uses each weapon's configured average
  size in `source/game/aPlanet.pas`. For custom weapons, the original game reads
  past the standard weapon table and uses a string address, so the same loot
  can receive different ratings across launches. The loot itself is unchanged.
- **Arcade exit shuffle.** `TfAB.ABSpaceBuild` in `source/arcade/ab_MainForm.pas`
  retains the zero-filled portal-count field and ten RNG calls per node. A declared
  `Exits[-1]` slot models the original stack overlap, initialized from map-center Y and
  carried between nodes, without an out-of-bounds access.
- **Loop-dependent outcomes.** `TPlanet.TriggerGovernmentRevolution` keeps the rolled
  government separate from a forced selection: an exhausted byte counter chooses no
  goods event. Quest fallback retains its exhausted-scan result, and
  `TNormalShip.CollectLiberationRewards` keeps a zero counter when both text scans are
  empty. See `source/game/aPlanet.pas`, `source/quests/LocationClass.pas` and
  `source/game/aNormalShip.pas`.
- **Object lifetime and ownership.** Arcade actions guard a destroyed player ship while
  retaining pause/exit/victory shortcuts; hovered space is cleared before destruction.
  See `source/arcade/ab_MainForm.pas` and `source/arcade/ab_Space.pas`.
  Missile-owner/tranclucator and point-defense comparisons in `source/game/aGalaxy.pas`
  preserve full pointers. Quest expressions release intermediate values after
  evaluation and keep the original right-to-left operand order. Settings reloads
  release the editable save and new-game configuration trees.
- **Local achievements.** All 82 definitions retain their progress and unlock
  rules. Notifications keep text and icons together, detach even if drawing fails
  and release their controls before the screens that own their message loops.

## Removed and restricted legacy code

- The port omits decompiler padding, unreachable code, unused Win32 helpers
  and compiler-specific scaffolding. It preserves RNG call order, floating-point
  rounding, observable getter calls, callback signatures and save layouts.
- Player state checks run without the artificial one-millisecond delays. Checks
  that rolled for a delay still consume the same random draw on the same branch.
  Planet and station shops retain their own offer filters and draw with replacement
  up to eleven times from the candidates in template order.
- Original process-module/DLL inspection, Toolhelp/whitelist code, the disabled
  FGInt/RSA integrity snapshot and Steam leaderboard hooks were removed.
  `TGalaxy.ComputeIntegrityChecksum` in `source/game/aGalaxy.pas` still returns zero.
  Active protected state, resource CRC checks/snapshot refresh, the daily shared RNG
  draw, save layouts, local scores and score-file export remain.
- New campaigns write zero in the legacy machine identifier field. Loading a
  save that contains a value preserves it. New Android profiles omit
  `SkipGiper`, `SimpleCalc` and `Debug`. The engine ignores these preferences.
  Scripts can still read their configured values through `GetGameOptions`,
  which returns an empty string for missing keys.
- External script DLLs are not loaded: FPC objects do not share the original game's
  layout and VMT ABI, including on Win32. See `platform/GameScriptLibrary.pas`.
  The unused Steam wrapper and callback worker were removed; achievements remain
  local.

## Optional native mods

- **Utility Functions Pack.** The original mod's script functions work across
  platforms through `source/mods/UtilityFunctionsPack.pas`, retaining saved import
  names. Older packs can import `Exponent` and `GetGalaxyGenerationSeed`.
  Universe Redux adds nine functions for planet text quests, quest targets,
  star events, planetary battles and ship kills. Shared functions retain standard
  UFP behavior. In particular, `SetPlanetOrbitProbe` rejects occupied orbits
  even though Redux allows them. As in UFP 2.2.2, `OpenExternalLink` preserves
  Unicode in URLs and local paths. The port also preserves Unicode when copying
  text to the clipboard. The mod's configuration and scripts are still required.
- **AutoSearch.** `source/mods/AutoSearch.pas` provides the original mod's equipment
  search across platforms, preserving filter behavior and result order. Its
  configuration and script resources are still required.
- **FemAgent.** EvoFemRangers can identify female agents and customize their
  dialogue, career names and greetings.
- **Mod selection.** The merged `ScriptLibs` configuration determines which
  compiled libraries scripts can use. Keep the corresponding mod scripts and
  data installed. Starting or loading another galaxy clears per-game hooks.
  Disabled or unknown imports report an unavailable library.
- **Build switches.** All three integrations are included by default. To omit
  one, uncomment its switch in `source/mods/NativeMods.inc` or pass it with
  FPC's `-d` option. The switches are `DISABLE_UTILITY_FUNCTIONS_PACK`,
  `DISABLE_AUTOSEARCH` and `DISABLE_FEM_AGENT`.
