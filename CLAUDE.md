# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

LibShowcase-1.0 is the **"showcase" camera presentation for World of Warcraft: Forever 1.60.1**
(Interface `16001`) addons, written in **Lua 5.1**, as an **embedded LibStub library**. Single
owner (Spotnick). It replaces AltStable's `AltStableCameraPresentation` block (`SheetUI.lua`) and
takes PortalRoulette's `Camera/CameraMode.lua` extras as opt-in options.

Players never install it: each addon embeds a copy under `Libs\LibShowcase-1.0\` through
`.pkgmeta` externals, and LibStub runs the newest copy loaded.

**Status (2026-12-01): `r16` released** (MINOR 16, annotated tag on `b91e340`: opt-in
`keepLiftedScale`, a frame's scale changed while lifted kept at the drop, #81, checked in game by
`r16check`, #83. r15 on `4f33c51`: no camera view
written on a style that follows, the player's camera saved only on Never, castAware casts take the
reset swing, #75. r14 on `6ac0fca`: with castAware
the exit doesn't end on its slot, view 4, which stops following once written, #72; castAware
saves nothing into the player's own view, #66, MINOR 13, never tagged on its own; the login
repair's slot timing documented, #67. r12 on `2638a91`: the exit ends
on the player's own view so the camera follows again, and a once-only login repair, #51;
Skyborne framing, #59, MINOR 11, never tagged on its own. r10 on `1e2d026`: combat lockdown,
countdowns, orbit speed, female framing, combat start, gamepad mode, #42, #40, #39, #38, #21,
#54; MINOR 5 to 9 were never tagged on their own. r4 on `195d714`, opt-in `hideWorldNames`,
#14/#15; r3 on `283914d`; r1 and r2 were never tagged), public at
github.com/Spotnick2/LibShowcase (it must stay **public**: the packager clones externals
anonymously). MIT. Consumers (the `.pkgmeta` pin in their last release, and on `main`, as of
2026-12-01): **AltStable** (`tag: r15`, v1.18.0; to opt into `keepLiftedScale` with AltStable#594),
**PortalRoulette** (`tag: r15`, v1.4.0) and **123** (`tag: r15`, v1.0.0). `docs/DESIGN.md` is the design. Work goes through GitHub issues and pull
requests here.

## Layout

- **No TOC.** Entry point `LibShowcase-1.0.xml`: `LibStub\LibStub.lua`, then `LibShowcase.lua`.
- **`LibShowcase.lua`**: the one runtime file. `MAJOR, MINOR = "LibShowcase-1.0", N`.
- **`Tools\deploy.ps1`**: copies this checkout into `AddOns\<Addon>\Libs\LibShowcase-1.0`
  (preflight: the XML, every file it loads, LICENSE).
  **`Tools\LibShowcaseProbe\`**: the developer probe, a **ForeverProbe module** (`/fp ls`; was
  `/lsprobe`, #26) for the in-game measurements the design still depends on. Each one the owner
  does by hand is a procedure (`/fp steps ls pitch|nudge|combat|prompts|invite|names|rereg|sound|follow|view|tempcvar|savedview|viewfix|r12view|castview|view4|view4clear|r15check|r16check|release|orbitspeed|framing`).
  `Tools\deploy-probe.ps1` deploys ForeverProbe (`..\ForeverProbe`), then this checkout into the
  probe's `Libs\`, then the module. Never shipped. Follow `References\Docs\PROBES.md` and
  ForeverProbe's `docs\GUIDE.md`; after the owner's `/reload`, read `LibShowcaseProbe.lua` and
  `ForeverProbe.lua` (`steps.records`) in SavedVariables yourself.
- **`docs\DESIGN.md`**: the design, the guarantees and the measured facts. **Any behaviour change
  updates it in the same commit.**
- **`tests\`**: see Testing.

## The contract (read before changing anything)

Within `LibShowcase-1.0` **the API only grows**: never remove, rename or change the meaning of a
function, option, default, public table or table key. A breaking change is `LibShowcase-2.0`.

- **`LibShowcase:New(opts)`** (colon; a dot call errors) returns a per-addon **instance**. Options
  are validated (unknown key or wrong type errors). The instance keeps them in `inst.opts`, its own
  table, read at each `Enter` (a consumer may change them between presentations).
- Instance methods, **colon-called**: `Enter(anchor?)`, `Exit(reason?)`, `ForceRestore(reason?)`,
  `IsActive()`, `IsOwner()`, `Acquire()`, `Release()`, `HideGameUI(anchor?)`, `RestoreGameUI()`,
  `IsGameUIHidden()`, `Lift(frame, strata?)`, `Drop(frame)`, `IsLifted(frame)`,
  `LiftPopup(dialog)` ("reveal for a dialog": brings the UI back, returns the dialog untouched),
  `DropPopup(dialog)` (a no-op, kept for API stability).
- Library functions, **dot-called**: `lib.SuppressExperimentalCVarPopup()`,
  `lib.ShoulderOffsetFor(race, zoom, mounted?, sex?)`.
- Public tables, filled in place: `lib.CENTRING_CVARS`, `lib.SHOULDER_FACTORS`,
  `lib.FEMALE_SHOULDER_FACTORS`, `lib.MOUNTED_SHOULDER_FACTORS`, `lib.RACE_IDS`, `lib.WORLD_NAME_CVARS`.
- The keys in a consumer's `db` table: `LibShowcaseCapture` (the camera's crash heal; keeps r3's
  shape, plus `view` since MINOR 12, `presentationViewSlot` with castAware since MINOR 14, and `viewSlot` since MINOR 15, when `savedViewSlot` is set only after a save, on Never), `LibShowcaseNames` (`hideWorldNames`) and
  `LibShowcaseViewRepaired` (the once-only login repair of #51, MINOR 12).
- **One owner.** The camera and the game UI are global, so `lib.state` holds one lease. Every
  mutation (UI hide, lift, camera, GameTooltip) needs it; another instance's calls are refused.

## Blizzard dialogs: never touch them

The library never calls `StaticPopup_Show` and never calls `SetParent`, `SetFrameStrata`,
`HookScript` or anything else on a StaticPopup / StaticPopupSpecial frame. MEASURED 70205: the probe's old `/lsprobe popup` called `StaticPopup_Show("LSPROBE_TEST")` from addon code, then `SC:LiftPopup(dialog)` (`SetParent(nil)`, `SetFrameStrata`, `HookScript("OnHide")` on the dialog frame); the player's later Quit dialog failed with `[ADDON_ACTION_FORBIDDEN] AddOn 'LibShowcaseProbe' tried to call the protected function 'ForceQuit()'` (`StaticPopup_OnClick` -> `OnAccept`). StaticPopup frames are a pool shared with Blizzard's secure code: touching one taints it, and protected buttons (accept a guild invite, Quit, Logout) then fail.
A dialog that appears while a lease holds the UI hidden is noticed by `hooksecurefunc` post-hooks
on `StaticPopup_Show` / `StaticPopupSpecial_Show`; the library brings the UI back through its own
restore (`ShowUI`, not read as Escape), keeps the presentation and the lease, and calls
`onGameUIShown("dialog")`. **Consumers must never call `StaticPopup_Show` for their own prompts:
use their own frames.** `SC:Lift` is for the consumer's own frames, never a Blizzard one.
Nor register a handler that shows one: the experimental-CVar popup is suppressed with
`GameEvent.UnregisterInternalEvent` and **never re-registered**. MEASURED 70205: a
`RegisterInternalEvent` from addon code (a closure, or Blizzard's own handler passed directly)
showed the popup `TAINTED by` the addon (`issecurevariable(dialog, "which")`).

## Upgrade rules (several addons ship copies; the newest one wins, and it may not be yours)

These follow `C:\Projects\WoW\References\Docs\EMBEDDED-LIBRARIES.md` §5. Treat it as fact.

- **Dispatch at call time.** Instance methods live in `lib.methods` (the instances' shared
  `__index`, a plain table) as `function(self, ...) return lib.impl[name](self, ...) end`. The
  `SetUIVisibility` and StaticPopup hooks, the event and `OnUpdate` scripts and every
  `C_Timer` callback call `lib.impl.<name>` when they run. Never capture an implementation
  function in anything that outlives the load.
- **Reuse tables in place.** `lib.impl`, `lib.methods`, `lib.instances`, `lib.state`, the frames
  and every public table keep their identity (`X = X or {}`, filled in place). Hooks are installed
  once (`lib.hooked`), events registered once each (`lib.events`).
- **Narrow migration.** A newer copy fills only missing option keys (`== nil`) on older
  instances, adds methods `lib.methods` lacks, and never touches a frame or the camera.
- **Completion marker:** `lib.ready = MINOR` on the **last line**; `New` fails loudly when it
  isn't the active MINOR.

## Releasing

As LibGlass: raise `MINOR` for every behaviour change in the same PR, tag the merge commit
`r<MINOR>`, never move a tag. Consumers pin `tag: rN` and bump only in a release they make anyway,
and repeat this repo's non-dot ignores under `Libs/LibShowcase-1.0/`. Before tagging: **every**
consumer's tests against this checkout (`$env:LIBSHOWCASE = 'C:\Projects\WoW\LibShowcase'`, then
`pwsh ..\AltStable\tests\run.ps1`, `pwsh ..\PortalRoulette\tests\run.ps1`, and
`pwsh tests\run.ps1` from `..\123`) and an in-game check. Before that check, deploy this checkout
into every addon in the client whose embedded copy has the same MINOR (`Tools\deploy.ps1 -Addon X`):
at an equal MINOR LibStub keeps the first copy loaded, so a dev copy from an earlier commit runs
instead of the probe's (#83: AltStable's stale MINOR 16 ran in runs #599 and #601). After tagging: freeze the release,
whole, as `tests/fixtures/LibShowcase-rN/` and add N to `RELEASES` in `tests/test_upgrade.lua`
(r3: #10; r4: #16; r10: #60; r12: #65; r14: #74; r15: #79; r16: #85), and publish a GitHub Release for the tag (#13):
`gh release create rN --verify-tag --latest --title "rN: <what changed>" --notes-file <notes>`.
The notes are written by hand, not generated: **the MINOR** first, what changed, whether a
consumer must do anything (nothing / pin `tag: rN` **and raise its `NEEDS_MINOR`** to use what is
new: every consumer guards the library with `minor >= NEEDS_MINOR` / new runtime files or
ignores), and anything MEASURED behind it. r3 and r4 are the models. The releases are the changelog: no CHANGELOG file.

## Testing

Plain Lua 5.1, modelled on LibGlass's harness. The test scaffolding is WowTestKit
(`C:\Projects\WoW\WowTestKit`; its README is the reference) at the commit and client build
`tests\kit.pin` names. `tests\run.ps1` puts that commit in `%LOCALAPPDATA%\WowTestKit\<sha>` and
hands off to the kit's runner (`luac -p` on the XML's files and the tests, then every
`tests\test_*.lua`). `tests\kit.lua`, `kit.ps1` and `fetch_kit.sh` are the kit's bootstrap
copies: never edit them here. A kit need is an issue on the kit, worked around in
`tests\wow_stubs.lua` with a `-- WowTestKit #N:` comment meanwhile (today #126,
`SetIgnoreParentScale` and `GetEffectiveScale` honouring it; the one before, #99, `SetParent`'s
scripts and level, went into the kit, measured, at the pin's `38188ef`).
`tests\run.ps1 -KitDev` runs against the `..\WowTestKit` working copy instead of the pin. The
repo has no CI.

- `tests\wow_stubs.lua`: this library's part of the mock, every stubbed global confirmed in the
  API dump: camera, CVars, `SetUIVisibility` (blocked from addon code in combat, MEASURED 70959;
  `WoW.playerSetUIVisibility` is the player's own Alt+Z / Escape), the StaticPopup pool, `WoW.enterCombat` /
  `leaveCombat` (`UnitAffectingCombat("player")` already true inside `PLAYER_REGEN_DISABLED`, the
  lockdown after it, MEASURED 70959), temp CVars and the input style (`WoW.gamepadMode(on)`: a
  read returns the temp, a `SetCVar` lands unseen on the stored value, MEASURED 70959), `SetParent` refused on a protected frame in combat; every global camera call
  logged in order (`WoW.calls`). Strict globals, widgets, events (checked against the build),
  timers and combat lockdown (`WoW.combat`) are the kit's.
- `tests\harness.lua` loads the library **through the XML's order**; `ticks(dt, n)` runs `n`
  frames. `tests\mutate.lua` is the mutation run, not part of the suite (run `tests\run.ps1`
  once first, so the pinned kit is in the cache).
- `tests\test_probe.lua` loads ForeverProbe from `..\ForeverProbe` (or `$env:FOREVERPROBE`) and the
  probe with this checkout, runs every command and walks every procedure. ForeverProbe is
  private, so it runs locally only: with `FOREVERPROBE_OPTIONAL=1` a missing checkout skips it.
  Run `tests\run.ps1` before any PR that touches the probe.

- **Behaviour parity:** `tests/test_parity.lua` runs AltStable's original block (frozen as
  `tests/fixtures/altstable_camera.lua`, `SheetUI.lua:196-911` @ AltStable `5297196`) and the
  library through the same scenarios and compares every camera, CVar and UI call in order.
- Must cover: upgrade (a synthetic newer copy, and each released copy frozen as
  `tests/fixtures/LibShowcase-rN/` (the tag's XML and every file it lists) loaded with the current one, both orders), isolation (two instances), single owner,
  the camera-OFF lease, combat during cleanup, a protected frame's deferred drop, the crash
  self-heal round trip, Blizzard dialogs (never touched; the UI brought back, the presentation
  kept), widget methods against the pinned build (`Kit.checkMethods`).
- **Mutation-test new tests** (`lua tests\mutate.lua`): every mutation must turn the suite red.

## Toolchain and commands

```powershell
& 'C:\Program Files (x86)\Lua\5.1\luac.exe' -p LibShowcase.lua   # syntax check; silent on success
pwsh tests\run.ps1                                               # luac -p + every tests\test_*.lua
pwsh tests\run.ps1 -KitDev                                       # against ..\WowTestKit, not the pin
& 'C:\Program Files (x86)\Lua\5.1\lua.exe' tests\mutate.lua      # mutation run
```

## References

- `C:\Projects\WoW\References\Docs\EMBEDDED-LIBRARIES.md`: the embedded-library guide.
- `C:\Projects\WoW\References\Docs\PORTING-TBC-TO-FOREVER.md`: measured client facts (the camera section:
  "A CVar that does nothing may be obeyed and then overruled").
- `C:\Projects\WoW\References\Forever\api\forever-api-1.60.1.<build>.md`: the API dumps; use the newest
  (70959 when the tests moved onto the kit, the build `tests\kit.pin` tests). MEASURED notes name
  the build they were taken on.
- `C:\Projects\WoW\AltStable` (`docs/forever-api-notes.md`, CVars section) and
  `C:\Projects\WoW\PortalRoulette\docs\FOREVER-PROBE.md`: where the camera facts were measured.

## Conventions

- **Right-size for a single maintainer.** Simplest thing that works; no speculative config.
- **Measured beats reasoned.** If a claim about the client can be checked in game, check it
  (`/fp ls`, a procedure when the owner has to act), and record it in `docs/DESIGN.md` as
  MEASURED with the build.
- Keep the `lib._test` seam for test-only internals; don't promote internals to globals.
- Consumers are separate repos; change them only on their own branches.
