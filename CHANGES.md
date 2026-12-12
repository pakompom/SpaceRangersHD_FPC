# Porting and behavior reference

Key differences from the recovered Delphi source, compatibility behavior retained by the
port, and the source files that implement them.

The October source sync removes redundant casts and includes semantic enums, typed tables
and object references, equipment-cache records, script properties and compiler error
results. The port retains its captain-health enum, stronger galaxy/weapon parameters,
pointer-sized handles, signed display geometry and explicit loop outcomes. Binary-matching
declaration order, opaque property aliases and compiler-specific control-flow scaffolding
are omitted.

## Compiler and Delphi semantics

- **Compiler settings.** `source/GameOptions.inc` centralizes wrapping arithmetic,
  short-circuit Boolean evaluation and maximum field alignment, plus the FPC fork's
  `LEGACYPC24`, `DELPHIORDER` and `DELPHIINTEGER32` directives. These preserve
  arithmetic boundaries and expression scheduling; optimization levels come from the
  build configuration.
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
- **In-memory handles.** Dialog/timer payloads, film object handles, GAI cache entries,
  heap handles and the planetary-battle snapshot token use native pointer widths. Film
  command overlays are sized for their pointer fields while the serialized film layout
  stays unchanged. See `source/ui/GI_MessageLoop.pas`, `source/scene/aEFilm.pas`,
  `source/resources/EC_CacheGAI.pas` and `MemorySnapshotGalaxyToken` in
  `source/game/aSaveLoad.pas`.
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
- **Graphics and sound interfaces.** `platform/GameGraphics.pas` and
  `platform/GameAudio.pas` back the existing interfaces with SDL2, including CPU pixel
  access, render targets, gamma ramps, PCM streaming and position notifications.
- **Media codecs.** `source/audio/VorbisFile.pas` uses FPC's native ABI declarations.
  `TGraphBufGR.SaveJpeg` in `source/graphics/GR_GraphBuf.pas` uses FPC's image package.
  `platform/GameAVI.pas` reads AVI chunks in Pascal and uses native Xvid decoding,
  replacing Video for Windows.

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
  failure. This cache does not alter package or save formats.
- **Compression.** Pascal zlib preserves compatibility with original saves and
  packages. Level 4 compression makes saving faster with slightly larger files.
- **Language settings.** `source/screens/fCfgSettings.pas` falls back to a language code
  when its install file or display name is missing or blank. An empty language list
  preserves the selected language; temporary configurations are released on errors.

## Drawing, presentation and desktop input

- **Faster loading.** Skips artificial progress-bar delays and loading-screen
  shutters. Enabled by default; can be disabled in game settings.
- **Software raster operations.** `source/graphics/GR_GraphBuf.pas`,
  `source/graphics/GR_gi.pas` and `source/resources/EC_CacheFont.pas` replace assembly
  while retaining lookup-table rounding, forward overlapping copies, RGB565/RGB555
  blending and saturated alpha addition. Empty pixel loops no longer wrap into buffer
  overruns; the original line-drawing register corruption is not reproduced. Saved-pixel
  restoration is also Pascal.
- **Presentation coordinates.** `GameWindow.TGamePresentation` shares the viewport
  between drawing and input, including high-DPI output and alternate viewports. Windowed
  mode remains available at desktop-sized or larger resolutions, and `OpenGameWindow`
  presents a cleared frame so Wayland can map the surface. Runtime reinitialization
  refreshes the detected display mode; canvas settings show the resolved dimensions for
  Auto resolution.
- **Desktop resolution and window sizing.** Resolution selects the logical game
  canvas; SDL scales that canvas to the window's backing pixels. Desktop choices
  and Auto use the current monitor's screen coordinates and usable client area.
  Oversized saved layouts are resolved before building controls and render buffers,
  and saved window positions are kept on screen. Retina density does not halve
  the window or double the game layout.
- **Frame pacing and device resets.** `source/ui/GI_MessageLoop.pas` lets SDL
  vsync/browser callbacks pace presentation without the extra legacy delays, and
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
  together, padding images for outlying hotspots. Cursors refresh on re-entry/focus
  return, with `platform/GameCocoaCursor.pas` handling macOS visibility.
  `GamePointerAllowsEdgeScroll` gates edge scrolling by focus and pointer location,
  preserving keyboard scrolling, sensitivity and letterbox edges while disabling
  mouse-edge scrolling on Android.
- **Text wrapping.** `TCFontEC.WrapTaggedTextIntoLines` in
  `source/resources/EC_CacheFont.pas` explicitly advances the scan, including past
  oversized glyphs/tags, preventing stalled or unbounded wrapping.

## Worker lifetime and error reporting

- **Modded new-game startup.** `source/screens/fGameSettings2.pas` prepares generation
  but starts the worker only when `source/screens/fIntroduction.pas` opens, after the
  settings screen's deferred button and closing scripts finish. The recovered Delphi
  source starts it inside the button callback, allowing `TGalaxy.Create` to rebuild
  `SharedScriptVariables` while those scripts link variables such as `UICheckElement`.
  Deferring the start removes that race and the resulting access violation.
- **Common worker contract.** `source/core/EC_Thread.pas` uses FPC threads and
  `platform/GameEvents.pas` uses SDL conditions for multi-event waits.
  `TThreadEC.CheckFailure` transfers failures with worker backtraces before completion
  is accepted. Cache completion events and entries remain alive while callers wait.
- **Calculation and saves.** `source/game/ThreadCalc.pas` reports generation/simulation
  failures with stage and seed context on the main thread, cancels dependent work and
  exits instead of using a partially updated galaxy. `FinalizeSaveWriter` in
  `source/game/aSaveLoad.pas` drains queued saves, releases locks and reports pending
  failures; fatal cleanup logs secondary save errors without replacing the original
  failure.
- **Audio and resources.** `platform/GameAudio.pas` reports mixer failures on the main
  thread and joins the mixer before closing its device. `source/audio/GR_Music.pas`
  retains playback events across tracks and signals completion on decoder failure.
  Ether, music and file locks are released on exceptions; failed GAI loaders are joined
  before freeing images.
- **Script shutdown.** `StopScriptRequestThread` in `source/script/aScript.pas` cancels
  and joins requests before UI/calculation teardown. Calculation and script-dialog waits
  observe cancellation. The engine frees its worker, and `source/core/EC_Ether.pas`
  frees ether entries and their lock.
- **Exception context.** `GR_WinMessage` in `source/GR_Main.pas` and handlers in
  `source/ui/GI_MessageLoop.pas` add message, transition or drawing context while
  re-raising the original exception, preserving its class, address and backtrace.
- **Unified diagnostics.** `platform/GameDiagnostics.pas` writes session records
  with severity levels, 4 MiB rotation and three backups. Logs include build and
  renderer details, completed save/load operations, screen changes and script
  `SFT` output. Exception reports preserve original stacks across workers and
  callbacks, with script call history on failure. The final record reports elapsed
  time, exit code and warning/error counts. Desktop launches detect interrupted
  sessions. Routine layout, rescaling and script progress use debug level.

## Mobile layout and interaction

Mobile layouts reuse the original artwork and controls. The **Mobile UI** setting
selects Automatic/Yes/No on every platform; Automatic follows the Android host.
`GameMobileUiEnabled` controls layout independently of `GameWindowIsMobile`, so Android
input, fullscreen behavior and native overlays remain available with either layout.
Applying the setting reloads the interface.

- **Sizing and rebuilds.** `source/ui/GI_LayoutMetrics.pas` and `GetGameMobileUiScale`
  share density-based fitting at the display's pixel resolution. The HUD/radar scale
  separately from the world; camera zoom and optional pinch zoom preserve hit testing
  and anchors. Screen rasters resize at frame boundaries, while safe UI reloads retain
  the game, fit active dialogs and release old screens, including achievements. Captures
  keep display resolution, with separate buffers for nested dialogs.
- **Gesture ownership.** `platform/GameTouch.pas` and `source/ui/GI_MessageLoop.pas`
  distinguish completed taps, dragging, scrolling and camera gestures. Taps activate
  their original control; crossing another answer or button cannot select it. Press
  feedback appears on touch-down, with hold-repeat for quantity/cargo controls. Focus
  loss and modal transitions cancel presses, drags and repeats without release actions.
- **Inspection.** `source/ui/GI_Inspection.pas`, `source/screens/fGalaxy2.pas` and
  `source/screens/fStarMap.pas` let the first tap inspect equipment, destinations or
  floating cargo before a second tap acts. Purchase confirmations and special targeting
  remain intact. Tooltips keep fixed headers/footers and scroll the body;
  `KeepMobileTooltipVisible` and `DeferMobileTooltipLeave` prevent premature dismissal
  while reading.
- **Defaults.** Android profiles start from bundled defaults instead of imported desktop
  preferences. Mobile dialogue starts at the second-largest text size and quests at the
  largest, while saved font choices remain respected.

| Area | Behavior and source entry points |
| --- | --- |
| Menus, settings and dialogs | Larger menus, readable settings rows, integrated slider end buttons and fitted quantity/confirmation panels. `source/ui/GI_SettingsLayout.pas`, `source/screens/fMainForm.pas`, `source/screens/fGameMenu.pas`, `source/screens/fCount1.pas`. |
| HUD, inventory and shops | Independently scaled bottom panel/radar, separate ship services/storage, larger paged cells and aligned hit tests during panel motion. `source/screens/fPanelMain.pas`, `source/ui/GI_ShipLayout.pas`, `source/screens/fShip2.pas`, `source/screens/fEquipmentShop.pas`. |
| Dialogue, scanning and space | Government/station panes fit above the HUD; scanner/probe panels and action markers enlarge without changing world positions or covering inspection targets. `source/ui/GI_DialogueLayout.pas`, `source/screens/fScaner.pas`, `source/screens/fStarMap.pas`. |
| Text quests | Content-sized choices, left-aligned prose, complete fixed-layout statistics/diagrams, optional enlarged statistics, compact toolbar and scrolling. `source/quests/TextQuestInterface.pas`, `source/quests/TextFieldClass.pas`, `source/quests/QuestArtwork.pas`. |
| Arcade | Larger controls/results independent of the battle view, with simultaneous directional steering and weapon-group firing. `TfAB.ApplyMobileSteering` in `source/arcade/ab_MainForm.pas` and `platform/android/java/io/github/pakompom/spacerangershd/ArcadeControls.java`. |

## Preserved gameplay quirks and targeted corrections

- **October prerelease fixes.** Script planet-list sorts release their score cells,
  dialog-rule cleanup finalizes managed strings, and Ether calls reject unsupported
  objects and missing custom text. Script integer parsing uses digit arithmetic with
  the same accepted inputs and wrapping behavior. The original CRC register and script
  library stack fixes are already covered by the port's Pascal CRC and native-call backend.
- **Custom weapon levels.** `SF_CreateCustomWeapon` explicitly keeps the low seven bits
  of the script level, matching the October executable. This avoids depending on Delphi's
  optimized subrange conversion; it is not a clamp to the usual eight equipment levels.
- **Native correctness fixes.** Surface-loot clearing stays within its arrays while
  explicitly retaining the original eight occupancy resets that affect duplicate
  placement. Captain portraits retain native zero initialization and player exclusion;
  government portraits keep the original selection when multiple candidates exist and
  fall back to the first written face (or zero) for incomplete configurations. Satellite
  markers wrap exact trajectory endpoints. Empty planet filters accept all planets, and named
  state changes reject empty state lists. See `aPlanet.pas`, `aShip.pas`, `fPlanetNO.pas`
  and `aScriptFun.pas`.
- **Undefined UI and arcade values.** Buttons without normal artwork start sizing at
  zero. Unsupported CenterFill visual-center queries return zero before allocating or
  changing bounds, matching the drawing path's lack of CenterFill support. Arcade
  reflection no longer passes an always-zero heading output that was unwritten with no
  stop lines; ordinary bearing wrapping remains. Unreferenced native stack placeholders
  in the touched routines were removed.
- **Shop quotas.** `LegacyPlanetShopQuota` in `source/game/aPlanet.pas` replaces reads
  past the race table with explicit next-race/station accesses. All weapon subtypes
  share one stock bucket, following the October prerelease correction.
- **Address-dependent item size.** `GetAverageItemSize` in `source/game/aConst.pas`
  explicitly takes the cached food trade-name pointer's low 32 bits as a signed value
  for custom weapons. Treasure hints in `source/game/aPlanet.pas` retain 32-bit
  multiplication overflow. This historical quirk still depends on allocation addresses.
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
  preserve full pointers.

## Removed and restricted legacy code

- Decompiler frame padding, unreferenced locals and strings, dead counters and
  unreachable statements were removed. Integer expressions used only for byte
  matching were simplified. RNG calls and their order, floating-point rounding
  operations, observable getter calls, callback signatures and saved layouts remain.
- Empty placeholder units, unused registry/Direct3D helpers, the inactive Delphi
  exception hook and VFW import were removed. Redundant nonvirtual hooks and dead
  statements were trimmed while retaining required overrides and RNG calls.
- Original process-module/DLL inspection, Toolhelp/whitelist code, the disabled
  FGInt/RSA integrity snapshot and Steam leaderboard hooks were removed.
  `TGalaxy.ComputeIntegrityChecksum` in `source/game/aGalaxy.pas` still returns zero.
  Active protected state, resource CRC checks/snapshot refresh, the daily shared RNG
  draw, save layouts, local scores and score-file export remain.
- External script DLLs are not loaded: FPC objects do not share the original game's
  layout and VMT ABI, including on Win32. See `platform/GameScriptLibrary.pas`.
  The unused Steam wrapper and callback worker were removed; achievements remain
  local. The original robot-engine DLL is never loaded on any target. Its callbacks,
  settings and battle integration code remain for a future compatible engine; see
  `source/game/Robot.pas`.

## Optional native mods

- **Utility Functions Pack.** The original mod's script functions work across
  platforms through `source/mods/UtilityFunctionsPack.pas`, retaining DLL behavior
  and saved import names. String results preserve Unicode beyond the original
  game's ANSI codepage. Its configuration and script resources are still required.
- **AutoSearch.** `source/mods/AutoSearch.pas` provides the original mod's equipment
  search across platforms, preserving filter behavior and result order. Its
  configuration and script resources are still required.
- **Mercs Renovation and Rise of the Protectorate.** The port implements
  the Renovation, Ranks and Protectorate script libraries. Protectorate uses
  the November engine's `StarHostileFaction` query to distinguish hostile
  systems from subfactions on the map.
- **FemAgent.** EvoFemRangers can identify female agents and customize their
  dialogue, career names and greetings.
- **Mod selection.** The merged `ScriptLibs` configuration determines which
  compiled libraries scripts can use. Keep the corresponding mod scripts and
  data installed. Starting or loading another galaxy clears per-game hooks.
  Disabled or unknown imports report an unavailable library. The port
  never falls back to loading a Windows DLL.
- **Build switches.** All six integrations are included by default. To omit
  one, uncomment its switch in `source/mods/NativeMods.inc` or pass it with
  FPC's `-d` option. The switches are `DISABLE_UTILITY_FUNCTIONS_PACK`,
  `DISABLE_AUTOSEARCH`, `DISABLE_FEM_AGENT`, `DISABLE_MERCS_RENOVATION`,
  `DISABLE_PROTECTORATE_RANKS` and `DISABLE_PROTECTORATE`.
- **Quest images.** The mod loader accepts flat CacheData files such as
  ZeaQuestEnch's image list alongside the usual packaged format.
