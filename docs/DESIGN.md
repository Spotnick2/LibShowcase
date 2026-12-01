# LibShowcase-1.0: design

The "showcase" presentation (Narcissus-style) as an embedded library: while a window is open, the
camera swings round to the character's front, zooms in, pushes the character to one side
(`test_cameraOverShoulder`), optionally orbits slowly, and the game UI is hidden Alt+Z style with
the window lifted above it. Everything is put back on close, combat, logout, a loading screen, and
after a crash (at the next login).

Source: AltStable's `AltStableCameraPresentation` (`SheetUI.lua:196-911` @ `5297196`), behaviour
kept and proven call for call by `tests/test_parity.lua` against a frozen copy
(`tests/fixtures/altstable_camera.lua`). PortalRoulette's `Camera/CameraMode.lua` extras are
opt-in options.

## API

```lua
local SC = LibStub("LibShowcase-1.0"):New(opts)   -- colon; a dot call errors
```

| Instance method (colon) | Does |
|---|---|
| `SC:Enter(anchor?)` | Start the presentation. `anchor` is the consumer's window, lifted above the hidden UI. Returns `true`, or `false, "combat" \| "unsupported" \| "busy"`. Re-entering during the exit animation finishes the exit and starts afresh. |
| `SC:Exit(reason?)` | UI back at once, the view put back (the player's own, or the saved one on Never: Guarantees, "The view an exit ends on"), the rest restored when `exitDuration` has passed. |
| `SC:ForceRestore(reason?)` | Everything back now. |
| `SC:IsActive()` / `SC:IsOwner()` | This instance's presentation is running / holds the lease. |
| `SC:Acquire()` / `SC:Release()` | Hold the lease without a camera (a camera-OFF consumer); `Release` restores everything first. |
| `SC:HideGameUI(anchor?)` / `SC:RestoreGameUI()` | `SetUIVisibility(false/true)`, lifting `anchor` and GameTooltip. Restoring drops every lift. `HideGameUI` returns `false, "combat" \| "unsupported" \| "busy" \| "dialog"` (a Blizzard dialog is up: the UI stays up). With the UI already hidden, it only lifts `anchor`. `Enter` hides the UI the same way, and presents with the UI up when it can't (check `IsGameUIHidden()`). |
| `SC:IsGameUIHidden()` | Whether the library has the UI hidden (shared truth, any owner). |
| `SC:Lift(frame, strata?)` / `SC:Drop(frame)` / `SC:IsLifted(frame)` | Take one of the consumer's **own** frames out from under UIParent (scale compensated, idempotent) and put it back (the recorded scale; with `keepLiftedScale`, a scale changed while lifted is kept: MINOR 16, #81, Guarantees). Never a Blizzard frame (a StaticPopup above all: see Blizzard dialogs). The library itself lifts GameTooltip (inherited from AltStable; measured not to taint it: Guarantees). |
| `SC:LiftPopup(dialog)` | "Reveal for a dialog": while this instance holds the lease with the UI hidden, brings the game UI back as a dialog appearing does (Guarantees). Returns the dialog **untouched**; does nothing otherwise. |
| `SC:DropPopup(dialog)` | A no-op, kept for API stability. |

Library functions (dot): `lib.SuppressExperimentalCVarPopup()` (returns a count),
`lib.ShoulderOffsetFor(raceFileOrID, zoom, mounted?, sex?)` (`sex` 3 is female, MINOR 8, #38). Public tables, filled in place:
`lib.CENTRING_CVARS`, `lib.SHOULDER_FACTORS` (the male column), `lib.FEMALE_SHOULDER_FACTORS`, `lib.MOUNTED_SHOULDER_FACTORS`, `lib.RACE_IDS`,
`lib.WORLD_NAME_CVARS` (MINOR 4). The db keys: `lib.DB_KEY` (`"LibShowcaseCapture"`),
`lib.NAMES_DB_KEY` (`"LibShowcaseNames"`, MINOR 4) and `lib.VIEW_REPAIR_DB_KEY`
(`"LibShowcaseViewRepaired"`, MINOR 12: the login repair has run for this db).

### Options

Validated in `New` (unknown key or wrong type errors); kept in `SC.opts`, the instance's own table,
which `Enter` reads (and clamps, to AltStable's ranges) each time.

| Option | Default | |
|---|---|---|
| `owner` | required | the addon's name |
| `db` | nil | a table, or a function returning one (a SavedVariables table is replaced at ADDON_LOADED): crash self-heal |
| `onForcedExit(reason)` | nil | `"ui-shown"` (Escape/Alt+Z), `"combat"`, `"logout"`, `"loading"` |
| `onGameUIShown(reason)` | nil | `"dialog"`: the library brought the game UI back for a Blizzard dialog; the presentation, the lease and the window stay (a consumer that tracks "UI hidden" updates it here) |
| `debug` | nil | `true` (chat) or a function(msg) |
| `zoom`, `mountedZoom` | 2.2, 8.0 | 1.2-18 |
| `shoulderRef` | nil (= zoom) | the zoom the shoulder formula uses (AltStable: 6.2) |
| `shoulderMult` | 1.0 | |
| `mountedShoulder` | nil (= `mountedZoom * 1.2495 - 4`) | 0-12 (AltStable: 8.0) |
| `forceMounted` | false | |
| `yawDegrees`, `yawOffset` | 430, -0.22 | the entry swing; the sign of `yawOffset` is its direction |
| `enterDuration`, `exitDuration` | 1.5, 0.45 | 0.35-1.5, 0.25-1.2 |
| `orbit`, `orbitSpeed` | true, 0.005 | The orbit's `MoveView*Start` speed at the default `cameraYawMoveSpeed` (180). Since MINOR 7 (#39) it is scaled by `180 / cameraYawMoveSpeed`, as the entry turn is, so the orbit looks the same whatever the player's camera turn speed. The setting is read each time the orbit starts (the end of the entry) or resumes (a cast's end), so a change mid-presentation is followed. MEASURED 70959 (`/fp steps ls orbitspeed`, run #426): one full turn at `MoveViewLeftStart(0.1)` took 40.1 s at 90 and 10.1 s at 360 (ratio 3.98), so the speed does scale with the CVar |
| `savedViewSlot` | 5 | 2-5: the slot `Enter` saves the player's entry framing into (`SaveView`) when Camera Following Style is Never at `Enter` (MINOR 15, #75; before, at every `Enter`). A restore on Never returns to that snapshot if this presentation saved it (MINOR 12, #51); every other restore ends on the player's own view or the fallback, at their zoom. The configured slot still guides the fallback and the once-only login repair. The login repair reads it at `PLAYER_LOGIN`, or inside `New` for an instance created after login: a consumer with its own slot sets it in `inst.opts` before `PLAYER_LOGIN` (its `ADDON_LOADED`), or passes it to `New` (#67) |
| `presentationViewSlot` | 4 | With castAware: the slot older copies saved the settled framing into (MINOR 15 saves nothing, #75; one an older copy already saved in a live presentation is still returned to). With castAware the exit doesn't end on it: a written view stops following (MINOR 14, #72, MEASURED 71037). The exception: when the two slots are views 2 and 3 (either way round), they take both fallback views, so an exit that needs the fallback ends on the cast slot (never the saved slot), and nothing is saved into it then |
| `hideUI`, `anchorStrata` | true, "DIALOG" | |
| `salute` | false | `DoEmote("SALUTE")` once settled, out of combat |
| `castAware` | false | Portal Roulette and 123: a player cast or channel stops the orbit, the camera makes a short swing from view 2 back into the entry framing, then holds still; the end of the cast (and of the swing) resumes the orbit. Until MINOR 14 a cast returned to the settled view saved in `presentationViewSlot` (#75) |
| `dynamicPitch` | false | `test_cameraDynamicPitch` = 1. MEASURED 70959 (`/fp steps ls pitch`, 2026-11-19, centring cleared): the write raises the camera angle at once (the character lower on screen, more above it in view), the angle follows the zoom, nothing follows the movement, and the view comes back on restore. Clearing centring alone moved nothing. 69913 had read it as inert |
| `pitchLimit` | nil | `ConsoleExec("pitchlimit N")`, `pitchlimit 88` on restore |
| `viewBlendStyle` | nil | `cameraViewBlendStyle` |
| `hideWorldNames` | false | MINOR 4: world name text off while the showcase is up (Guarantees, World names) |
| `keepLiftedScale` | false | MINOR 16 (#81): a frame this instance lifted whose scale changed while lifted keeps its size on screen when dropped, instead of getting the lift-time scale back. Set the scale while lifted in lifted terms (times `UIParent:GetEffectiveScale()`). Read at each drop. Never GameTooltip (Guarantees, The scale a drop puts back) |

## One owner: the lease

The camera, the CVars and the UI's visibility are global, so `lib.state` is one table with one
owner.

- **Every mutation needs the lease**: hiding the UI, lifting a frame, the camera,
  GameTooltip. Another instance's calls are refused (`false`, `"busy"` where there is a reason)
  and make no call at all.
- **Implicit**: `Enter`, `HideGameUI` and `Lift` take the lease when it is free and
  give it back when nothing is left to restore. **Explicit**: `Acquire` holds it until `Release`.
- **Held until deferred cleanup finishes**: the exit animation, a protected frame waiting for
  combat to end.

## Guarantees

- **The view an exit ends on** (MINOR 12, #51). `Enter` captures the player's view (`cameraView`),
  saves their camera into `savedViewSlot` on Never only (MINOR 15, #75) and switches to view 2. The exit depends on Camera
  Following Style (`cameraSmoothStyle`; the dropdown: 1 "Only horizontal when moving", 4 "Only when
  moving", the default, 2 "Always adjust camera", 0 "Never adjust camera"):
  - **A style that follows (1, 2, 4):** the exit ends on the player's own view and puts the zoom
    back. When the own view was the saved slot or isn't known, the exit goes to a fallback instead:
    view 2, or view 3 when `savedViewSlot` is 2. The camera ends behind the character at the
    player's zoom; their exact angle isn't kept. The restore at the end of the exit animation
    doesn't set the view again (that would snap the zoom mid-animation), but only when this copy's
    exit recorded that it put the view back (`cam.viewDone`). An exit an older copy started
    (r10's goes to the saved slot), or one that began on Never, is finished on the own view
    (Codex, PR #63).
  - **Never (0):** the exact snap-back to the saved view, as AltStable's block did, then the
    `cameraView` CVar written back to the player's own view, so the next login loads theirs. Only
    when this presentation saved one, which means Never at `Enter` and a `SaveView` that ran
    (MINOR 15, #75); otherwise the player's own view or the fallback, at their zoom (Codex, PR #77).
  - **Why:** MEASURED 71037 (`/fp steps ls savedview` and `viewfix`, runs #572 to #590,
    SPOTNICK3, on Always and on Only when moving; mouse and keyboard; the test: drag the camera
    to the side, let go, walk forward with W). The camera follows on view 2, also after
    `SaveView(5)`. **`SetView(5)` onto the saved view stops it following**, and since the client
    keeps `cameraView` (a `SET` in `config-cache.wtf`), every later login loads view 5 and it stays
    stopped. From that stuck state: `ResetView(5)` (the reporter's macro) follows at once but not
    after a `/reload`; writing only the `cameraView` CVar doesn't move the camera and follows only
    after a `/reload`; `SetView(2)` then the zoom follows at once and after a `/reload`, with a
    jump to view 2's framing. None of the 15 saved-view CVars (`cameraDistanceA..E`,
    `cameraPitchA..E`, `cameraYawA..E`) is readable through `GetCVar`. Style 1 isn't measured and
    is treated like 2 and 4.
  - **The r12 release check, MEASURED 71037** (`/fp steps ls r12view`, runs #499 to #503,
    SPOTNICK2, 2026-11-22). A real presentation, Open then Close, on Only when moving and on
    Always: the exit ended on the own view (2), the zoom 2 s later matched the zoom at Open
    (14.99 -> 14.99; 11.99 -> 11.97), the camera ended behind the character and followed, and
    after a `/reload` the view read 2 and the camera followed. (That run's post-reload checks
    compared with nothing: the expected view didn't survive the `/reload`, so they passed
    whatever the view. The reads themselves, 2 before Open and 2 after, are the evidence. The
    procedure now saves the expectation; Codex, PR #64.) The login repair: put
    on view 5 with `SaveView(5)` / `SetView(5)` (no follow), a `/reload` moved it to view 2 with
    the flag set, and it followed. View 3 followed, also after a `/reload`. No error in Bugsy.
  - **The login repair:** r3 to r11 ended every presentation on the saved view, so their players
    are still there at every login. At `PLAYER_LOGIN` (or `New`, after login), once per consumer
    db, on a style that follows: a player found on `savedViewSlot` goes to the fallback view. The flag
    is `db.LibShowcaseViewRepaired`. Not on Never (nothing follows there, and a later switch
    still gets the repair), not without a db, not while a presentation or another instance's
    lease holds the camera. A player who chose that view is moved once; on it, their camera
    didn't follow either.
  - **The repair needs the consumer's slot by then** (#67, found by Codex on AltStable#475). It
    compares `cameraView` with `savedViewSlot` as `inst.opts` holds it when it runs, and marks the
    db whatever it finds. A consumer that copies its own slot into `inst.opts` only at `Enter`
    is compared against the default 5 at login: a player stuck on the consumer's slot 3 isn't
    moved, and the db is marked, so no later login tries again (and a player who chose view 5 is
    moved for nothing). So a consumer with its own slot sets it before `PLAYER_LOGIN` (AltStable
    does it at its `ADDON_LOADED`, AltStable 1f8fdc6), or passes it to `New` with its db
    available then, when it creates the instance after login (the repair runs inside `New`).
    The repair can't tell an omitted slot from 5: `New` copies the caller's options, then
    `Migrate` fills the default into `inst.opts`, which is what the repair reads. Telling them
    apart would take a marker set in `New` (a MINOR, and no help for existing instances).
    A player the repair missed gets out at their next presentation by that consumer on a style
    that follows (the exit ends on the fallback, since their own view is the saved slot); a
    presentation by an addon with another slot keeps them on it.
  - **castAware never saves into the view the exit ends on** (MINOR 13, #66; found by Codex on
    PortalRoulette#40, reasoned from the code, not measured). castAware saves the settled
    presentation into `presentationViewSlot` (4) with `SaveView`. When that is the view the exit
    ends on (`OwnView`: the player's own, or the fallback), r12's exit would load the
    presentation's framing as theirs, and the client keeps `cameraView`, so every later login
    too (on Never, the `cameraView` written back does the same at the next login). So `Settle`
    checks the capture right before the save: nothing is saved, and a cast takes the reset swing
    from view 2 instead of returning to a saved view. The check is at the save, not at `Enter`,
    so it also holds when this copy takes over an older copy's entry before it settles (the
    older `cam.cfg` still names the slot; Codex, PR #68). A view 4 an earlier copy already
    overwrote stays overwritten; the library has no way to read the old framing. Before r12 the
    exit ended on the saved view, so view 4 was overwritten but never loaded. The settle also
    never saves into the player's own view, even when the exit goes elsewhere (#72).
  - **With castAware, the exit doesn't end on its slot either** (MINOR 14, #72). MEASURED 71037
    (SPOTNICK3, 2026-11-22, Only when moving, mouse and keyboard; the drag-and-walk test).
    `/fp steps ls r13cast`, runs #601 and #602: with castAware from the player's own view 4, MINOR
    13 kept view 4's framing, and the exit ended on view 4 at the zoom of Open, still view 4 after
    a `/reload`, **but the camera didn't follow**, then or after the `/reload` (the procedure
    had made view 4 with `SaveView(4)`). `/fp steps ls view4`, runs #604 to #606: view 2 (the
    control) follows; view 4 at the client's default (`ResetView(4)`, `SetView(4)`) follows at
    once but **not after a `/reload`**; view 4 saved from view 2 (`SetView(2)`, `SaveView(4)`,
    `SetView(4)`: castAware's save, then the exit) **doesn't follow at once nor after a
    `/reload`**. That is #51's symptom on view 4, which r10 to r12's castAware wrote at every
    presentation. So with castAware, `Enter` records `presentationViewSlot` in the capture
    (`capture.presentationViewSlot`, kept in the db for the crash heal), and `OwnView` treats it
    like `savedViewSlot`: the exit ends on the fallback, view 2 (3 when the saved slot is 2; the
    fallback also avoids the cast slot when it can). An older copy's capture lacks the key: it is
    taken from that presentation's `cam.cfg` when this copy settles, exits or restores it. An exit the
    older copy already started went to the cast slot and marked the view done: when the slot moves
    the destination, the end of the exit sets the view and zoom again (Codex, PR #73).
    Without castAware nothing writes view 4, so a player on it chose it, and the exit ends there.
    Still open (#75): castAware writes view 4 for players presenting from another view, so view 4
    stops following for them if they pick it later.
  - **A written saved view stays written, MEASURED 71037** (#75, SPOTNICK3, 2026-11-22). The client
    keeps each written view in the account's `config-cache.wtf` (`cameraDistanceD`,
    `cameraPitchD`, `cameraYawD` for view 4; `...E` for view 5), and loads it at every login and
    `/reload`. Both accounts' files hold a view 4 and a view 5; neither holds view 3, and view 3
    followed after a `/reload` (r12view). **`ResetView` lasts the session only:** after
    castview's `ResetView(4)` and a `/reload`, the file still held the probe's `SaveView(4)`.
    **Addon code can't clear it either:** `/fp steps ls view4clear` (runs #611 to #613) ran
    `ResetView(4)`, then `C_CVar.SetCVar(name)` with no value on each of the three: every setter
    returned nil, `GetCVar` and `C_CVar.GetCVarInfo` read nil for them before and after, the
    file kept the same three values, and after a `/reload` view 4 didn't follow, nor after a
    second (the control, view 2, followed). In the same session, `ResetView(4)` then
    `SetView(4)` does follow (view4, run #604), until the next `/reload`. So a view the library
    wrote stays written for that account; only a `ResetView` each session undoes it, and only
    for that session.
  - **The r14 release check, MEASURED 71037** (`/fp steps ls castview`, runs #608 and #609,
    SPOTNICK3, 2026-11-22, Only when moving, mouse and keyboard, MINOR 14 at `main` 29c3c53). The
    tester made a view 4 facing the character (`SaveView(4)`, `SetView(4)`) and presented from it
    with castAware: the settle saved nothing into view 4, a cast took the reset swing (from view
    2), and Close ended on view 2 at the zoom of Open (5.55 -> 5.55). Asked: the camera ended
    behind the character, not on the front view 4 (yes), and it followed (yes), still view 2 after
    a `/reload` and following (yes). A note typed on the Close step, before Close: "not completely
    behind" (the presentation's settled angle, before the exit). No error in Bugsy.
- **No view is written on a style that follows** (MINOR 15, #75; Codex consult, two rounds). A view
  written with `SaveView` never follows again, the client keeps it for the account in
  `config-cache.wtf`, `ResetView` undoes it for the session only, and addon code can't clear it
  (MEASURED 71037, #72 and #75). Since MINOR 12 the exit doesn't use the entry save on a following
  style, and every player who picked view 4 or 5 later got a camera that doesn't follow. So:
  - `Enter` saves into `savedViewSlot` only when the style is Never at `Enter`. The capture's
    `savedViewSlot` means "this presentation saved there", as every older copy reads it, and is
    set only after the save ran; `capture.viewSlot` keeps the configured slot for the own-view
    rules (`I.CaptureSlot`, falling back to an older capture's `savedViewSlot`). An older copy
    healing a capture with nothing saved never selects the slot (they all test
    `cap.savedViewSlot`).
  - A restore (the exit, `ForceRestore`, the crash heal) snaps back to the saved view only on Never
    with a snapshot (`I.SnapBack`); otherwise it ends on the player's own view and zoom. That holds
    when the style changes mid-presentation either way, and during the exit animation: `viewDone`
    counts only while the destination is still the own view.
  - castAware saves no settled view: every cast takes the reset swing (`castReset`, then
    `castHold`), measured in game in run #608. A live presentation an older copy already saved
    (`presentationViewSaved`) still returns to it at a cast. r14's destination rules stay: an
    earlier copy may have written either slot.
  - No per-login `ResetView`: it can't tell a player's deliberate save from a library write, and it
    would cost a Never player their preset. The #51 login repair stays as it is.
  - Players already left with a written view 4 or 5 keep it (nothing can clear it); MINOR 15 stops
    adding to it.
  - **The r15 release check, MEASURED 71037** (`/fp steps ls r15check`, runs #615 and #616,
    SPOTNICK3, 2026-11-22, mouse and keyboard; every `SaveView` call counted through a post-hook).
    castAware on Only when moving, from view 2: a cast took the reset swing (`castReset`), Close
    ended on view 2 at the zoom of Open (8.55 -> 8.53), **no `SaveView`**; the camera ended where it
    was before Open and followed (yes), still view 2 after a `/reload` and following (yes). Portal
    Roulette used normally (the wheel, a teleport cast, under this copy as the newest): **no
    `SaveView`** between Arm and Done, and the camera followed where the player arrived (yes); the
    cast's camera "unsure: nothing changed since the reload". That run counted saves only: it
    didn't observe Portal Roulette's presentation or the cast inside it. The account's Portal
    Roulette settings had its cinematic camera and castAware on (`cinematicCamera`,
    `cameraCastAware` true in its SavedVariables), so it very likely ran castAware, but that isn't
    measured. The procedure now requires the cast to be seen inside another addon's castAware
    presentation (Codex, PR #78). Never: exactly one `SaveView` (into
    5), the snap-back exactly where it was (yes), view 2 and the zoom of Open. No error in Bugsy.
- **Combat.** `PLAYER_REGEN_DISABLED` runs before the lockdown (MEASURED 70205: `InCombatLockdown()`
  is false inside its handlers), so the library restores everything there, synchronously, then
  calls `onForcedExit("combat")`. A restore that lands inside a lockdown anyway (Escape mid-fight)
  restores the camera at once; a **protected** lifted frame keeps its record (parent,
  scale, strata, level; points recorded but not re-applied, so a drag made while lifted survives)
  and is put back at `PLAYER_REGEN_ENABLED`, the record cleared only after the reparent succeeded.
  The library never hides a protected frame; `onForcedExit` lets the consumer close its window.
  Enter refuses in combat, and so does lifting a protected frame.
  MEASURED 70959 (`/fp steps ls combat`, 2026-11-19): once `InCombatLockdown()` is true,
  `SetUIVisibility(false)` and `(true)` from addon code are **blocked** (`ADDON_ACTION_BLOCKED`, the
  `pcall` returns true, `UIParent` doesn't change). The player's own Alt+Z or Escape still works.
  So the library never calls it there (MINOR 5, #42): `HideUI` refuses in combat, and a show due
  inside a lockdown (a restore, a release, a dialog's reveal) is **owed**: the UI stays marked
  hidden, the lease is held and the lifts stay up (a window put back under the still-hidden UI
  would vanish), and `PLAYER_REGEN_ENABLED` shows the UI, drops the lifts and gives the lease back.
  A reveal owed that way calls `onGameUIShown(reason)` then, when the UI is really back, not
  before. The player's own Escape or Alt+Z in a lockdown does show the UI: the hook then only
  follows it (no second call), and a `SetUIVisibility(true)` hook run that changed nothing (a
  blocked call, `UIParent` still hidden) is not read as Escape.
  **"In combat" means combat has started** (MINOR 9, #21): the lockdown, or the client's own
  `UnitAffectingCombat("player")`. MEASURED 70959 (`/fp steps ls combat`, run #466): inside
  `PLAYER_REGEN_DISABLED`, `InCombatLockdown()` is still false but `UnitAffectingCombat("player")`
  is already true. So `Enter`, `HideGameUI` and the lift of a protected frame, called from a
  consumer's own `PLAYER_REGEN_DISABLED` handler that runs after the library's (the order is not
  the library's to choose), refuse with `"combat"` and change nothing. What the lockdown alone
  blocks (`SetUIVisibility`, a protected frame's `SetParent`) still waits for the lockdown, so
  the library's own restore in that handler shows the UI and puts protected frames back at once.
- **A drop is re-entrant.** Putting a frame back under a hidden `UIParent` fires its `OnHide`
  during the `SetParent` call, which may drop it again, so a record leaves the list before
  anything moves. Reparenting also sets the frame level (the new parent's + 1, 0 with no
  parent), so a drop puts the recorded level back after the parent. MEASURED 70959 by
  WowTestKit's probe (`/fp steps tk reparent`, WowTestKit #99): `OnShow` / `OnHide` fire on a
  visibility change only, children first, under an Alt+Z-hidden `UIParent` too; the level rule
  held raised and lowered, children one above.
- **The scale a drop puts back** (MINOR 16, #81). `Lift` sets the frame's scale to the
  effective scale it had under its parent, so its size on screen doesn't change, and reads back
  what it holds (`liftedScale`). A drop puts back the scale recorded at the lift, as every copy
  before MINOR 16 did, so a scale the consumer changed while lifted is lost at the drop. With
  **`keepLiftedScale`** (opt-in), a drop that finds another scale than `liftedScale` (the
  consumer changed it while lifted: AltStable's scale from Options, AltStable#593) sets the scale
  that keeps the frame's current size under the old parent: `GetEffectiveScale()` read while
  still lifted, over the parent's (no parent, or a frame that ignores its parent's scale,
  `IsIgnoringParentScale()`: the scale it has; Codex, PR #82). A consumer that opts in sets
  its scale while lifted in lifted terms: its scale times `UIParent:GetEffectiveScale()`, as
  AltStable#594 does.
  - **Why opt-in:** a consumer that sets its scale unaware of the lift writes a scale meant for
    under UIParent, which the drop would divide by the UI scale. AltStable before #594 ends its
    opening fade on its scale alone, while lifted, at every open in presentation mode; with
    another addon's MINOR 16 loaded (the newest copy runs), its sheet would come back at its scale
    divided by the UI scale: about 1.55 times too big at the owner's (AltStable#593).
  - **Only when the scale changed:** a UI scale changed while lifted, the frame left alone, still
    gets the recorded scale; dividing would change the frame's own.
  - **GameTooltip** (the library's own lift) always gets the recorded scale: other addons set its
    scale unaware of the lift, in UIParent's terms (Leatrix Plus, Titan Panel, GRM).
  - A record an older copy made has no `liftedScale` and gets the recorded scale.
  - **MEASURED 71139** (`/fp steps ls r16check`, run #603, 2026-12-01, UIParent's effective scale
    0.64): a parentless frame's effective scale is its own; so is that of a frame that ignores its
    parent's scale, under a parent at 0.4096, and `IsIgnoringParentScale()` stays true while it
    has no parent. Opted in, a scale changed while lifted kept the size on screen under that parent
    and under UIParent; unchanged, the drop put back exactly the scale read before the lift
    (`0.80000001192093`); not opted in, the recorded scale. AltStable's sheet (not opted in),
    changed in its Options while presented from 0.8 to 0.64 (a scale of 1.25 to 1.0), came back at
    the recorded 1.25. Runs #599 and #601 measured AltStable's stale MINOR 16 instead (CLAUDE.md,
    Releasing).
- **Escape/Alt+Z** with the UI hidden: a `hooksecurefunc("SetUIVisibility")` hook calls
  `onForcedExit("ui-shown")`; if the consumer does not exit, the library does.
- **Logout, loading screens:** `PLAYER_LOGOUT` and `PLAYER_ENTERING_WORLD` restore everything.
  Combat, logout and loading screens leave an **idle** `Acquire` lease alone (nothing hidden,
  lifted or presenting): no call, no `onForcedExit`.
- **Blizzard dialogs are never touched.** The library never calls `StaticPopup_Show` and never
  calls `SetParent`, `SetFrameStrata`, `HookScript` (or anything else) on a StaticPopup or
  StaticPopupSpecial frame. MEASURED 70205: the probe's old `/lsprobe popup` called `StaticPopup_Show("LSPROBE_TEST")` from addon code, then `SC:LiftPopup(dialog)` (`SetParent(nil)`, `SetFrameStrata`, `HookScript("OnHide")` on the dialog frame); the player's later Quit dialog failed with `[ADDON_ACTION_FORBIDDEN] AddOn 'LibShowcaseProbe' tried to call the protected function 'ForceQuit()'` (`StaticPopup_OnClick` -> `OnAccept`). StaticPopup frames are a pool shared with Blizzard's secure code: touching one taints it, and protected buttons (accept a guild invite, Quit, Logout) then fail.
  Instead, `hooksecurefunc("StaticPopup_Show")` and `hooksecurefunc("StaticPopupSpecial_Show")`
  (post-hooks: Blizzard's call stays secure; installed once, at load or at `PLAYER_LOGIN`)
  notice a dialog appearing while a lease holds the UI hidden (for `StaticPopup_Show`, only when
  `StaticPopup_ForEachShownDialog` reports one: a refused show returns nil). The library then
  brings the game UI back through its own restore path (so the `SetUIVisibility` hook does not
  read it as Escape/Alt+Z), drops its lifts (the window goes back under the now-shown UIParent,
  still open), keeps the camera presentation running and the lease, and calls
  `onGameUIShown("dialog")`. The dialog shows where Blizzard put it. A dialog with the UI up, under
  the player's own Alt+Z, or with no lease changes nothing. (A lease taken implicitly by
  `HideGameUI` alone is given back, as always once nothing is left to restore.)
  **Prompts that are not StaticPopups** (each its own frame under UIParent) do the same through
  their events, which the library listens to (touching nothing): `READY_CHECK`,
  `LFG_PROPOSAL_SHOW`, `LFG_ROLE_CHECK_SHOW`, `ROLE_POLL_BEGIN`, `PVP_ROLE_POPUP_SHOW`,
  `START_LOOT_ROLL` (all in the 70205 dump), and since MINOR 6 (#40) the timers drawn under
  UIParent: `START_PLAYER_COUNTDOWN` (a group's pull countdown) and `START_TIMER` (a battleground
  or arena start timer), both in the 70959 dump with their time in seconds. They reveal as
  `"dialog"` too, like every prompt. Each stays **open** until its end event
  (`READY_CHECK_FINISHED`, `LFG_PROPOSAL_DONE`/`_FAILED`/`_SUCCEEDED`, `LFG_ROLE_CHECK_HIDE`/
  `_DECLINED`, `PVP_ROLE_POPUP_HIDE`, `CANCEL_LOOT_ROLL` by rollID, `CANCEL_ALL_LOOT_ROLLS`,
  `CANCEL_PLAYER_COUNTDOWN`, `STOP_TIMER_OF_TYPE` by timer type), its own time limit (the ready
  check's, the roll's, the countdown's, the timer's), or 60 s (the role poll has no end event). A
  prompt's own limit is capped at 60 s, but a countdown or start timer is held for its whole reported
  time, up to 3600 s (`PartyCountdownConstants.MaxCountdownSeconds`, 70959): a `/countdown 120` keeps
  the UI up for 120 s. The 70959 dump marks `START_PLAYER_COUNTDOWN` secret in a chat-messaging
  lockdown; a payload `canaccessvalue` refuses is never converted (that would error in addon
  code): the UI still comes back, held for the 60 s fallback. Whether the event arrives in that
  lockdown is not measured. A roll
  the player answers ends no earlier than its time limit, so the UI may stay up a little longer.
  **A StaticPopup already up, or a prompt still open,** when the UI would be hidden keeps it up:
  its Show already happened, so nothing would bring it back (`HideGameUI` returns
  `false, "dialog"`; `Enter` presents with the UI up). That covers a prompt started before `Enter`,
  and a `HideGameUI` right after a prompt revealed the UI. For a prompt that started **before the
  first copy of the library loaded** (a load-on-demand consumer: no start event seen), the client
  is asked too, read-only: `GetReadyCheckStatus("player") == "waiting"` with
  `GetReadyCheckTimeLeft() > 0`, `GetLFGProposal()`, `GetLFGRoleUpdate()`, and
  `GetLootRollTimeLeft(id) > 0` for each of `GetActiveLootRollIDs()`. These are in the 70205 dump by
  name only; each call is `pcall`ed, and an unexpected answer counts as "not open". MEASURED 70959
  (`/fp steps ls prompts`, 2026-11-19, runs #460, #415 to #417, #420): `GetReadyCheckStatus("player")` is
  `"waiting"` until the player answers, then `"ready"` while the check runs on for the others (the
  one who started it is `"ready"` from the start), then nil; `GetReadyCheckTimeLeft()` counts down
  in seconds, then 0. So testing `"waiting"` (not the time left) is right: an answered player has
  nothing to answer. With nothing pending `GetLFGProposal()` returns nothing, `GetLFGRoleUpdate()`
  returns `false, 0, 0, nil, nil, false` and `GetActiveLootRollIDs()` an empty table. With a group
  loot roll up (run #420), `GetActiveLootRollIDs()` is the list of roll IDs (`{1=1}`) and
  `GetLootRollTimeLeft(id)` the time left in **milliseconds** (52237), as `START_LOOT_ROLL`'s roll
  time is; empty again once rolled. Retail's shapes. Forever has **no automated dungeon finder** (the owner), so `GetLFGProposal`,
  `GetLFGRoleUpdate` and the `LFG_PROPOSAL_*` / `LFG_ROLE_CHECK_*` events never report anything
  there; they stay, harmless. No getter sees the role poll (`ROLE_POLL_BEGIN`; run #415), the PvP
  role popup, or the role prompt that comes with a dungeon invite (run #417; it is not a
  `StaticPopup_Show` dialog, but `StaticPopupSpecial_Show(LFGInvitePopup)`, run #419): the library
  knows them only by their events or dialog hooks. MEASURED 70959 (`/fp steps ls invite`, run #421):
  that popup while presenting gives `onGameUIShown("dialog")`, the UI back, the camera still
  orbiting and the lease held; accepting and Logout work, no blocked action.
  MEASURED 70205: a real ready check while presenting brought the UI back
  (`onGameUIShown("dialog")`, presentation active, lease held) with no `StaticPopup_Show`:
  through `READY_CHECK`.
  MEASURED 70205 (`/lsprobe invite`): a real party invite while presenting brought the UI back
  (`onGameUIShown("dialog")`, presentation active, lease held), the `PARTY_INVITE` dialog's
  `which` read secure (`issecurevariable`), accepting it worked, and the later `QUIT` dialog was
  secure and quit the game.
- **GameTooltip and the chat edit box** (both touched by `HideUI`, as AltStable did: GameTooltip
  lifted, an open edit box closed with `ChatEdit_DeactivateChat`) come out untainted. MEASURED
  70205 (`/lsprobe taint` before and after three presentations, one opened mid-typing): every
  GameTooltip field secure; `ACTIVE_CHAT_EDIT_BOX` and `LAST_ACTIVE_CHAT_EDIT_BOX` secure; no
  edit-box field newly tainted. (`ChatFrame1EditBox` always reads shown, so the close ran each
  time. Its `autoCompleteParams` read tainted by the probe already in the baseline, before any
  presentation: typing an addon's slash command does that.) `issecurevariable` sees Lua fields,
  not the client's internal state.
- **Consumers must never call `StaticPopup_Show` for their own prompts: use their own frames.**
  `SC:Lift` is for the consumer's own frames, never a Blizzard one.
- **Crash self-heal:** `Enter` writes the capture (view slot, zoom, every CVar it changes, the
  pitch limit, the zoom cap) into `db.LibShowcaseCapture`; a restore clears it; a capture still
  there at `PLAYER_LOGIN` (or at `New`, after login, or at that instance's next `Enter`, before
  it captures) is restored. Never while another instance holds the lease (camera-OFF, deferred
  cleanup) or presents: the capture is kept, and that instance's next `Enter` heals it. MEASURED 70205: `CameraKeepCharacterCentered` keeps a changed value
  across a `/reload`. **Limit:** the client writes SavedVariables only at a logout or a
  `/reload`, and both fire `PLAYER_LOGOUT`, whose restore clears the capture first. So after a
  real crash the file on disk holds no capture and nothing is healed. (Whether the changed CVars
  themselves survive a crash, given that Config.wtf is also written on exit, is not measured.)
  The heal covers a `PLAYER_LOGOUT` restore that failed, and costs nothing otherwise.
- **A CVar the client lacks is never created**, on the way in or out: the centring CVars,
  `test_cameraOverShoulder` (a cast reset included), `cameraDistanceMaxZoomFactor` and the extras
  are captured only when `GetCVar` returns a value, and only captured ones are written.
- **Gamepad mode leaves the centring CVars alone** (MINOR 10, #54). In gamepad mode
  `Blizzard_Gamepad/Core.lua` holds `CameraKeepCharacterCentered` (1) and
  `CameraReduceUnexpectedMovement` (0) with temp values (`C_CVar.SetTempCVar`). MEASURED 70959
  (`/fp steps ls tempcvar`, runs #474 to #476): under a temp, `GetCVar` and `C_CVar.GetCVarInfo`
  read the temp, and a `SetCVar` is invisible but lands on the player's stored value. Once the
  temp is removed the stored value shows again, unless something wrote it. So capturing and
  restoring there wrote the temp's 1/0 over the player's own values (until MINOR 9), and the
  presentation's clear did nothing anyway. Gamepad mode is
  `C_InputInterfaceStyle.GetCurrentStyle() == Enum.InputDeviceInterfaceType.Gamepad`, the test
  Blizzard's `InputUtil.IsGamepadUIEnabled()` makes. There, `Enter` neither captures nor writes
  them: centring stays on and the shoulder offset shows less. A capture of them is written back
  whatever the input mode at the restore or the heal. In gamepad mode the write lands, unseen, on
  the stored value, which is where it belongs. Any capture of them, an older copy's too (even one
  taken under the temps), comes with that copy's `"0"` already written over the stored values, so
  writing the capture back is never worse than leaving that `"0"` (Codex on PR #55: a live
  upgrade from MINOR 9 that exits in gamepad mode).
- **The experimental-CVar popup** is suppressed before each `test_*` write with
  `GameEvent.UnregisterInternalEvent` (MEASURED 70205: callable, no ADDON_ACTION_BLOCKED, no popup)
  and **never given back**: it stays off until the next `/reload`, so a later `test_*` write (the
  player's, another addon's) applies without the "experimental camera features" confirmation.
  That is the trade-off, and it is what AltStable's frame walk always did. The reason, MEASURED
  70205 (`/lsprobe rereg`): Blizzard's own registration shows the popup (`StaticPopup_Show
  "EXPERIMENTAL_CVAR_WARNING"`) with `issecurevariable(dialog, "which")` secure; after
  `UnregisterInternalEvent` + `RegisterInternalEvent` from addon code, the player's own
  `/console test_cameraOverShoulder` write brought it back **TAINTED by the registering addon**,
  with an addon closure (r2's way) and with `GameEvent.HandleExperimentalCVarConfirmationNeeded`
  passed itself alike. A tainted StaticPopup is what broke Quit (Blizzard dialogs, above).
  `lib.impl.UnsuppressPopup` stays as a no-op: an r2 copy's pending `C_Timer` callback calls it.
  AltStable's frame walk (`GetFramesRegisteredForEvent`, varargs) is only the fallback when
  `GameEvent` is absent.
- **World names (`hideWorldNames`, MINOR 4, opt-in; off, nothing changes).** Player, pet/minion and
  NPC names drawn in the world stay up with the game UI hidden; an opted-in owner's showcase sets
  the "show name" CVars of `lib.WORLD_NAME_CVARS` to `"0"`. Nameplates are a separate feature and
  untouched. The list is FrameXML 70338's Names settings (`UnitNameOwn`,
  `UnitNameFriendlyPlayerName`, `UnitNameFriendlyMinionName`, `UnitNameEnemyPlayerName`,
  `UnitNameEnemyMinionName`, `UnitNameNPC`, `UnitNameFriendlySpecialNPCName`, `UnitNameHostleNPC`
  (the client's spelling), `UnitNameInteractiveNPC`, `UnitNameNonCombatCreatureName`) and
  Blizzard_Commentator's pet/guardian/totem flags. MEASURED 70338 (`/lsprobe names`, a crowded
  place): all 16 exist; with the 11 that were on set to `"0"` (own name and the special, hostile,
  interactive and non-combat NPC flags already off), **no name text was left in the world**:
  players, guild/title lines, pets/minions and NPCs (through `UnitNameNPC`) all gone; Escape
  restored all 21 logged values (the list plus `UnitSurnameOwn`, `UnitNamePlayerGuild`,
  `UnitNamePlayerPVPTitle`, `UnitNameGuildTitle`, `UnitNameForceHideMinus`, never written) exactly,
  and a `/reload` kept them (checked again after the camera-OFF run; a full client restart was not
  run separately: a `/reload` also goes through `PLAYER_LOGOUT`). Camera OFF (`/lsprobe names ui`: `Acquire` + `HideGameUI`) the same:
  names gone while the UI was hidden, all back on closing. Not separated: which entries are strictly needed (the flags already off
  were not exercised; the whole list is kept, as writing an entry that exists and is on is harmless).
  - **When:** while the owner's presentation runs (`Enter` to the end of the exit animation; with
    `hideUI = false` too), and camera OFF while its `HideGameUI` has the UI hidden. The option is
    read with the others at `Enter` (the presentation keeps that value), and live for `HideGameUI`.
  - **Ends with the showcase:** whatever ends it puts the names back: `Exit` (at the end of the
    animation, with the other CVars), Escape/Alt+Z, `ForceRestore`, `Release`, `RestoreGameUI`,
    combat (`PLAYER_REGEN_DISABLED`, still unlocked), `PLAYER_LOGOUT` (so `/reload` and quitting),
    `PLAYER_ENTERING_WORLD`. All of them pass through the lease's release check, which restores
    the names once nothing wants them hidden.
  - **A dialog revealing the UI** keeps a presentation's names off (the presentation goes on);
    camera OFF the hidden UI was the showcase, so its names come back with it, and a later
    `HideGameUI` takes a fresh capture.
  - **The capture:** only CVars the client has (`GetCVar` not nil: none is created) and that are not
    already `"0"` (one already off is never written, so it keeps its value). Read whole before the
    first write, written to `db.LibShowcaseNames` first, and taken **once**: a second `Enter`, or
    `HideGameUI` then `Enter`, keeps the first; re-entering during the exit animation restores, then
    captures afresh, so the zeroes are never taken for the player's.
  - **The release check only restores:** it never starts a capture, so an unrelated `Drop` or failed
    `Lift` after the consumer changed `opts.hideWorldNames` cannot hide names mid-session.
  - **The player's changes meanwhile:** a name turned on stays on (one that was off is not
    captured; one that was on goes back on). One turned off reads as the library's `"0"` and goes
    back to its value from before. The CVars are booleans, so that is every case.
  - **Combat:** `Enter` and `HideGameUI` refuse in combat, and combat restores at
    `PLAYER_REGEN_DISABLED` (unlocked), so the library's own paths never write the CVars in a
    lockdown. That includes a consumer that calls `Enter` from its own `PLAYER_REGEN_DISABLED`
    handler after the library's: since MINOR 9 (#21) it is refused there too (Guarantees,
    Combat). MEASURED 70338 (`/lsprobe names list`): every `WORLD_NAME_CVARS` entry exists, none
    `isSecure`, `isLockedFromUser` or `isReadOnly`.
  - **The lease:** written only by the owner, inside its lease; a refused `Enter`/`HideGameUI`
    writes nothing, and another instance's stale names capture is not healed under someone else's
    lease.
  - **Crash self-heal:** the names capture is its own key, `db.LibShowcaseNames`, so
    `db.LibShowcaseCapture` keeps r3's shape (an r3 copy healing it finds what it knows; an r3 copy
    leaves the names key alone). It heals with the camera one (`PLAYER_LOGIN`, `New` after login,
    the instance's next `Enter`) and before a `HideGameUI` capture; not while this instance has the
    names hidden (that capture is live). A heal writes only `WORLD_NAME_CVARS` entries the client
    has, with a string or number value: a hand-edited capture cannot set another CVar. The restore
    clears the capture from the db table it was written to (kept in `st.names`), even if the
    consumer's db function no longer answers. **The same limit as the camera capture:**
    `PLAYER_LOGOUT` restores and clears it before SavedVariables are written, and a crash writes
    none, so after a real crash there is nothing to heal. If the client keeps the names' `"0"`
    across a crash (Config.wtf, or server-stored CVars: not measured), the player turns them back on
    in the settings.
- **The OnUpdate runner hangs from WorldFrame**: `SetUIVisibility(false)` hides UIParent's
  children, and a hidden frame's OnUpdate stops.

## Upgrades

Several addons embed copies and the newest one loaded wins (`EMBEDDED-LIBRARIES.md` §5):
methods in `lib.methods` (a plain table, the instances' `__index`) dispatch to `lib.impl` at call
time, as do the `SetUIVisibility` and StaticPopup hooks, the scripts and timer callbacks; every table keeps its
identity; frames, events and the hook are created once; a newer copy fills only missing option
keys. `lib.ready = MINOR` is the last line. `tests/test_upgrade.lua` proves it with a synthetic
newer copy loaded mid-presentation, and with each released copy, whole (`tests/fixtures/LibShowcase-r3/`,
`-r4/`: its XML, LibShowcase.lua and LibStub, byte for byte the tag's) under a newer copy, in both
orders (r4's instance with its world names hidden: the newer code puts them back); `tests/mutate.lua` breaks each rule (110 mutations, all red).
An r3 instance upgraded in place gets `hideWorldNames = false` (`tests/test_names.lua`).

## Deliberate differences from AltStable's block

- One owner, enforced (AltStable had a single caller).
- A female character's shoulder offset uses the female pair (`lib.FEMALE_SHOULDER_FACTORS`, #38);
  AltStable used the male column for everyone. `tests/test_parity.lua` runs a male character.
  Seen in game (70959, release check run #427): a female Night Elf framed to one side, in view.
  Forever's own Skyborne (95 High Order, 96 Windshaper; race file `Skyborne`) takes the Blood
  Elf pairs since MINOR 11 (#59): its models (ChrModel 218/219, forever-chrmodel-1.60.1.70959)
  share the Blood Elf ones' (19/20) skeletons, `CameraDistanceOffset`, `CustomizeFacing` and
  barbershop camera values (`BarberShopCameraOffsetScale`, `…RotationFacing`, `…RotationOffset`).
  They differ in `CustomizeScale` (1.0 against 1.1/1.2) and the customization camera's z offsets
  (`FaceCustomizationOffset_2` 0 against -0.25/-0.38, `CustomizeOffset_2` 0.08 against 0).
  Measured (`/fp steps ls framing`, run #511, a female at zoom 2.2): today's default, the Blood
  Elf, Void Elf and Night Elf pairs put her centre between 34% and 38% of the width, and no
  candidate was clearly better; the Blood Elf one follows the rig. A race the tables still lack
  takes the default pair.
- The orbit is scaled by the player's `cameraYawMoveSpeed` (#39); AltStable scaled only the entry
  turn, so its orbit sped up or slowed down with the setting. The same at the default 180, where
  `tests/test_parity.lua` runs.
- Every restore drops **every** lifted frame (AltStable put back the sheet and GameTooltip; its
  menu put itself back).
- Blizzard dialogs are never touched: AltStable lifted and raised its StaticPopups over the hidden
  UI, which taints the pool (Guarantees, Blizzard dialogs); the library brings the UI back instead.
  `tests/test_parity.lua` shows no dialog.
- A drop restores the frame level it recorded, and puts the frame back under its recorded parent
  (AltStable: always UIParent).
- Popup suppression through `GameEvent` (AltStable's frame walk did nothing on 70205); like
  AltStable, never given back (Guarantees).
- Events and the hook stay active whenever the lease is held, not only while the camera runs.
- A Blizzard dialog already up keeps the UI up; ready checks, LFG proposals, role checks and loot
  rolls bring it back (AltStable lifted only its StaticPopups).
- A CVar the client lacks is never created (AltStable wrote `test_cameraOverShoulder` and the zoom
  cap regardless; `tests/test_parity.lua` runs on a client that has them).
- Combat, logout and zoning also call `onForcedExit`.
- The `UnitBuff` mount-icon scan is gone: `UnitBuff` is absent from the 70205 API dump, so it
  never ran on Forever.

## Open measurements (`Tools/LibShowcaseProbe`, `/fp ls`)

The probe is a ForeverProbe module (#26): `pwsh Tools/deploy-probe.ps1` installs the host and the
probe with this checkout embedded, `/reload`, then `/fp steps ls <name>` runs a procedure (a panel
of buttons that saves every outcome) and `/fp ls <command>` a one-off. Its lines go to the `/fp`
console and `LibShowcaseProbeDB.log`; each procedure's record is in `ForeverProbe.lua`
(`steps.records["LibShowcaseProbe/<name>"]`). The MEASURED notes above name the commands as they
were then: `/lsprobe <command>` is now `/fp ls <command>`.

None open.

Closed on 70959 (2026-11-19, issue #3): dynamic pitch (the `dynamicPitch` option row), the prompt
getters and the dungeon-invite role prompt, `SetUIVisibility` in a lockdown (above), and the
`CameraZoomIn(0)` nudge: `/fp steps ls nudge` saw the shoulder offset apply at once with and
without it, so the library doesn't need it (and never did it).
Also closed on 70959 (2026-11-19): the "target lost" click (#41). Forever loads the Mainline
`TargetFrame`, whose `OnHide` plays `INTERFACE_SOUND_LOST_TARGET_UNIT`, but `/fp steps ls sound`
(run #467, a hard target, `IsTargetLoose()` false) heard no click when the presentation hid the
UI, nor on the Alt+Z control, and the target stayed selected. The library does nothing about it.

Every `StaticPopup_Show` is logged by the probe with whether the dialog's `which` was written
securely (`issecurevariable`), every blocked action is copied into its log, and `/fp ls focus`
lists the tainted fields of the frame under the mouse. Re-run `/fp steps ls invite`,
`/fp steps ls rereg`, `/fp steps ls names` and `/fp ls taint` when the build changes.
