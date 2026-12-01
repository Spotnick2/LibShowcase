-- LibShowcaseProbe (Tools/LibShowcaseProbe), a ForeverProbe module: it loads
-- on the host with this checkout's library, every command runs without an
-- error, its lines go to its saved log and never to chat, and every
-- procedure walks end to end. Needs a ForeverProbe checkout ($FOREVERPROBE,
-- else ..\ForeverProbe); with FOREVERPROBE_OPTIONAL=1 it skips without one.
dofile("tests/wow_stubs.lua")
dofile("tests/harness.lua")

local root = foreverProbeRoot("test_probe")

-- What the host and the probe read beyond the shared stub (the host reads
-- every client API through rawget, so the rest may stay absent).
local errors, shots = {}, 0
local expectedErrors = 0      -- errors a scenario below raises on purpose
rawset(_G, "SlashCmdList", {})
rawset(_G, "GetBuildInfo", function() return "1.60.1", "70959", "Nov 1 2026", 16001 end)
rawset(_G, "geterrorhandler", function() return function(e) errors[#errors + 1] = tostring(e) end end)
rawset(_G, "Screenshot", function() shots = shots + 1 end)
-- Every field reads as written securely, but a dialog's `which` when the
-- test says it was written tainted.
local taintedBy
rawset(_G, "issecurevariable", function(t, k)
    if type(t) == "table" and k == "which" and taintedBy then return false, taintedBy end
    return true
end)

local FP = loadForeverProbe(root)
local ns = loadProbe()
local T = ns._test
local DB = LibShowcaseProbeDB
local SC = T.instance()
local S = FP.Steps
local function fp(msg) SlashCmdList.FOREVERPROBE(msg) end
local function logHas(text)
    for _, l in ipairs(DB.log) do if l:find(text, 1, true) then return true end end
    return false
end
local function logCount(text)
    local n = 0
    for _, l in ipairs(DB.log) do if l:find(text, 1, true) then n = n + 1 end end
    return n
end
-- The host shoots from its OnUpdate driver, then waits for SCREENSHOT_SUCCEEDED.
local function shoot()
    for _ = 1, 8 do WoW.tick(0.5) end
    WoW.fire("SCREENSHOT_SUCCEEDED")
end
local function record(name) return ForeverProbeDB.steps.records["LibShowcaseProbe/" .. name] end

check(type(DB) == "table" and type(DB.log) == "table", "the saved table is made at the probe's ADDON_LOADED")
eq(DB.loads, 1, "and counts loads")
check(logHas("loaded (1 loads), LibShowcase r" .. currentMinor()), "the load line names the running LibShowcase")
check(SC and SC.owner == "LibShowcaseProbe", "its instance is made at ADDON_LOADED")

------------------------------------------------------------------------------
-- The commands
------------------------------------------------------------------------------
fp("ls")
check(logHas("/fp ls <command>:") and logHas("  names - "), "/fp ls lists the commands")

fp("ls pitch")
eq(WoW.cvars.test_cameraDynamicPitch, "1", "pitch: dynamic pitch on")
eq(WoW.cvars.CameraKeepCharacterCentered, "0", "  centring cleared")
fp("ls pitch off")
eq(WoW.cvars.test_cameraDynamicPitch, "0", "pitch off: put back")
eq(WoW.cvars.CameraKeepCharacterCentered, "1", "  centring too")

fp("ls nudge 1")
check(hasCall("CameraZoomIn(0)"), "nudge 1: the CameraZoomIn(0) nudge")
eq(WoW.cvars.test_cameraOverShoulder, "1.5", "  after the offset")
fp("ls restore")
eq(WoW.cvars.test_cameraOverShoulder, "0", "restore puts the offset back")

fp("ls show")
local win = T.window()
check(win and win:IsShown() and SC:IsActive(), "show: the presentation on the probe window")
check(not UIParent:IsShown(), "  with the UI hidden")
fp("ls show")
check(not win:IsShown(), "show again closes it")
ticks(0.1, 20)
WoW.flushTimers()
check(not SC:IsActive() and UIParent:IsShown(), "  and the presentation ends, the UI back")
check(logHas("type: /console test_cameraOverShoulder"), "  then the /console line to type is logged")

fp("ls show 2")
check(not win:IsShown(), "show N waits")
WoW.advance(2)
check(win:IsShown(), "  and opens it after N seconds")
fp("ls show")
ticks(0.1, 20)
WoW.flushTimers()

fp("ls invite")
check(win:IsShown() and not UIParent:IsShown(), "invite: the presentation, the UI hidden")
local d = StaticPopup_Show("PARTY_INVITE")
check(UIParent:IsShown() and SC:IsActive(), "  a dialog brings the UI back, the presentation kept")
check(logHas("onGameUIShown dialog"), "  and the probe logs why")
check(logHas("StaticPopup_Show PARTY_INVITE"), "every StaticPopup_Show is logged")
local special = CreateFrame("Frame", "LFGInvitePopup", UIParent)
StaticPopupSpecial_Show(special)
check(logHas("StaticPopupSpecial_Show LFGInvitePopup"), "  and every StaticPopupSpecial_Show, by frame name")
WoW.closeDialog(special)
WoW.flushTimers()
check(logHas("[PARTY_INVITE] dialog pool which=PARTY_INVITE: written SECURELY"), "  and, a frame later, how its `which` was written")
WoW.closeDialog(d)
fp("ls show")
ticks(0.1, 20)
WoW.flushTimers()

taintedBy = "SomeAddon"
local d2 = StaticPopup_Show("CONFIRM_SUMMON")
rawset(_G, "StaticPopup1", d2)
fp("ls dialogs")
check(logHas("[now] dialog 1 which=CONFIRM_SUMMON: TAINTED by SomeAddon"), "dialogs: a tainted write names the addon")
WoW.flushTimers()
WoW.closeDialog(d2)
rawset(_G, "StaticPopup1", nil)
taintedBy = nil
fp("ls dialogs")
check(logHas("[now] no shown dialog found"), "  and says when none is shown")

-- UnitAffectingCombat (in the 70959 dump): what #21 asks, true once combat starts.
rawset(_G, "UnitAffectingCombat", function(unit) return unit == "player" and WoW.affecting == true end)
WoW.affecting = true
fp("ls combat")
check(logHas("== combat: armed"), "combat: armed")
WoW.enterCombat()
check(logHas("in the handler InCombatLockdown() = false, UnitAffectingCombat(\"player\") = true"),
      "  REGEN_DISABLED runs unlocked; the client's combat flag is logged there (#21)")
WoW.advance(0.05)
check(logHas("SetUIVisibility(false) in combat: pcall true"), "  once locked, the UI is hidden")
WoW.advance(0.5)
check(logHas("SetUIVisibility(true) in combat: pcall true"), "  and shown again")
eq(T.combat().state, "done", "  the check is done")
WoW.leaveCombat()

WoW.readyCheck = { status = "waiting", left = 30 }
WoW.lootRolls = { [7] = 25000 }
fp("ls prompts")
check(logHas('GetReadyCheckStatus("player") -> "waiting"'), "prompts: every getter's returns")
check(logHas("GetLootRollTimeLeft(7) -> 25000"), "  one per active roll")
check(logHas("GetActiveLootRollIDs() -> {1=7}"), "  the roll IDs shown as their contents (the roll's ID), not an address")
WoW.readyCheck, WoW.lootRolls = nil, {}

WoW.cvars.UnitNameOwn = "1"
fp("ls names")
check(win:IsShown() and SC:IsActive(), "names: the presentation")
check(logHas("[before] UnitNameOwn = 1"), "  the name CVars listed before")
eq(WoW.cvars.UnitNameOwn, "0", "  and hidden")
eq(SC.opts.hideWorldNames, false, "  the option off again once Enter has read it")
fp("ls names")
ticks(0.1, 20)
WoW.advance(1.5)
eq(WoW.cvars.UnitNameOwn, "1", "names again: put back")
check(logHas("after the restore: every value as before"), "  and checked against the list before")
fp("ls names ui")
check(SC:IsOwner() and SC:IsGameUIHidden(), "names ui: camera OFF, the UI hidden")
fp("ls names")
WoW.advance(1.5)
check(not SC:IsOwner(), "  again: released")
fp("ls names list")
check(logHas("[now] UnitNameOwn = 1"), "names list: the values only")

fp("ls testcvar")
check(logHas("== testcvar"), "testcvar")
fp("ls rereg closure")
eq(type(WoW.internal.EXPERIMENTAL_CVAR_CONFIRMATION_NEEDED), "function", "rereg closure: a handler registered")
check(WoW.internal.EXPERIMENTAL_CVAR_CONFIRMATION_NEEDED ~= GameEvent.HandleExperimentalCVarConfirmationNeeded, "  a closure")
fp("ls rereg direct")
check(WoW.internal.EXPERIMENTAL_CVAR_CONFIRMATION_NEEDED == GameEvent.HandleExperimentalCVarConfirmationNeeded, "rereg direct: Blizzard's own")
fp("ls rereg none")
eq(WoW.internal.EXPERIMENTAL_CVAR_CONFIRMATION_NEEDED, nil, "rereg none: left unregistered")
eq(WoW.cvars.test_cameraOverShoulder, "0", "  the CVar at 0, so the typed 0.5 changes it")
fp("ls restore")

fp("ls taint")
check(logHas("GameTooltip shown=true: "), "taint: GameTooltip's fields")
fp("ls focus")
WoW.advance(3)
check(logHas("nothing under the mouse"), "focus: 3 s later, the frame under the mouse")
fp("ls next")
check(logHas("type: /console test_cameraOverShoulder 0.1"), "next: the line to type")

WoW.fire("ADDON_ACTION_BLOCKED", "LibShowcaseProbe", "SomeProtected()")
check(logHas("ADDON_ACTION_BLOCKED: LibShowcaseProbe SomeProtected()"), "a blocked action lands in the module's log")

------------------------------------------------------------------------------
-- The procedures, end to end
------------------------------------------------------------------------------
fp("steps ls pitch")
local rec = record("pitch")
check(rec and rec.status == "active", "/fp steps ls pitch starts it")
S.Next(); shoot()
eq(shots, 1, "pitch 1: a screenshot of the view before")
S.Run(); shoot()
eq(WoW.cvars.CameraKeepCharacterCentered, "0", "pitch 2: centring cleared")
eq(WoW.cvars.test_cameraDynamicPitch, "0", "  dynamic pitch untouched")
eq(shots, 2, "  a screenshot after the write")
S.Answer(true)
S.Run(); shoot()
eq(WoW.cvars.test_cameraDynamicPitch, "1", "pitch 4: dynamic pitch 1")
eq(shots, 3, "  a screenshot after it")
S.Answer(false)
S.Answer(true)
shoot()
eq(WoW.cvars.test_cameraDynamicPitch, "0", "pitch 7: put back")
eq(WoW.cvars.CameraKeepCharacterCentered, "1", "  centring too")
eq(shots, 4, "  a screenshot of the view restored")
S.Answer(true)
eq(rec.results[3].status .. "," .. rec.results[5].status .. "," .. rec.results[6].status, "yes,no,yes", "  every answer saved")
shots = 0   -- the procedures below count their own
eq(rec.status, "done", "the pitch procedure finishes")

fp("steps ls nudge")
rec = record("nudge")
S.Run(); eq(WoW.cvars.test_cameraOverShoulder, "1.4", "nudge 1: no nudge")
S.Answer(true)
eq(WoW.cvars.test_cameraOverShoulder, "0", "nudge 3: put back")
S.Run(); check(hasCall("CameraZoomIn(0)"), "nudge 4: with the nudge")
S.Answer(false)
eq(rec.status, "done", "the nudge procedure finishes")
eq(rec.results[2].status, "yes", "  each answer saved")

fp("steps ls combat")
rec = record("combat")
S.Run()
S.Poll()
eq(rec.at, 2, "combat 2: waits for the checks")
WoW.enterCombat()
WoW.advance(0.05); WoW.advance(0.5)
S.Poll()
eq(rec.results[2].status, "done", "  done once both calls ran")
check(tostring(rec.results[2].detail):find("done", 1, true), "  with what they did")
check(tostring(rec.results[2].detail):find("UnitAffectingCombat in the handler true", 1, true), "  and the client's combat flag in the handler (#21)")
WoW.leaveCombat()
S.Answer(true)
eq(rec.status, "done", "the combat procedure finishes")

-- No lockdown within the poll (10 s): the wait ends, saved as a FAIL.
fp("steps ls combat")
rec = record("combat")
S.Run()
WoW.fire("PLAYER_REGEN_DISABLED")             -- combat starts, the lockdown never comes
WoW.advance(11)
S.Poll()
eq(rec.results[2].check, "FAIL", "combat 2: no lockdown is a FAIL, not a completed measurement")
check(tostring(rec.results[2].checkDetail):find("no lockdown", 1, true), "  saying why")
S.Answer(false)
eq(rec.status, "done", "  the procedure still finishes")

fp("steps ls prompts")
rec = record("prompts")
WoW.readyCheck = { status = "waiting", left = 20 }
S.Next(); S.Run()
check(tostring(rec.results[2].detail):find("waiting", 1, true), "prompts 2: the returns saved on the step")
WoW.readyCheck = nil
S.Next()
eq(rec.status, "done", "the prompts procedure finishes (the last read on arrival)")

-- Another addon's showcase holds the lease: Open must say the presentation
-- did not start, as a FAIL (run #419), not "true".
local other = LibStub("LibShowcase-1.0"):New({ owner = "AnotherAddon" })
check(other:Enter(), "another addon presents")
fp("steps ls invite")
rec = record("invite")
S.Run()
eq(rec.results[1].check, "FAIL", "invite 1: a refused Enter is a FAIL")
check(logHas("NOT ready: another showcase holds the presentation: close it, then press Back and Open again"),
      "  and says why, and the way back the panel offers")
other:ForceRestore()
ticks(0.1, 20)
WoW.flushTimers()
-- A prompt already up: Enter starts the camera but the UI stays visible, so
-- no invite could bring it back. Also a FAIL (Codex, PR #44).
WoW.readyCheck = { status = "waiting", left = 30 }
S.Back(); S.Run()
eq(rec.results[1].check, "FAIL", "invite 1: the UI kept up by a pending prompt is a FAIL")
check(logHas("a dialog or prompt kept the UI up: answer or close it"), "  and says why")
WoW.readyCheck = nil
win:Hide()
ticks(0.1, 20)
WoW.flushTimers()
S.Back(); S.Run()
eq(rec.results[1].check, "PASS", "invite 1: Back, then Open, with nothing in the way starts it")
check(win:IsShown() and not UIParent:IsShown(), "invite 1: presenting")
S.Poll()
eq(rec.at, 2, "invite 2: waits for the dialog")
local d3 = StaticPopup_Show("GUILD_INVITE")
WoW.flushTimers()
S.Poll()
eq(rec.at, 3, "  done once the dialog brought the UI back")
S.Answer(true)
shoot()
eq(shots, 1, "invite 3: a screenshot")
WoW.closeDialog(d3)
S.Answer(true)
local hints = logCount("type: /console test_cameraOverShoulder")
S.Run()
check(not win:IsShown(), "invite 5: closed")
S.Poll()
eq(rec.at, 6, "invite 6: waits while the exit animation runs")
ticks(0.1, 20)
WoW.flushTimers()
S.Poll()
check(tostring(rec.results[6].detail):find("the presentation ended", 1, true), "  and saves that it ended")
eq(logCount("type: /console test_cameraOverShoulder"), hints, "  no /console hint in the middle of the procedure")
S.Answer(true)
eq(rec.status, "done", "the invite procedure finishes")
eq(rec.results[8].check, "PASS", "  no blocked action since it started")

-- #32 changed only the names procedure's functions: its rev went to 2, so a
-- run started before is stopped at /reload rather than resumed.
eq((FP.procedures["LibShowcaseProbe/names"].identity:match("^(%d+):")), "2", "the names procedure is rev 2")

WoW.cvars.UnitNameOwn = "1"
-- A one-off names check left open: the procedure's Hide refuses (a logged
-- error, the step stays) rather than closing it, and Retry works once closed.
fp("ls names")
eq(WoW.cvars.UnitNameOwn, "0", "a one-off names check is open")
local errorsBefore = #errors
fp("steps ls names")
rec = record("names")
S.Next(); S.Run()
eq(rec.at, 2, "names 2: refused while a names check is open")
eq(rec.results[2].errors, 1, "  as an error on the step")
eq(#errors, errorsBefore + 1, "  sent to the error handler")
eq(WoW.cvars.UnitNameOwn, "0", "  the open check is left as it was")
expectedErrors = 1
fp("ls names")
ticks(0.1, 20)
WoW.advance(1.5)
eq(WoW.cvars.UnitNameOwn, "1", "closed by hand")
local hints2 = logCount("type: /console test_cameraOverShoulder")
S.Run()
eq(WoW.cvars.UnitNameOwn, "0", "names 2: Retry hides them")
shoot()
eq(shots, 2, "  with a screenshot")
S.Answer(false)
S.Run()
S.Poll()
eq(rec.at, 5, "names 5: waits while the exit animation runs")
ticks(0.1, 20)
WoW.flushTimers()
S.Poll()
check(tostring(rec.results[5].detail):find("the presentation ended", 1, true), "  and saves that it ended")
eq(rec.results[6].check, "PASS", "names 6: every value back after the restore")
eq(logCount("[after (check)]"), 0, "  the check gives the run's verdict, no second read")
eq(logCount("type: /console test_cameraOverShoulder"), hints2, "  no /console hint in the middle of the procedure")
eq(rec.at, 7, "names 7: the /reload")
S.Next()
eq(rec.results[8].check, "PASS", "names 8: and after it")
eq(rec.status, "done", "the names procedure finishes")

fp("steps ls rereg")
rec = record("rereg")
S.Run(); eq(WoW.internal.EXPERIMENTAL_CVAR_CONFIRMATION_NEEDED, nil, "rereg 1: unregistered")
S.Answer(false)
S.Run(); check(WoW.internal.EXPERIMENTAL_CVAR_CONFIRMATION_NEEDED == GameEvent.HandleExperimentalCVarConfirmationNeeded, "rereg 3: Blizzard's own")
S.Answer(true)
S.Run(); eq(type(WoW.internal.EXPERIMENTAL_CVAR_CONFIRMATION_NEEDED), "function", "rereg 5: a closure")
S.Answer(true)
eq(rec.at, 8, "rereg 8: the /reload (the CVar put back on 7)")
S.Next()
eq(rec.status, "done", "the rereg procedure finishes")

-- #41: the target-lost click. UnitExists and IsTargetLoose are in the 70959 dump.
-- A trial that can't happen (no target, a soft one, the hide refused) keeps
-- its step for Retry, so no answer is saved for it (Codex, PR #50).
local hasTarget, loose = false, false
rawset(_G, "UnitExists", function(unit) return unit == "target" and hasTarget end)
rawset(_G, "IsTargetLoose", function() return loose end)
fp("steps ls sound")
rec = record("sound")
local errs = #errors
S.Run()
eq(rec.at, 1, "sound 1: no target, Ready keeps the step")
check(logHas("no target: click an NPC or player, then Retry"), "  and says why")
hasTarget, loose = true, true
S.Run()
eq(rec.at, 1, "sound 1: a soft target keeps it too")
loose = false
S.Run()
eq(rec.at, 2, "sound 1: a hard target goes on")
-- The Alt+Z control is observed (Codex, PR #50): a hide without a hard
-- target doesn't count, a hide with one then a show does.
-- A showcase's own hide and show never count (Codex, PR #50).
local other4 = LibStub("LibShowcase-1.0"):New({ owner = "AnotherAddon" })
check(other4:Enter(newWindow()) and not UIParent:IsShown(), "another addon's showcase hides the UI")
other4:ForceRestore(); ticks(0.1, 20); WoW.flushTimers()
S.Poll()
eq(rec.at, 2, "sound 2: a showcase's hide and show don't pass the control")
hasTarget = false
WoW.playerSetUIVisibility(false); hasTarget = true; WoW.playerSetUIVisibility(true)
S.Poll()
eq(rec.at, 2, "sound 2: Alt+Z without a hard target at the hide doesn't count")
check(logHas("no hard target when the UI hid"), "  and says so")
WoW.playerSetUIVisibility(false)
S.Poll()
eq(rec.at, 2, "sound 2: the hide alone isn't enough")
WoW.playerSetUIVisibility(true)
S.Poll()
eq(rec.at, 3, "sound 2: the hide with a hard target, then the show, completes it")
S.Answer(false)
eq(rec.results[3].check, "PASS", "sound 3: the answer is for a control that ran")
local other2 = LibStub("LibShowcase-1.0"):New({ owner = "AnotherAddon" })
other2:Enter()
S.Run()
eq(rec.at, 4, "sound 4: the hide refused (another showcase) keeps the step")
check(not win:IsShown(), "  its window closed again")
other2:ForceRestore(); ticks(0.1, 20); WoW.flushTimers()
S.Run()
expectedErrors = expectedErrors + (#errors - errs)
eq(#errors - errs, 3, "  three refusals, each sent to the error handler")
check(SC:IsActive() and SC:IsGameUIHidden() and not UIParent:IsShown(), "sound 4: Retry presents, the UI hidden")
check(tostring(rec.results[4].detail):find("target exists true, IsTargetLoose false, UI shown true", 1, true),
      "  the target read before the hide")
S.Answer(true)
S.Run()
ticks(0.1, 20)
WoW.flushTimers()
S.Poll()
check(tostring(rec.results[7].detail):find("the presentation ended", 1, true), "sound 7: the presentation ended")
S.Answer(true)
eq(rec.status, "done", "the sound procedure finishes")
check(tostring(rec.results[9].detail):find("target exists true", 1, true), "  reading the target again")
eq(rec.results[5].status, "yes", "  the answers saved")

-- #51: does the camera still follow after a presentation? ConsoleGetAllCommands
-- is in the 70959 dump; here it lists two camera CVars, a command and another.
WoW.cvars.cameraView, WoW.cvars.cameraSmoothStyle = "0", "4"
rawset(_G, "ConsoleGetAllCommands", function()
    return { { command = "cameraSmoothStyle", commandType = 0 }, { command = "cameraView", commandType = 0 },
             { command = "cameraZoomReset", commandType = 1 }, { command = "Sound_EnableSFX", commandType = 0 } }
end)
local function untilEnded()
    ticks(0.1, 20)
    WoW.flushTimers()
    S.Poll()
end
fp("steps ls follow")
rec = record("follow")
S.Next()
check(tostring(rec.results[2].detail):find("cameraView 0, cameraSmoothStyle 4", 1, true), "follow 2: the before snapshot")
eq(DB.follow.before.cameraSmoothStyle, "4", "  kept in the saved variables")
eq(DB.follow.before.Sound_EnableSFX, nil, "  camera CVars only")
-- A failed control: no trial can be measured, Open refuses (Codex, PR #52).
local errs2 = #errors
S.Answer(false)
S.Run()
eq(rec.at, 4, "follow 4: after a failed control, Open keeps the step")
check(not SC:IsActive(), "  and nothing presents")
check(logHas("the camera did not follow before this trial"), "  saying why")
-- The tester fixes the camera, then the control passes: the trial is
-- compared with the camera as it is now, not the start's (Codex, PR #52).
WoW.cvars.cameraSmoothStyle = "2"
S.Back(); S.Answer(true)
eq(DB.follow.trial.cameraSmoothStyle, "2", "follow 3: a passing control snapshots the camera for the trial")
-- Open refused by another showcase keeps the passing control for Retry.
local other3 = LibStub("LibShowcase-1.0"):New({ owner = "AnotherAddon" })
other3:Enter()
S.Run()
eq(rec.at, 4, "follow 4: another showcase holds the camera, Open keeps the step")
other3:ForceRestore(); ticks(0.1, 20); WoW.flushTimers()
-- A prompt that keeps the UI up refuses too: Escape could not end it.
WoW.readyCheck = { status = "waiting", left = 30 }
S.Run()
eq(rec.at, 4, "follow 4: the UI kept up by a prompt, Open keeps the step")
check(not win:IsShown(), "  its window closed again")
WoW.readyCheck = nil
ticks(0.1, 20); WoW.flushTimers()
S.Run()
check(SC:IsActive() and win:IsShown() and SC:IsGameUIHidden(), "follow 4: Retry with the control still good presents, the UI hidden")
S.Run(); untilEnded()
check(tostring(rec.results[6].detail):find("the presentation ended", 1, true), "follow 6: a normal exit")
eq(DB.follow.exit[1], "cameraView 0 -> 2", "follow 7: the view the exit leaves is named, and saved (2: #51)")
eq(#DB.follow.exit, 1, "  and only that: compared with the trial's camera, not the start's")
S.Answer(false)
-- Reset puts the view back and reads it back; one Open per control.
S.Run()
eq(WoW.cvars.cameraView, "0", "follow 9: Reset puts the view back")
eq(WoW.cvars.cameraSmoothStyle, "4", "  and the start's camera CVars")
S.Answer(true)
-- The Escape trial, ended another way: its comparison is refused.
S.Run()
win:Hide(); untilEnded()
eq(rec.at, 13, "follow 13: not ended by Escape, the comparison keeps the step")
check(logHas("the presentation did not end by Escape"), "  saying why")
S.Back(); S.Back(); S.Back(); S.Answer(true)
S.Run()
WoW.playerSetUIVisibility(true)
untilEnded()
eq(rec.at, 14, "follow 12: Escape ends it, then the comparison runs")
check(tostring(rec.results[13].detail):find("escape: ", 1, true), "follow 13: compared")
S.Answer(true)
S.Run(); S.Answer(true)
S.Run()
WoW.enterCombat(); WoW.leaveCombat()
untilEnded()
eq(rec.at, 20, "follow 18: combat ends it, then the comparison runs")
S.Answer(true)
S.Run(); S.Answer(true)
S.Run()
check(SC:IsActive(), "follow 23: presenting before the /reload")
S.Next()   -- the /reload
win:Hide(); untilEnded()
check(tostring(rec.results[25].detail):find("reload: ", 1, true), "follow 25: compared after the /reload")
-- A restore that doesn't read back keeps its step (Codex, PR #52).
local realSet = SetCVar
rawset(_G, "SetCVar", function(name, value) if name ~= "cameraSmoothStyle" then return realSet(name, value) end end)
WoW.cvars.cameraSmoothStyle = "0"
S.Answer(true)
eq(rec.at, 27, "follow 27: a CVar that won't go back keeps the step")
check(logHas("not put back: cameraSmoothStyle 0 (want 4)"), "  naming it")
rawset(_G, "SetCVar", realSet)
S.Run()
eq(WoW.cvars.cameraSmoothStyle, "4", "follow 27: Retry puts it back")
eq(rec.status, "done", "the follow procedure finishes")
expectedErrors = expectedErrors + (#errors - errs2)
eq(#errors - errs2, 5, "  five refusals, each sent to the error handler")
rawset(_G, "ConsoleGetAllCommands", nil)

-- #51's follow-up: back to the default view. C_CVar.GetCVarDefault is in the
-- 70959 dump; the default here is "0", the view left on 5.
local hadCVar = rawget(_G, "C_CVar")
rawset(_G, "C_CVar", { GetCVarDefault = function(name) return name == "cameraView" and "0" or nil end })
WoW.cvars.cameraView = "5"
fp("steps ls view")
rec = record("view")
check(tostring(rec.results[1].detail):find("start: cameraView 5 (default 0)", 1, true), "view 1: the view and its default read")
S.Answer(false)
S.Run()
eq(WoW.cvars.cameraView, "0", "view 3: the CVar written to its default")
check(tostring(rec.results[3].detail):find("SetCVar to the default 0 from 5", 1, true), "  and logged")
S.Answer(false)
WoW.cvars.cameraView = "5"
S.Run()
eq(WoW.camera.view, 0, "view 5: SetView with the default")
S.Answer(true)
eq(rec.at, 7, "view 7: the /reload")
S.Next()
check(tostring(rec.results[8].detail):find("reload: cameraView", 1, true), "view 8: read again after it")
S.Answer(true)
eq(rec.status, "done", "the view procedure finishes")
rawset(_G, "C_CVar", hadCVar)

-- #51's gamepad lead: a library write over a temp CVar. SetTempCVar,
-- RemoveTempCVar and GetCVarInfo are in the 70959 dump. The client's layering
-- is what the procedure measures; here a temp simply replaces the value and
-- its removal is recorded.
local removed = {}
rawset(_G, "C_CVar", {
    SetTempCVar = function(n, v) WoW.cvars[n] = v end,
    RemoveTempCVar = function(n) removed[#removed + 1] = n end,
    GetCVarInfo = function(n) return WoW.cvars[n] end,
})
WoW.cvars.CameraKeepCharacterCentered, WoW.cvars.CameraReduceUnexpectedMovement = "1", "0"
-- In gamepad mode the start values would be the temps: refused, Retry once
-- off it (Codex, PR #52). C_InputInterfaceStyle is in the 70959 dump.
local style = 1
rawset(_G, "C_InputInterfaceStyle", { GetCurrentStyle = function() return style end })
local errs3 = #errors
fp("steps ls tempcvar")
rec = record("tempcvar")
eq(rec.at, 1, "tempcvar 1: refused in gamepad mode")
check(logHas("gamepad mode is on: use the mouse and keyboard"), "  saying why")
eq(DB.temp and DB.temp.pending, nil, "  nothing saved as the start values")
style = 0
S.Run()
check(tostring(rec.results[1].detail):find("start: CameraKeepCharacterCentered=1 (info 1)", 1, true), "tempcvar 1: read, with GetCVarInfo")
S.Run(); S.Run()
-- Switched to gamepad mid-run: Remove refuses before touching the temps,
-- which would be Blizzard's now (Codex, PR #52).
style = 1
S.Run()
eq(rec.at, 4, "tempcvar 4: Remove refused in gamepad mode, the step stays")
eq(#removed, 0, "  nothing removed")
style = 0
S.Run()
expectedErrors = expectedErrors + (#errors - errs3)
rawset(_G, "C_InputInterfaceStyle", nil)
eq(#removed, 2, "tempcvar 2-4: the control, Base, Temp and Remove with no write between")
check(tostring(rec.results[4].detail):find("remove: ", 1, true), "  read after the removal")
S.Run()
eq(WoW.cvars.CameraKeepCharacterCentered .. WoW.cvars.CameraReduceUnexpectedMovement, "01", "tempcvar 5: the base values")
S.Run()
eq(WoW.cvars.CameraKeepCharacterCentered .. WoW.cvars.CameraReduceUnexpectedMovement, "10", "tempcvar 6: the gamepad's temp values")
S.Run()
eq(WoW.cvars.CameraKeepCharacterCentered .. WoW.cvars.CameraReduceUnexpectedMovement, "00", "tempcvar 7: the presentation's write")
S.Run()
eq(WoW.cvars.CameraKeepCharacterCentered .. WoW.cvars.CameraReduceUnexpectedMovement, "10", "tempcvar 8: restored to what was read under the temp")
S.Run()
eq(#removed, 4, "tempcvar 9: both temps removed")
S.Run()
check(SC:IsActive() and win:IsShown(), "tempcvar 10: a real presentation over the temp")
S.Run(); untilEnded()
check(tostring(rec.results[12].detail):find("the presentation ended", 1, true), "tempcvar 12: ended")
check(tostring(rec.results[13].detail):find("after presentation: CameraKeepCharacterCentered=1", 1, true), "tempcvar 13: read with the temp on")
S.Run()
eq(#removed, 6, "tempcvar 14: removed again")
eq(rec.at, 15, "tempcvar 15: the /reload")
S.Next()
eq(WoW.cvars.CameraKeepCharacterCentered .. WoW.cvars.CameraReduceUnexpectedMovement, "10", "tempcvar 17: put back as at the start")
eq(rec.status, "done", "the tempcvar procedure finishes")
eq(DB.temp.pending, nil, "  its start values cleared once put back")

-- Stopped after Base (Codex, PR #52): the start values stay, a new run keeps
-- them, and /fp ls tempback puts them back.
fp("steps ls tempcvar")
rec = record("tempcvar")
S.Run()
eq(WoW.cvars.CameraKeepCharacterCentered .. WoW.cvars.CameraReduceUnexpectedMovement, "01", "a new run's Base written")
fp("steps stop")
eq(DB.temp.pending.CameraKeepCharacterCentered .. DB.temp.pending.CameraReduceUnexpectedMovement, "10", "stopped: the start values kept")
fp("steps ls tempcvar")
check(logHas("keeping an earlier run's start values"), "a new run keeps them")
eq(DB.temp.pending.CameraKeepCharacterCentered .. DB.temp.pending.CameraReduceUnexpectedMovement, "10", "  not the Base write's")
fp("steps stop")
-- In gamepad mode the put-back is refused: removing the temps would take
-- Blizzard's own away (Codex, PR #52).
local errs4 = #errors
rawset(_G, "C_InputInterfaceStyle", { GetCurrentStyle = function() return 1 end })
fp("ls tempback")
check(logHas("tempback: gamepad mode is on"), "/fp ls tempback refuses in gamepad mode")
check(DB.temp.pending ~= nil, "  and keeps the start values")
rawset(_G, "C_InputInterfaceStyle", nil)
expectedErrors = expectedErrors + (#errors - errs4)
fp("ls tempback")
eq(WoW.cvars.CameraKeepCharacterCentered .. WoW.cvars.CameraReduceUnexpectedMovement, "10", "/fp ls tempback puts them back")
eq(DB.temp.pending, nil, "  and clears them")
fp("ls tempback")
check(logHas("tempback: nothing to put back"), "  a second time, nothing to do")
-- The older probe's `orig`, left even by a finished run, is never trusted:
-- a new run drops it and records its own start values (Codex, PR #52).
DB.temp.orig = { CameraKeepCharacterCentered = "0", CameraReduceUnexpectedMovement = "1" }
fp("ls tempback")
eq(WoW.cvars.CameraKeepCharacterCentered .. WoW.cvars.CameraReduceUnexpectedMovement, "10", "tempback ignores the older probe's orig")
fp("steps ls tempcvar")
check(logHas("dropped an older probe's start values"), "a new run drops it")
eq(DB.temp.orig, nil, "  gone")
eq(DB.temp.pending.CameraKeepCharacterCentered .. DB.temp.pending.CameraReduceUnexpectedMovement, "10", "  its own start values recorded")
fp("steps stop")
fp("ls tempback")
rawset(_G, "C_CVar", hadCVar)

-- The release check. The stub's input style (C_InputInterfaceStyle, in the
-- 70959 dump) is put back for its gamepad part.
rawset(_G, "C_InputInterfaceStyle", { GetCurrentStyle = function() return WoW.inputStyle end })
WoW.sex = 3
WoW.cvars.cameraYawMoveSpeed = "180"
fp("steps ls release")
rec = record("release")
local shots0 = shots
S.Run()
check(tostring(rec.results[1].detail):find("sex 3, shoulder offset", 1, true), "release 1: presenting, the race and sex logged")
eq(rec.at, 2, "release 2: waits for the camera to settle (Codex, PR #58)")
S.Poll()
eq(rec.at, 2, "  still waiting mid-entry, so no screenshot yet")
eq(shots, shots0, "  none taken")
ticks(0.1, 20); S.Poll(); shoot(); S.Poll()
eq(shots, shots0 + 1, "  one once it settled")
S.Answer(true)
S.Run(); untilEnded()
eq(rec.at, 6, "release 5: ended")
-- Another speed, read back; abandoned, it is put back (Codex, PR #58).
S.Run()
eq(WoW.cvars.cameraYawMoveSpeed, "360", "release 6: the turn speed doubled")
check(SC:IsActive(), "  presenting again")
fp("steps stop")
eq(WoW.cvars.cameraYawMoveSpeed, "180", "stopped mid-trial: the turn speed put back")
ticks(0.1, 20); WoW.flushTimers()
check(not SC:IsActive(), "  and the presentation closed")
WoW.cvars.cameraYawMoveSpeed = "300"
fp("steps ls release")
rec = record("release")
S.Run(); ticks(0.1, 20); S.Poll(); shoot(); S.Poll(); S.Answer(true); S.Run(); untilEnded()
S.Run()
eq(WoW.cvars.cameraYawMoveSpeed, "150", "release 6: a fast setting is halved, so the change is always twice")
S.Answer(true)
S.Run(); untilEnded()
eq(WoW.cvars.cameraYawMoveSpeed, "300", "release 8: the turn speed put back")
WoW.cvars.cameraYawMoveSpeed = "180"
-- #21; the handler is disarmed when the wait is left.
S.Run()
S.Back()
eq(rec.at, 10, "release 11: Back from the combat wait")
local tried = logCount("in a later REGEN_DISABLED handler")
WoW.enterCombat()
eq(logCount("in a later REGEN_DISABLED handler"), tried, "  a pull after leaving it: the handler was disarmed")
WoW.leaveCombat()
S.Run()
WoW.enterCombat()
S.Poll()
eq(rec.results[11].check, "PASS", "release 11: a later REGEN_DISABLED handler's Enter and HideGameUI refused")
check(not SC:IsActive() and UIParent:IsShown(), "  nothing presented")
WoW.leaveCombat()
S.Answer(true)
-- #40: a dialog that isn't the countdown doesn't start the clock; Done before
-- 61 s leaves the hide untried (Codex, PR #58).
local hides = 0
S.Run()
StaticPopup_Show("PARTY_INVITE"); WoW.flushTimers()
for _, d in ipairs(WoW.dialogs) do WoW.closeDialog(d) end
S.Poll()
eq(rec.at, 14, "release 14: a dialog alone doesn't start the countdown clock")
-- A countdown in the same frame as that dialog's reveal: the reveal is the
-- dialog's, not the countdown's (Codex, PR #58). Past 61 s it still waits.
WoW.fire("START_PLAYER_COUNTDOWN", "Player-1-00000001", 90, 90, true, "Leader")
check(logHas("it brought the UI back false"), "release 14: a countdown after a same-frame dialog reveal didn't bring the UI back")
WoW.advance(62)
S.Poll()
eq(rec.at, 14, "  so the wait goes on past 61 s")
S.Next()   -- Done
check(tostring(rec.results[15].detail):find("not measured", 1, true), "release 15: Done: not measured")
eq(rec.results[15].check, "FAIL", "  saved as such")
-- The cut-short trial disarmed the countdown: Back to Open arms a new one.
-- While that first countdown is still open, Open can't hide the UI, so it
-- refuses (Codex, PR #58); once it is cancelled, Open hides it.
S.Back(); S.Back(); S.Back()
eq(rec.at, 13, "  Back to Open")
local errs5 = #errors
S.Run()
eq(rec.at, 13, "release 13: the UI kept up by the open countdown, Open refuses")
expectedErrors = expectedErrors + (#errors - errs5)
WoW.fire("CANCEL_PLAYER_COUNTDOWN", "Player-1-00000001", true)
S.Run()
check(SC:IsGameUIHidden() and not UIParent:IsShown(), "release 13: Open hides the UI")
WoW.fire("START_PLAYER_COUNTDOWN", "Player-1-00000001", 90, 90, true, "Leader")
check(logHas("it brought the UI back true"), "  and this countdown brought it back")
WoW.advance(62)
S.Poll()
eq(rec.results[15].check, "PASS", "release 15: HideGameUI 61 s into a 90 s countdown is refused")
S.Run(); untilEnded()
WoW.fire("CANCEL_PLAYER_COUNTDOWN", "Player-1-00000001", true)
-- #54: a centring write during Enter is a FAIL check (Codex, PR #58).
S.Run()
check(tostring(rec.results[18].detail):find("centring 1/0", 1, true), "release 18: the centring read on mouse and keyboard")
WoW.gamepadMode(true)
local writeOne = true
win:HookScript("OnShow", function() if writeOne then SetCVar("CameraKeepCharacterCentered", "1") end end)
S.Run()
eq(rec.results[19].check, "FAIL", "release 19: a centring write during Enter is a FAIL")
writeOne = false
S.Run(); untilEnded()
S.Back(); S.Back(); S.Back()
S.Run()
eq(rec.results[19].check, "PASS", "release 19: no centring write by Enter in gamepad mode")
S.Run(); untilEnded()
WoW.gamepadMode(false)
S.Run()
eq(rec.status, "done", "the release procedure finishes")
eq(rec.results[22].check, "PASS", "release 22: the centring CVars as before")
-- Done pressed mid-entry takes no framing shot (Codex, PR #58).
WoW.advance(5)
fp("steps ls release")
rec = record("release")
local shots1 = shots
S.Run(); S.Next(); shoot()
eq(shots, shots1, "release 2: Done mid-entry takes no screenshot")
fp("steps stop")
win:Hide(); ticks(0.1, 20); WoW.flushTimers()
-- A new run can't pass on the last run's measurements (Codex, PR #58): every
-- part skipped, its verdicts read "not measured".
WoW.advance(5)
fp("steps ls release")
rec = record("release")
for _ = 1, 20 do S.Skip() end
eq(rec.at, 22, "a second release run, every part skipped")
S.Run()
eq(rec.results[22].check, "FAIL", "  the gamepad comparison is not measured")
check(tostring(rec.results[22].checkDetail):find("not measured", 1, true), "  and says so")
eq(rec.results[15].check, "FAIL", "  nor the countdown")
check(tostring(rec.results[15].detail):find("not measured", 1, true), "  which says so")
rawset(_G, "C_InputInterfaceStyle", nil)
WoW.sex = 2

-- #59: the framing candidates on a female Skyborne (UnitRace's third return:
-- 95). Each writes zoom * factor1 + factor2 and takes a screenshot.
WoW.race, WoW.sex = { "High Order Skyborne", "Skyborne", 95 }, 3
fp("steps ls framing")
rec = record("framing")
local shotsF = shots
-- Mounted, or in gamepad mode, Open refuses (Codex, PR #61).
local errs7 = #errors
WoW.mounted = true
S.Run()
eq(rec.at, 1, "framing 1: refused while mounted")
WoW.mounted = false
rawset(_G, "C_InputInterfaceStyle", { GetCurrentStyle = function() return 1 end })
S.Run()
eq(rec.at, 1, "framing 1: refused in gamepad mode")
rawset(_G, "C_InputInterfaceStyle", nil)
check(not SC:IsActive(), "  and nothing presents")
S.Run(); ticks(0.1, 20); S.Poll()
check(tostring(rec.results[2].detail):find("race Skyborne (95), sex 3, zoom", 1, true), "framing 2: the race, sex and zoom read once settled")
local z = LibStub("LibShowcase-1.0").state.cam.enterToZoom
S.Run(); shoot()
check(math.abs(tonumber(WoW.cvars.test_cameraOverShoulder) - (z * 0.361 - 0.1654)) < 1e-6, "framing 3: A, today's pair")
S.Run(); shoot()
check(math.abs(tonumber(WoW.cvars.test_cameraOverShoulder) - (z * 0.3177 + 0.0683)) < 1e-6, "framing 4: B, the Blood Elf pair")
S.Run(); shoot(); S.Run(); shoot()
check(math.abs(tonumber(WoW.cvars.test_cameraOverShoulder) - (z * 0.329 + 0.025)) < 1e-6, "framing 6: D, the Night Elf pair")
eq(shots, shotsF + 4, "  a screenshot each")
S.Answer(true)
S.Run(); untilEnded()
eq(rec.status, "done", "the framing procedure finishes")
eq(WoW.cvars.test_cameraOverShoulder, "0", "  the offset back with the presentation")
-- A second run with the wait's Done pressed mid-entry: candidate A refuses,
-- not reusing the first run's measurement (Codex, PR #61).
WoW.advance(5)
fp("steps ls framing")
rec = record("framing")
S.Run(); S.Next()
local before = WoW.cvars.test_cameraOverShoulder
S.Run()
eq(rec.at, 3, "framing 3: Done mid-entry, candidate A refuses")
eq(WoW.cvars.test_cameraOverShoulder, before, "  and writes no offset")
fp("steps stop")
win:Hide(); ticks(0.1, 20); WoW.flushTimers()
expectedErrors = expectedErrors + (#errors - errs7)
WoW.race, WoW.sex = { "Human", "Human", 1 }, 2

-- #39's premise: one full turn timed at 90 and at 360.
WoW.cvars.cameraYawMoveSpeed = "180"
fp("steps ls orbitspeed")
rec = record("orbitspeed")
S.Run()
eq(WoW.cvars.cameraYawMoveSpeed, "90", "orbitspeed 1: the turn speed at 90")
check(hasCall("MoveViewLeftStart(0.1)"), "  the camera turning at a fixed speed")
-- Stopped mid-turn: the camera stops and the turn speed goes back.
WoW.calls = {}
fp("steps stop")
check(hasCall("MoveViewLeftStop()"), "stopped mid-turn: the camera stops")
eq(WoW.cvars.cameraYawMoveSpeed, "180", "  and the turn speed is put back")
fp("steps ls orbitspeed")
rec = record("orbitspeed")
S.Run()
WoW.advance(40); S.Run()
check(tostring(rec.results[2].detail):find("one turn in 40.0 s", 1, true), "orbitspeed 2: the turn timed")
S.Run()
eq(WoW.cvars.cameraYawMoveSpeed, "360", "orbitspeed 3: the turn speed at 360")
WoW.advance(10); S.Run()
eq(rec.status, "done", "the orbitspeed procedure finishes")
check(tostring(rec.results[5].detail):find("ratio 4.00: scales", 1, true), "orbitspeed 5: a ratio of 4 reads as scaling")
eq(WoW.cvars.cameraYawMoveSpeed, "180", "  the turn speed put back")
-- Between the turns the player's turn speed is back (Codex, PR #58).
WoW.advance(5)
fp("steps ls orbitspeed")
rec = record("orbitspeed")
S.Run(); WoW.advance(40); S.Run()
eq(WoW.cvars.cameraYawMoveSpeed, "180", "orbitspeed 2: the turn speed back between the turns")
-- A turn left early is dropped: Back from its Turned, Skip its Start, and
-- Turned refuses instead of timing the abandoned start (Codex, PR #58).
S.Run()
S.Back()
S.Skip()
local errs6 = #errors
WoW.advance(10); S.Run()
eq(rec.at, 4, "orbitspeed 4: Turned without its own Start refuses")
check(logHas("this turn was not started"), "  saying so")
expectedErrors = expectedErrors + (#errors - errs6)
fp("steps stop")
-- A new run with its turns skipped doesn't reuse the last run's timings.
WoW.advance(5)
fp("steps ls orbitspeed")
rec = record("orbitspeed")
for _ = 1, 4 do S.Skip() end
eq(rec.status, "done", "an orbitspeed run with both turns skipped")
check(tostring(rec.results[5].detail):find("not measured: both turns must be timed in this run", 1, true),
      "  is not measured, whatever an earlier run timed")

-- #51, saved view 5: the reporter's ResetView(5), then the library's view
-- calls, each read back with the saved views that differ from their default.
-- ResetView, SaveView, SetView and C_CVar.GetCVarDefault are in the 70959 dump.
local hadCVar2 = rawget(_G, "C_CVar")
local defaults = { cameraView = "2", cameraDistanceE = "15", cameraPitchE = "10", cameraDistanceD = "15" }
rawset(_G, "C_CVar", { GetCVarDefault = function(name) return defaults[name] end })
WoW.cvars.cameraView, WoW.cvars.cameraDistanceE, WoW.cvars.cameraPitchE = "5", "8.979999", "10.000000"
WoW.cvars.cameraDistanceD = "15"
local errs4 = #errors
local style2 = 1
rawset(_G, "C_InputInterfaceStyle", { GetCurrentStyle = function() return style2 end })
fp("steps ls savedview")
rec = record("savedview")
S.Next()
eq(rec.at, 2, "savedview 2: refused in gamepad mode")
style2 = 0
WoW.cvars.cameraSmoothStyle = "0"
S.Run()
eq(rec.at, 2, "savedview 2: refused on Never (0)")
check(logHas("Camera Following Style is 0 (Never adjust camera), which never follows"), "  saying why")
WoW.cvars.cameraSmoothStyle = "2"
-- r12's login repair not yet run for a db: it would undo a /reload on view 5
-- (Codex, PR #62).
LibShowcaseProbeDB.LibShowcaseViewRepaired = nil
S.Run()
eq(rec.at, 2, "savedview 2: refused while the login repair is pending")
check(logHas("the library's login repair (#51) hasn't run yet for LibShowcaseProbe"), "  naming the instance")
LibShowcaseProbeDB.LibShowcaseViewRepaired = true
-- As if r12's repair had run at this login: off view 5, the flag set. The
-- procedure gets stuck on its own (Codex, PR #62).
WoW.cvars.cameraView = "2"
S.Run()
local start = tostring(rec.results[2].detail)
check(start:find("start: cameraView 2", 1, true), "savedview 2: the view read")
check(start:find("view 5: distance 8.979999 (default 15)", 1, true), "  and saved view 5's non-default distance")
check(not start:find("pitch", 1, true) and not start:find("view 4", 1, true), "  only what differs from the default")
check(start:find("(3 of 15 readable)", 1, true), "  with how many GetCVar sees")
local from = #WoW.calls
S.Run()
eq(WoW.calls[from + 1], "SaveView(5)", "savedview 3: stuck, SaveView(5)")
eq(WoW.cvars.cameraView, "5", "  then SetView(5), whatever the start")
S.Answer(false)
WoW.camera.savedViews[5] = 12
S.Run()
eq(WoW.camera.savedViews[5], nil, "savedview 5: ResetView(5)")
check(tostring(rec.results[5].detail):find("after ResetView(5): cameraView 5", 1, true), "  on view 5")
S.Answer(true)
S.Next()   -- the /reload
check(tostring(rec.results[8].detail):find("reload after ResetView(5): ", 1, true), "savedview 8: read after the /reload")
S.Answer(false)
S.Run()
eq(WoW.cvars.cameraView, "2", "savedview 10: SetView(2)")
S.Answer(true)
from = #WoW.calls
S.Run()
eq(WoW.calls[from + 1], "SaveView(5)", "savedview 12: Enter's SaveView(5)")
eq(WoW.calls[from + 2], "SetView(2)", "  then SetView(2)")
check(tostring(rec.results[12].detail):find("after SaveView(5), SetView(2):", 1, true), "  both named")
S.Answer(true)
S.Run()
eq(WoW.cvars.cameraView, "5", "savedview 14: the exit's SetView(5)")
S.Answer(false)
S.Next()
check(tostring(rec.results[17].detail):find("reload on view 5: cameraView 5", 1, true), "savedview 17: read after the /reload")
S.Answer(false)
S.Run()
eq(WoW.cvars.cameraView, "2", "savedview 19: back on view 2")
S.Answer(true)
S.Next()
S.Answer(true)
eq(rec.status, "done", "the savedview procedure finishes")
eq(WoW.camera.savedViews[5], nil, "  its cleanup reset saved view 5")
eq(WoW.cvars.cameraView, "2", "  on view 2")
expectedErrors = expectedErrors + (#errors - errs4)
eq(#errors - errs4, 3, "  three refusals: gamepad mode, Never, the pending repair")
WoW.cvars.cameraSmoothStyle = "4"
rawset(_G, "C_CVar", hadCVar2)
rawset(_G, "C_InputInterfaceStyle", nil)
WoW.cvars.cameraDistanceE, WoW.cvars.cameraPitchE, WoW.cvars.cameraDistanceD = nil, nil, nil

-- #51, the way out of saved view 5: three candidates, each from the exit's
-- stuck state (SaveView(5), SetView(5)).
local errs5 = #errors
WoW.cvars.cameraSmoothStyle, WoW.cvars.cameraView = "2", "5"
fp("steps ls viewfix")
rec = record("viewfix")
S.Next()
eq(rec.at, 2, "viewfix 2: refused on view 5")
check(logHas("on view 5 already"), "  saying why")
WoW.cvars.cameraView = "3"
S.Run()
eq(LibShowcaseProbeDB.viewfix.view, "3", "viewfix 2: the start's own view kept")
local function stuck(i)
    local from = #WoW.calls
    WoW.camera.zoom = 9
    S.Run()
    eq(WoW.calls[from + 1], "SaveView(5)", ("viewfix %d: stuck, SaveView(5)"):format(i))
    eq(WoW.cvars.cameraView, "5", "  then SetView(5)")
    S.Answer(false)
end
local function settled(i)
    eq(rec.at, i, ("viewfix %d: waiting for the camera to settle"):format(i))
    WoW.advance(3); S.Poll()
end
-- A: ResetView(5).
stuck(3)
WoW.camera.savedViews[5] = 9
S.Run()
eq(WoW.camera.savedViews[5], nil, "viewfix 5: ResetView(5)")
check(tostring(rec.results[5].detail):find("reset (from view 5, zoom 9)", 1, true), "  read, with the state before")
settled(6)
check(tostring(rec.results[6].detail):find("settled: zoom 9 (before the button 9), cameraView 5", 1, true), "  the settled zoom read")
S.Answer(false); S.Answer(true); S.Next(); S.Answer(true)
-- B: the CVar only.
stuck(12)
local from = #WoW.calls
S.Run()
eq(WoW.cvars.cameraView, "3", "viewfix 14: the CVar written back to the start's view")
local setViews = 0
for i = from + 1, #WoW.calls do if WoW.calls[i]:find("^SetView") then setViews = setViews + 1 end end
eq(setViews, 0, "  with no SetView")
settled(15)
S.Answer(true); S.Answer(true); S.Next(); S.Answer(false)
-- C: SetView, then the zoom read just before the button put back: Get stuck
-- read 9, the tester zoomed out to 12, SetView leaves 4 (Codex, PR #62).
stuck(21)
WoW.camera.zoom = 12
local realSetView = SetView
rawset(_G, "SetView", function(slot) realSetView(slot); WoW.camera.zoom = 4 end)
S.Run()
rawset(_G, "SetView", realSetView)
eq(WoW.cvars.cameraView, "3", "viewfix 23: SetView to the start's view")
eq(WoW.camera.zoom, 12, "  and the zoom from just before the button put back, not Get stuck's")
settled(24)
check(tostring(rec.results[24].detail):find("settled: zoom 12 (before the button 12), cameraView 3", 1, true), "  the settled zoom read")
S.Answer(false); S.Answer(true); S.Next(); S.Answer(true)
eq(rec.status, "done", "the viewfix procedure finishes")
eq(WoW.cvars.cameraView, "3", "  back on the start's view")
eq(WoW.camera.savedViews[5], nil, "  saved view 5 reset")
expectedErrors = expectedErrors + (#errors - errs5)
eq(#errors - errs5, 1, "  one refusal, view 5 at the start")
WoW.cvars.cameraSmoothStyle = "4"

-- The r12 release check (#51): a real presentation's exit on Only when moving
-- and on Always, the login repair, view 3.
local errs6 = #errors
WoW.cvars.cameraSmoothStyle, WoW.cvars.cameraView = "2", "3"
WoW.camera.zoom = 12
fp("steps ls r12view")
rec = record("r12view")
S.Next()
S.Run()
eq(rec.at, 2, "r12view 2: refused on Always where Only when moving is asked")
check(logHas("Camera Following Style is 2 (Always adjust camera): set it to Only when moving"), "  saying why")
-- `back`: the view the client comes back on after the /reload (the trial's
-- own, 3, unless given). The expectation is the saved one, so a different
-- view fails (Codex, PR #64).
local function exitPart(first, styleName, back)
    S.Run()
    check(SC:IsActive(), ("r12view %d: presenting on %s"):format(first, styleName))
    S.Run()   -- Close
    untilEnded()
    WoW.advance(3); S.Poll()
    local r = rec.results[first + 2]
    check(tostring(r.detail):find("ended on cameraView 3 (own 3), zoom 12 (at Open 12)", 1, true),
        ("r12view %d: the exit ended on the own view at the zoom of Open"):format(first + 2))
    eq(r.check, "PASS", "  PASS")
    S.Answer(true); S.Answer(true)
    eq(LibShowcaseProbeDB.r12 and LibShowcaseProbeDB.r12.view, "3", "  the expected view saved")
    if back then WoW.cvars.cameraView = back end
    S.Next()   -- the /reload
    local r8 = rec.results[first + 6]
    if back then
        eq(r8.check, "FAIL", ("r12view %d: back on view %s after the /reload: FAIL"):format(first + 6, back))
        check(tostring(r8.detail):find("cameraView " .. back .. " (want 3)", 1, true), "  against the saved view")
        WoW.cvars.cameraView = "3"
    else
        eq(r8.check, "PASS", ("r12view %d: still the own view after the /reload"):format(first + 6))
    end
    S.Answer(true)
end
WoW.cvars.cameraSmoothStyle = "4"
exitPart(2, "Only when moving")
WoW.cvars.cameraSmoothStyle = "2"
exitPart(10, "Always", "2")
-- The login repair, through the probe's own db.
LibShowcaseProbeDB.LibShowcaseViewRepaired = true
S.Run()
eq(WoW.cvars.cameraView, "5", "r12view 18: stuck on view 5")
eq(LibShowcaseProbeDB.LibShowcaseViewRepaired, nil, "  the probe's repair flag cleared")
S.Answer(false)
WoW.fire("PLAYER_LOGIN")   -- the /reload's login, then the read
S.Next()
eq(WoW.cvars.cameraView, "2", "r12view 21: the login repair moved it to view 2")
eq(rec.results[21].check, "PASS", "  PASS, with the flag set")
S.Answer(true)
-- View 3.
S.Run()
eq(WoW.cvars.cameraView, "3", "r12view 23: SetView(3)")
S.Answer(true)
S.Next()
eq(rec.results[26].check, "PASS", "r12view 26: still view 3 after the /reload")
S.Answer(true)
eq(rec.status, "done", "the r12view procedure finishes")
eq(WoW.cvars.cameraView, "2", "  back on view 2")
expectedErrors = expectedErrors + (#errors - errs6)
eq(#errors - errs6, 1, "  one refusal, the wrong style")
-- The expectation missing after the /reload (a run started before this
-- check saved it): FAIL, never a pass.
WoW.cvars.cameraView, WoW.cvars.cameraSmoothStyle = "3", "4"
fp("steps ls r12view")
rec = record("r12view")
S.Next(); S.Run(); S.Run(); untilEnded(); WoW.advance(3); S.Poll()
S.Answer(true); S.Answer(true)
LibShowcaseProbeDB.r12 = nil
S.Next()   -- the /reload
eq(rec.results[8].check, "FAIL", "r12view 8: no saved expectation: FAIL")
check(tostring(rec.results[8].detail):find("want missing", 1, true), "  saying so")
fp("steps stop")

-- The r14 release check (#66, #72): castAware from the player's own view 4,
-- a cast, Close: on view 2, nothing saved into view 4.
local errs7 = #errors
WoW.cvars.cameraSmoothStyle, WoW.cvars.cameraView = "4", "3"
WoW.camera.zoom = 12
fp("steps ls castview")
rec = record("castview")
S.Next()
check(tostring(rec.results[2].detail):find("Only when moving, starting on cameraView 3", 1, true), "castview 2: the start read")
eq(LibShowcaseProbeDB.r13.from, "3", "  the start's view saved")
S.Run()
eq(WoW.cvars.cameraView, "4", "castview 3: on the new view 4")
local view4 = WoW.camera.savedViews[4]
S.Run()
check(SC:IsActive() and SC.opts.castAware == true, "castview 4: presenting, castAware on")
local from = #WoW.calls
ticks(0.1, 20); S.Poll()
eq(rec.results[5].check, "PASS", "castview 5: settled, nothing saved into view 4")
for i = from + 1, #WoW.calls do check(WoW.calls[i] ~= "SaveView(4)", "  no SaveView(4)") end
S.Poll()
eq(rec.at, 6, "castview 6: waiting for a cast")
WoW.fire("UNIT_SPELLCAST_START", "player")
WoW.flushTimers(); S.Poll()
eq(rec.results[6].check, "PASS", "castview 6: the cast took the reset swing")
check(tostring(rec.results[6].detail):find("mode castReset, cameraView 2", 1, true), "  from view 2")
WoW.fire("UNIT_SPELLCAST_STOP", "player")
S.Run()   -- Close
untilEnded()
WoW.advance(3); S.Poll()
eq(rec.results[8].check, "PASS", "castview 8: the exit ended on view 2 at the zoom of Open")
check(tostring(rec.results[8].detail):find("ended on cameraView 2 (want 2, not castAware's 4), zoom 12 (at Open 12)", 1, true), "  read")
eq(SC.opts.castAware, false, "  castAware off again")
eq(WoW.camera.savedViews[4], view4, "  view 4 untouched by the presentation")
S.Answer(true); S.Answer(true)
S.Next()   -- the /reload
eq(rec.results[12].check, "PASS", "castview 12: still view 2 after the /reload")
S.Answer(true)
eq(rec.status, "done", "the castview procedure finishes")
eq(WoW.cvars.cameraView, "3", "  back on the start's view")
eq(WoW.camera.savedViews[4], nil, "  view 4 reset to the default")
eq(#errors - errs7, 0, "  no refusal")
-- Done by hand before a wait's read: its check fails, never another step's
-- PASS (Codex, PR #71).
local function castviewToOpen()
    WoW.cvars.cameraView = "3"
    fp("steps ls castview")
    rec = record("castview")
    S.Next(); S.Run(); S.Run()
end
castviewToOpen()
ticks(0.1, 20); S.Poll()
eq(rec.results[5].check, "PASS", "castview 5: settled")
S.DoneByHand()   -- the cast step, without a cast
eq(rec.results[6].check, "FAIL", "castview 6: Done before a cast: FAIL, not the settle's PASS")
check(tostring(rec.results[6].checkDetail):find("cast: not observed", 1, true), "  saying so")
S.Run()          -- Close
S.DoneByHand()   -- the exit step, before its sample
eq(rec.results[8].check, "FAIL", "castview 8: Done before the exit's read: FAIL")
eq(SC.opts.castAware, false, "  leaving the exit wait by Done turns castAware off")
fp("steps stop")   -- on the framing question
untilEnded()
check(not SC:IsActive(), "  the presentation ended")
fp("ls show")
check(not LibStub("LibShowcase-1.0").eventFrame:IsEventRegistered("UNIT_SPELLCAST_START"),
    "  Stop on the framing question after it: a later /fp ls show has no cast events")
SC:ForceRestore("test")
untilEnded()
-- Close skipped, the exit wait timed out: the presentation closes there, so
-- the framing question has no showcase left open (Codex, PR #71).
castviewToOpen()
ticks(0.1, 20); S.Poll()
S.DoneByHand()   -- the cast
S.Skip()         -- Close
check(SC:IsActive(), "castview: Close skipped, still presenting")
WoW.advance(21); S.Poll()
eq(rec.results[8].status, "timeout", "castview 8: the exit wait times out")
eq(SC.opts.castAware, false, "  castAware off")
untilEnded()
check(not SC:IsActive() and not SC:IsOwner(), "  the presentation closed, the lease given back")
check(UIParent:IsShown(), "  the game UI shown")
fp("steps stop")
-- Stopped mid-trial: the presentation closes, castAware off; a later
-- ordinary presentation isn't cast-aware (Codex, PR #71).
castviewToOpen()
check(SC:IsActive() and SC.opts.castAware, "castview: presenting, castAware on")
fp("steps stop")
eq(SC.opts.castAware, false, "  Stop: castAware off")
untilEnded()
check(not SC:IsActive(), "  the presentation closed")
fp("ls show")
check(SC:IsActive(), "  a later /fp ls show presents")
check(not LibStub("LibShowcase-1.0").eventFrame:IsEventRegistered("UNIT_SPELLCAST_START"), "  without cast events")
SC:ForceRestore("test")
untilEnded()
-- A run with no trial: the /reload read has no expectation, even though an
-- earlier run saved one (Codex, PR #71).
WoW.cvars.cameraView = "2"
fp("steps ls castview")
rec = record("castview")
S.Next(); S.Run()
for _ = 1, 5 do S.Skip() end   -- Open, the settle, the cast, Close, the exit
S.Answer(true); S.Answer(true)
S.Next()   -- the /reload
eq(rec.results[12].check, "FAIL", "castview 12: no trial in this run: FAIL, not an earlier run's PASS")
check(tostring(rec.results[12].detail):find("want missing", 1, true), "  saying so")
fp("steps stop")
-- The end goes to view 2 when the start was view 4 (run #601).
WoW.cvars.cameraView = "4"
fp("steps ls castview")
rec = record("castview")
S.Next(); S.Run(); S.Run(); ticks(0.1, 20); S.Poll()
WoW.fire("UNIT_SPELLCAST_START", "player"); WoW.flushTimers(); S.Poll()
WoW.fire("UNIT_SPELLCAST_STOP", "player")
S.Run(); untilEnded(); WoW.advance(3); S.Poll()
S.Answer(true); S.Answer(false); S.Next(); S.Answer(false)
eq(rec.status, "done", "castview from view 4 finishes")
eq(WoW.cvars.cameraView, "2", "  on view 2, not back on view 4")

-- Does view 4 follow (#66, after run #601).
local errs8 = #errors
WoW.cvars.cameraSmoothStyle, WoW.cvars.cameraView = "4", "3"
fp("steps ls view4")
rec = record("view4")
S.Next()
S.Run()
eq(WoW.cvars.cameraView, "2", "view4 3: the control on view 2")
S.Answer(true)
S.Run()
eq(WoW.camera.savedViews[4], nil, "view4 5: view 4 at its default")
eq(WoW.cvars.cameraView, "4", "  on view 4")
S.Answer(true); S.Next()
eq(rec.results[8].check, "PASS", "view4 8: still view 4 after the /reload")
S.Answer(true)
S.Run()
check(WoW.camera.savedViews[4] ~= nil and WoW.cvars.cameraView == "4", "view4 10: view 4 saved from view 2, on it")
check(hasCall("SetView(2)") and hasCall("SaveView(4)"), "  SetView(2), SaveView(4), SetView(4)")
S.Answer(false); S.Next()
eq(rec.results[13].check, "PASS", "view4 13: still view 4 after the /reload")
S.Answer(false)
eq(rec.status, "done", "the view4 procedure finishes")
eq(WoW.camera.savedViews[4], nil, "  view 4 reset")
eq(WoW.cvars.cameraView, "2", "  back on view 2")
eq(#errors - errs8, 0, "  no refusal")
-- A second run with the saved setup skipped: its read can't borrow the
-- first run's setup (Codex, PR #71).
fp("steps ls view4")
rec = record("view4")
S.Next(); S.Run(); S.Answer(true)
S.Run(); S.Answer(true); S.Next(); S.Answer(true)
S.Skip()   -- the saved-view setup
S.Answer(false); S.Next()
eq(rec.results[13].check, "FAIL", "view4 13: the saved setup skipped in this run: FAIL")
check(tostring(rec.results[13].detail):find("set nil", 1, true), "  no setup recorded in this run")
fp("steps stop")

-- Can view 4 be cleared, and does a cleared view 4 follow (#75).
do
    local errs9 = #errors
    local had = rawget(_G, "C_CVar")
    local sets = {}
    rawset(_G, "C_CVar", {
        SetCVar = function(name, value) sets[#sets + 1] = name .. "=" .. tostring(value); return true end,
        GetCVarInfo = function(name) return nil end,
        GetCVarDefault = function() return nil end,
    })
    WoW.cvars.cameraSmoothStyle, WoW.cvars.cameraView = "4", "3"
    WoW.camera.savedViews[4] = 9
    fp("steps ls view4clear")
    rec = record("view4clear")
    S.Next()
    check(tostring(rec.results[2].detail):find("start: cameraView 3; cameraDistanceD: GetCVar", 1, true), "view4clear 2: view 4's CVars read")
    S.Run()
    eq(WoW.cvars.cameraView, "2", "view4clear 3: the control on view 2")
    S.Answer(true)
    S.Run()
    eq(WoW.camera.savedViews[4], nil, "view4clear 5: ResetView(4)")
    eq(table.concat(sets, ","), "cameraDistanceD=nil,cameraPitchD=nil,cameraYawD=nil", "  each CVar set with no value")
    check(tostring(rec.results[5].detail):find("C_CVar.SetCVar(cameraYawD) -> true", 1, true), "  each result logged")
    S.Next()   -- the /reload
    check(tostring(rec.results[7].detail):find("after the /reload: cameraView 2", 1, true), "view4clear 7: read after the /reload")
    S.Run()
    eq(WoW.cvars.cameraView, "4", "view4clear 8: on view 4")
    S.Answer(true); S.Next()
    eq(rec.results[11].check, "PASS", "view4clear 11: still view 4 after the /reload, a clear attempted in this run")
    check(tostring(rec.results[11].detail):find("setters accepted 3 of 3", 1, true), "  with the setters' answers")
    S.Answer(true)
    eq(rec.status, "done", "the view4clear procedure finishes")
    eq(WoW.cvars.cameraView, "2", "  back on view 2")
    eq(#errors - errs9, 0, "  no refusal")
    -- A second run with the clear skipped: the read can't borrow the first's.
    fp("steps ls view4clear")
    rec = record("view4clear")
    S.Next(); S.Run(); S.Answer(true)
    S.Skip()   -- the clear
    S.Next(); S.Next(); S.Run(); S.Answer(false); S.Next()
    eq(rec.results[11].check, "FAIL", "view4clear 11: no clear in this run: FAIL")
    fp("steps stop")
    -- Setters that refuse (MEASURED run #611: nil) are reported as such.
    C_CVar.SetCVar = function() return nil end
    fp("steps ls view4clear")
    rec = record("view4clear")
    S.Next(); S.Run(); S.Answer(true); S.Run()
    check(tostring(rec.results[5].detail):find("C_CVar.SetCVar(cameraDistanceD) -> nil", 1, true), "view4clear 5: a setter's nil logged")
    S.Next(); S.Next(); S.Run(); S.Answer(false); S.Next()
    check(tostring(rec.results[11].detail):find("setters accepted 0 of 3", 1, true), "view4clear 11: none accepted, said so")
    fp("steps stop")
    -- A refused start, then skipped: an earlier run's marker doesn't survive.
    LibShowcaseProbeDB.view4clear = { attempted = true, accepted = 3 }
    WoW.cvars.cameraSmoothStyle = "0"
    fp("steps ls view4clear")
    rec = record("view4clear")
    S.Next()
    eq(rec.at, 2, "view4clear 2: refused on Never")
    eq(LibShowcaseProbeDB.view4clear.attempted, nil, "  the earlier run's marker already gone")
    WoW.cvars.cameraSmoothStyle = "4"
    S.Skip(); S.Run(); S.Answer(true); S.Skip(); S.Next(); S.Next(); S.Run(); S.Answer(false); S.Next()
    eq(rec.results[11].check, "FAIL", "view4clear 11: start and clear skipped: FAIL")
    fp("steps stop")
    rawset(_G, "C_CVar", had)
end
-- The r15 release check (#75): no view written on a following style.
do
    local errs10 = #errors
    WoW.cvars.cameraSmoothStyle, WoW.cvars.cameraView = "4", "3"
    WoW.camera.zoom = 12
    fp("steps ls r15check")
    rec = record("r15check")
    S.Next()
    local loaded = select(2, LibStub:GetLibrary("LibShowcase-1.0"))   -- 15 or later (#81: 16)
    check(tostring(rec.results[2].detail):find("MINOR " .. loaded .. ", Only when moving, on cameraView 3", 1, true),
          "r15check 2: the start read")
    S.Run()
    check(SC:IsActive() and SC.opts.castAware, "r15check 3: presenting, castAware on")
    ticks(0.1, 20)
    WoW.fire("UNIT_SPELLCAST_START", "player"); WoW.flushTimers(); S.Poll()
    eq(rec.results[4].check, "PASS", "r15check 4: the cast took the reset swing")
    WoW.fire("UNIT_SPELLCAST_STOP", "player"); ticks(0.1, 5)
    S.Run()   -- Close
    untilEnded(); WoW.advance(3); S.Poll()
    eq(rec.results[6].check, "PASS", "r15check 6: the exit on view 3 at the zoom of Open, no SaveView")
    check(tostring(rec.results[6].detail):find("SaveView calls 0 (want 0)", 1, true), "  counted")
    eq(SC.opts.castAware, false, "  castAware off again")
    S.Answer(true); S.Answer(true)
    S.Next()   -- the /reload
    eq(rec.results[10].check, "PASS", "r15check 10: still view 3 after the /reload")
    S.Answer(true)
    -- Part 2: Portal Roulette's own castAware presentation, a cast in it.
    local PR = LibStub("LibShowcase-1.0"):New({ owner = "PortalRoulette", castAware = true })
    local function consumerCast(save)
        check(PR:Enter(), "  Portal Roulette presents")
        ticks(0.1, 20)
        if save then SaveView(4) end
        WoW.fire("UNIT_SPELLCAST_START", "player"); WoW.flushTimers()
        WoW.fire("UNIT_SPELLCAST_STOP", "player"); ticks(0.1, 5)
        PR:Exit("cast"); ticks(0.1, 6)
    end
    S.Run()   -- Arm
    consumerCast()
    S.Run()   -- Done
    eq(rec.results[13].check, "PASS", "r15check 13: a cast in Portal Roulette's castAware presentation, no SaveView")
    check(tostring(rec.results[13].detail):find("owner PortalRoulette, castAware true, mode castReset", 1, true), "  the cast seen there")
    -- A SaveView during it: FAIL.
    S.Back(); S.Back(); S.Run(); consumerCast(true); S.Run()
    eq(rec.results[13].check, "FAIL", "r15check 13: a SaveView during the consumer's presentation: FAIL")
    check(tostring(rec.results[13].detail):find("1 (want 0), last into 4", 1, true), "  saying which")
    -- No cast seen (the wheel's cinematic camera off, say): zero saves pass nothing (Codex, PR #78).
    S.Back(); S.Back(); S.Run(); S.Run()
    eq(rec.results[13].check, "FAIL", "r15check 13: no cast seen: FAIL, not zero saves' PASS")
    check(tostring(rec.results[13].detail):find("none seen", 1, true), "  saying so")
    -- A cast outside any presentation: FAIL.
    S.Back(); S.Back(); S.Run()
    WoW.fire("UNIT_SPELLCAST_START", "player"); WoW.flushTimers()
    WoW.fire("UNIT_SPELLCAST_STOP", "player")
    S.Run()
    eq(rec.results[13].check, "FAIL", "r15check 13: a cast outside a presentation: FAIL")
    check(tostring(rec.results[13].detail):find("presenting false", 1, true), "  saying so")
    S.Answer(true); S.Answer(true)
    -- Part 3: Never.
    WoW.cvars.cameraSmoothStyle = "0"
    S.Run()
    check(SC:IsActive(), "r15check 16: presenting on Never")
    S.Run()   -- Close
    untilEnded(); WoW.advance(3); S.Poll()
    eq(rec.results[18].check, "PASS", "r15check 18: Never: exactly one SaveView, the snap-back, cameraView back")
    -- Back to Open, reopened, Done before the new exit is read: the earlier
    -- pass doesn't carry over (Codex, PR #78).
    S.Back(); S.Back(); S.Back()
    eq(rec.at, 16, "  back on Open")
    S.Run(); S.Run()   -- Open, Close
    S.DoneByHand()
    eq(rec.results[18].check, "FAIL", "r15check 18: reopened, Done before the read: FAIL, not the earlier PASS")
    untilEnded()
    -- A refused Open (the style), then skipped: the exit has nothing to score.
    S.Back(); S.Back(); S.Back()
    WoW.cvars.cameraSmoothStyle = "4"
    S.Run()
    eq(rec.at, 16, "  Open refused on a following style")
    S.Skip(); S.Skip(); WoW.advance(3); S.Poll()
    eq(rec.results[18].check, "FAIL", "r15check 18: Open refused, skipped: FAIL, no presentation opened")
    check(tostring(rec.results[18].detail):find("no presentation opened in this attempt", 1, true), "  saying so")
    -- A passing Never trial, then Back to Open and Open skipped (and Close):
    -- the earlier attempt's open, view and save don't stand in (Codex, PR #78).
    S.Back(); S.Back(); S.Back()
    WoW.cvars.cameraSmoothStyle = "0"
    S.Run(); S.Run(); untilEnded(); WoW.advance(3); S.Poll()
    eq(rec.results[18].check, "PASS", "r15check 18: a Never trial passes again")
    S.Back(); S.Back(); S.Back()
    eq(rec.at, 16, "  back on Open")
    S.Skip(); S.Skip(); WoW.advance(3); S.Poll()
    eq(rec.results[18].check, "FAIL", "r15check 18: Open skipped after a pass: FAIL, the earlier attempt doesn't stand in")
    S.Answer(true)
    WoW.cvars.cameraSmoothStyle = "4"
    S.Run()
    eq(rec.status, "done", "the r15check procedure finishes")
    eq(WoW.cvars.cameraView, "2", "  on view 2")
    eq(#errors - errs10, 1, "  one refusal, on purpose")
    -- A new run in the same session, Open skipped: part 1's exit can't be
    -- scored against the earlier run's Open (Codex, PR #78).
    WoW.cvars.cameraView = "3"
    fp("steps ls r15check")
    rec = record("r15check")
    S.Next(); S.Skip(); S.Skip(); S.Skip(); WoW.advance(3); S.Poll()
    eq(rec.results[6].check, "FAIL", "r15check 6: a new run with Open skipped: FAIL")
    fp("steps stop")
end
-- The saved log keeps 2000 lines (the probe's MAX_LOG) and drops its oldest
-- tenth past that, which the whole walk now exceeds: before it can, the ERROR
-- lines are counted and every line checked for a stray | (the client reads
-- "|x" as an escape and drops it, GlassChat #55), then the log is cleared.
local loggedErrors, stray = 0, nil
local function checkpointLog()
    check(#DB.log < 2000, "the saved log hasn't trimmed before its checkpoint: " .. #DB.log .. " lines")
    loggedErrors = loggedErrors + logCount("ERROR")
    for _, l in ipairs(DB.log) do if WoW.StrayPipe(l) then stray = stray or l end end
    fp("ls clear")
end
checkpointLog()

-- The r16 release check (#81): keepLiftedScale, at a UI scale under 1.
do
    local errs16 = #errors
    UIParent:SetScale(0.7)
    fp("steps ls r16check")
    rec = record("r16check")
    S.Next()
    local loaded = select(2, LibStub:GetLibrary("LibShowcase-1.0"))
    check(tostring(rec.results[2].detail):find("MINOR " .. loaded .. ", UIParent's effective scale 0.7000", 1, true),
          "r16check 2: the start read")
    eq(rec.results[3].check, "PASS", "r16check 3: every trial of the drop's rule passes")
    check(tostring(rec.results[3].detail):find("7 of 7 trials passed", 1, true), "  all seven")
    eq(#DB.r16.trials, 7, "  each trial saved")
    eq(SC.opts.keepLiftedScale, false, "  keepLiftedScale back off")
    check(not SC:IsOwner(), "  nothing left lifted, the lease free")
    -- A drop refused (left lifted): those trials FAIL, though a frame already
    -- at the wanted scale reads it (Codex, PR #84).
    S.Back()
    SC.Drop = function() return false end
    S.Run()
    SC.Drop = nil
    local L = LibStub("LibShowcase-1.0")
    L.impl.DropAll(); L.impl.MaybeRelease()
    eq(rec.results[3].check, "FAIL", "r16check 3: drops refused: FAIL")
    check(tostring(rec.results[3].detail):find("2 of 7 trials passed", 1, true), "  only the two premises pass")
    check(DB.r16.trials[7]:find("^FAIL ignoring its parent's scale") and DB.r16.trials[7]:find("NOT PUT BACK", 1, true),
          "  the trial whose values would pass says why it doesn't")
    check(not SC:IsOwner(), "  cleaned up")
    S.Back(); S.Run()
    eq(rec.results[3].check, "PASS", "r16check 3: measured again, every trial passes")
    check(DB.r16.trials[7]:find("; IsIgnoringParentScale: before the lift true, lifted true, after the drop true", 1, true),
          "  the ignoring trial reports the flag at each stage (run #599's FAIL)")
    eq(rec.at, 4, "  on Arm")
    -- No AltStable: Arm refuses.
    S.Run()
    eq(rec.at, 4, "r16check 4: Arm refused without AltStable")
    check(logHas("AltStable isn't loaded on this character"), "  saying why")
    -- AltStable loaded, its sheet not made yet (a fresh login): Arm works,
    -- and the sheet is found when it first appears (Codex, PR #84).
    rawset(_G, "AltStableConfig", { scale = 1.4 })
    S.Run()
    eq(rec.at, 5, "r16check 4: armed before the sheet exists")
    check(tostring(rec.results[4].detail):find("(no sheet yet), AltStable's setting 1.4000", 1, true), "  saying so")
    ticks(0.1, 5); S.Poll()
    eq(rec.at, 5, "  waiting, no sheet")
    local sheet = CreateFrame("Frame", "AltStableSheet", UIParent)
    rawset(_G, "AltStableSheet", sheet)
    local AS = LibStub("LibShowcase-1.0"):New({ owner = "AltStable" })
    -- `whileLifted`: the scale AltStable sets once lifted (its fade's end,
    -- or its Options), nil to leave the lifted one.
    local function present(whileLifted, beforeExit)
        sheet:SetScale(1.4)          -- at rest under UIParent
        check(AS:Enter(sheet), "  AltStable presents")
        S.Poll()
        if whileLifted then sheet:SetScale(whileLifted) end
        ticks(0.1, 20); S.Poll()
        if beforeExit then beforeExit() end
        AS:Exit("closed")
        untilEnded()
        sheet.SetScale = nil
    end
    -- Not opted in, the scale changed while lifted (AltStable before #594:
    -- the fade ends on its setting alone): the recorded 1.4 comes back.
    present(1.4)
    eq(rec.results[5].check, "PASS", "r16check 5: AltStable's sheet back at the recorded scale")
    check(tostring(rec.results[5].detail):find("lifted by AltStable, keepLiftedScale false: dropped at 1.4000 (want 1.4000"
          .. ": the scale recorded at the lift; the other rule 2.0000)", 1, true), "  saying so")
    check(tostring(rec.results[5].detail):find("lifted at 0.9800, 1.4000 at the drop; before the lift (no sheet yet)", 1, true),
          "  and what it read")
    eq(rec.status, "done", "the r16check procedure finishes")
    -- A new run, to Arm.
    local function rearm()
        fp("steps ls r16check")
        rec = record("r16check")
        S.Next(); S.Run()
        eq(rec.at, 5, "  armed again")
    end
    -- Opted in: the lifted size is the target.
    rearm()
    AS.opts.keepLiftedScale = true
    present(1.4)
    eq(rec.results[5].check, "PASS", "r16check 5: opted in, the lifted size kept")
    check(tostring(rec.results[5].detail):find("keepLiftedScale true: dropped at 2.0000 (want 2.0000", 1, true),
          "  1.4 over 0.7")
    AS.opts.keepLiftedScale = false
    -- Nothing changed it while lifted (the fade off, or AltStable#594's fade
    -- ending at the lifted scale): both rules give 1.4, INCONCLUSIVE (Codex, PR #84).
    rearm()
    present(nil)
    eq(rec.results[5].check, "FAIL", "r16check 5: the scale unchanged while lifted: not a pass")
    check(tostring(rec.results[5].detail):find("INCONCLUSIVE, the two rules give the same scale (the scale didn't change", 1, true),
          "  INCONCLUSIVE, saying why")
    check(tostring(rec.results[5].detail):find("change AltStable's scale in its Options while presented", 1, true), "  and what to do")
    -- The scale read at the drop, not at the last poll (Codex, PR #84).
    local L16 = LibStub("LibShowcase-1.0")
    local function closeNow(whileLifted, final)
        sheet:SetScale(1.4)
        check(AS:Enter(sheet), "  AltStable presents")
        local lifted = sheet:GetScale()
        ticks(0.1, 20); S.Poll()
        if whileLifted then sheet:SetScale(whileLifted); ticks(0.1, 20); S.Poll() end
        sheet:SetScale(final == "lifted" and lifted or final)
        AS:Exit("closed")            -- no poll since the last change
        check(not L16.impl.FindLift(sheet), "  dropped inside Exit, before any poll")
        untilEnded()
    end
    -- Changed and closed between two polls: a PASS, read at the drop.
    rearm()
    closeNow(nil, 1.4)
    eq(rec.results[5].check, "PASS", "r16check 5: changed and closed between two polls: read at the drop")
    check(tostring(rec.results[5].detail):find("1.4000 at the drop", 1, true), "  the final scale")
    -- A change a poll saw, undone before the close: both rules agree at the
    -- drop, INCONCLUSIVE, not a PASS.
    rearm()
    closeNow(1.4, "lifted")
    eq(rec.results[5].check, "FAIL", "r16check 5: a change undone before the close: not a pass")
    check(tostring(rec.results[5].detail):find("INCONCLUSIVE", 1, true), "  INCONCLUSIVE")
    -- A drop that lands on another scale: FAIL. The sheet's own field
    -- shadows its SetScale method, so the drop's write lands at 2.
    rearm()
    present(1.4, function()
        local method = getmetatable(sheet).__index.SetScale
        sheet.SetScale = function(self) return method(self, 2) end
    end)
    eq(rec.results[5].check, "FAIL", "r16check 5: a sheet not at the recorded scale: FAIL")
    check(not tostring(rec.results[5].detail):find("INCONCLUSIVE", 1, true), "  a real FAIL")
    -- Arm, then nothing presented: the wait doesn't pass on its own.
    rearm()
    ticks(0.1, 10); S.Poll()
    eq(rec.at, 5, "r16check 5: still waiting without a presentation")
    eq(#errors - errs16, 1, "  one refusal, on purpose")
    -- Below MINOR 16: the start refuses.
    local realGet = LibStub.GetLibrary
    LibStub.GetLibrary = function(self, major, silent)
        local L, m = realGet(self, major, silent)
        if major == "LibShowcase-1.0" then return L, 15 end
        return L, m
    end
    fp("steps ls r16check")
    rec = record("r16check")
    S.Next()
    eq(rec.at, 2, "r16check 2: refused under MINOR 16")
    check(logHas("the loaded library is MINOR 15; this check needs 16"), "  saying why")
    LibStub.GetLibrary = realGet
    fp("steps stop")
    rawset(_G, "AltStableSheet", nil); rawset(_G, "AltStableConfig", nil)
    UIParent:SetScale(1)
end
-- Below MINOR 14: the start refuses.
do
    local realGet = LibStub.GetLibrary
    LibStub.GetLibrary = function(self, major, silent)
        local L, m = realGet(self, major, silent)
        if major == "LibShowcase-1.0" then return L, 13 end
        return L, m
    end
    fp("steps ls castview")
    rec = record("castview")
    S.Next()
    eq(rec.at, 2, "castview 2: refused under MINOR 13")
    check(logHas("the loaded library is MINOR 13; this check needs 14"), "  saying why")
    LibStub.GetLibrary = realGet
    expectedErrors = expectedErrors + (#errors - errs7)
    fp("steps stop")
end

------------------------------------------------------------------------------
-- Nothing went wrong, nothing went to chat, the log clears in place
------------------------------------------------------------------------------
checkpointLog()
eq(loggedErrors, expectedErrors, "no command or step logged an error but the refusals on purpose")
eq(#errors, expectedErrors, "nothing else reached the error handler" .. (errors[2] and (": " .. errors[2]) or ""))
eq(#WoW.chat, 0, "nothing went to chat" .. (WoW.chat[1] and (": " .. WoW.chat[1]) or ""))
eq(stray, nil, "no stray | in any saved line")
local log = DB.log
fp("ls clear")
check(DB.log == log, "clear empties the saved log in place")
eq(#DB.log, 1, "leaving the one line after it")
check(DB.log[1] and DB.log[1]:find("log cleared", 1, true), "which is that one")

-- Every widget method the probe, the library and the host called exists on
-- this client, for that widget type.
Kit.checkMethods()

done("test_probe")
