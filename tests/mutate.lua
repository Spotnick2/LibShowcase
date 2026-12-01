-- mutate.lua: mutation-test the suite (CLAUDE.md; EMBEDDED-LIBRARIES §8).
-- Each mutation breaks one rule in a copy of LibShowcase.lua; the suite must
-- then go red. A mutation the suite survives is a rule no test enforces.
--
-- Not a test_*.lua file, so run.ps1 doesn't run it. From the repo root:
--   & 'C:\Program Files (x86)\Lua\5.1\lua.exe' tests\mutate.lua [filter]

local LUA = arg[-1]
local filter = arg[1]

local function read(path)
    local f = assert(io.open(path, "rb"))
    local s = f:read("*a")
    f:close()
    return (s:gsub("\r\n", "\n"))
end

-- { name, { { from, to }, ... } }: plain-text substitutions, each matching once.
local M = {
    -- Dispatch at call time (§5.2)
    { "hook captures an implementation", {
        { 'hooksecurefunc("SetUIVisibility", function(visible) return lib.impl.OnSetUIVisibility(visible) end)',
          'local captured = lib.impl.OnSetUIVisibility\n    hooksecurefunc("SetUIVisibility", function(visible) return captured(visible) end)' } } },
    { "OnUpdate captures an implementation", {
        { 'lib.animFrame:SetScript("OnUpdate", function(_, elapsed) return lib.impl.OnUpdate(elapsed) end)',
          'local captured = lib.impl.OnUpdate\n    lib.animFrame:SetScript("OnUpdate", function(_, elapsed) return captured(elapsed) end)' } } },
    { "OnEvent captures an implementation", {
        { 'lib.eventFrame:SetScript("OnEvent", function(_, event, ...) return lib.impl.OnEvent(event, ...) end)',
          'local captured = lib.impl.OnEvent\n    lib.eventFrame:SetScript("OnEvent", function(_, event, ...) return captured(event, ...) end)' } } },
    { "StaticPopup_Show hook captures an implementation", {
        { 'hooksecurefunc("StaticPopup_Show", function() lib.impl.OnStaticPopupShow() end)',
          'local captured = lib.impl.OnStaticPopupShow\n        hooksecurefunc("StaticPopup_Show", function() captured() end)' } } },
    { "StaticPopupSpecial_Show hook captures an implementation", {
        { 'hooksecurefunc("StaticPopupSpecial_Show", function() lib.impl.OnStaticPopupSpecialShow() end)',
          'local captured = lib.impl.OnStaticPopupSpecialShow\n        hooksecurefunc("StaticPopupSpecial_Show", function() captured() end)' } } },
    { "a method captures an implementation", {
        { "        lib.methods[name] = function(self, ...)\n            lib.impl.Check(self, name)\n            return lib.impl[name](self, ...)",
          "        local captured = lib.impl[name]\n        lib.methods[name] = function(self, ...)\n            lib.impl.Check(self, name)\n            return captured(self, ...)" } } },
    { "an older copy's timer target removed", { { "function I.UnsuppressPopup()\nend\n", "" } } },
    { "methods replaced on upgrade", { { "    if lib.methods[name] == nil then\n", "    if true then\n" } } },
    -- Reuse tables in place (§5.1)
    { "a public table replaced", { { "lib.CENTRING_CVARS = fill(lib.CENTRING_CVARS or {}, {", "lib.CENTRING_CVARS = fill({}, {" } } },
    { "the shared state replaced", { { "lib.state = lib.state or {}", "lib.state = {}" } } },
    { "the instance registry replaced", { { "lib.instances = lib.instances or {}", "lib.instances = {}" } } },
    { "the frames rebuilt", { { "if not lib.animFrame then", "if true then" } } },
    { "events registered again", { { "    if not lib.events[ev] then\n        lib.events[ev] = true\n        lib.eventFrame:RegisterEvent(ev)",
                                     "    if true then\n        lib.events[ev] = true\n        lib.eventFrame:RegisterEvent(ev)" } } },
    { "reveal events registered again", { { "    if not lib.events[ev] then\n        lib.events[ev] = true\n        pcall(",
                                            "    if true then\n        lib.events[ev] = true\n        pcall(" } } },
    { "the hook installed again", { { "if not lib.hooked.SetUIVisibility and type(hooksecurefunc)", "if type(hooksecurefunc)" } } },
    { "the dialog hook installed again", { { "if not lib.hooked.StaticPopup_Show and ", "if " } } },
    { "the special-dialog hook installed again", { { "if not lib.hooked.StaticPopupSpecial_Show and ", "if " } } },
    -- Narrow migration (§5.4), the marker (§5.6)
    { "migration overwrites options", { { "        if dst[k] == nil then\n            dst[k] = type(v)", "        if true then\n            dst[k] = type(v)" } } },
    { "the marker is not checked", { { "    if lib.ready ~= active then\n", "    if false then\n" } } },
    -- The lease
    { "the lease is always granted", { { "    if st.owner == nil then st.owner = inst end\n    return st.owner == inst",
                                         "    st.owner = inst\n    return true" } } },
    { "Enter ignores another owner", { { '    if st.owner ~= nil and st.owner ~= inst then return false, "busy" end\n    local cam = st.cam',
                                          '    local cam = st.cam' } } },
    { "an Acquired lease lapses when idle", { { "if st.owner ~= nil and not st.explicit and I.Idle() then", "if st.owner ~= nil and I.Idle() then" } } },
    { "the lease ignores lifts", { { " and #st.lifts == 0\n", "\n" } } },
    { "the lease ignores the exit animation", { { "return not st.cam.active and not st.uiHidden", "return not st.uiHidden" } } },
    { "non-owners may restore", { { "function I.ForceRestore(inst, reason)\n    if not I.IsOwner(inst) then return false end",
                                    "function I.ForceRestore(inst, reason)" } } },
    { "Release does not restore", { { '    st.explicit = false\n    I.Restore(inst, "release")', '    st.explicit = false\n    st.owner = nil' } } },
    -- Combat
    { "Enter allowed in combat", { { '    if InCombat() then return false, "combat" end\n    if not I.IsSupported()', '    if not I.IsSupported()' } } },
    { "protected frames dropped in combat", { { "    if Locked() and IsProtectedFrame(frame) then\n        rec.deferred = true",
                                                "    if false then\n        rec.deferred = true" } } },
    { "a protected frame lifted in combat", { { "    if InCombat() and IsProtectedFrame(frame) then\n        I.MaybeRelease()",
                                                "    if false then\n        I.MaybeRelease()" } } },
    { "no drop at PLAYER_REGEN_ENABLED", { { "        I.DropDeferred()\n", "" } } },
    { "combat start does not restore", { { 'if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_LOGOUT"', 'if event == "PLAYER_LOGOUT"' } } },
    { "the owner is not told", { { "        I.Notify(inst, event == \"PLAYER_REGEN_DISABLED\" and \"combat\"", "        I.Notify(nil, event == \"PLAYER_REGEN_DISABLED\" and \"combat\"" } } },
    -- The UI and lifts
    { "the UI flag cleared after the re-show", { { "    st.uiHidden, st.showOwed = false, nil\n    if not shown and type(SetUIVisibility) == \"function\" then pcall(SetUIVisibility, true) end",
                                                   "    if not shown and type(SetUIVisibility) == \"function\" then pcall(SetUIVisibility, true) end\n    st.uiHidden, st.showOwed = false, nil" } } },
    { "no exit when the consumer ignores Escape", { { '    if st.cam.active and st.cam.mode ~= "exit" then I.Exit(inst, "ui-shown") end\n', "" } } },
    { "GameTooltip not lifted", { { '    if GameTooltip then I.Lift(inst, GameTooltip, "TOOLTIP") end\n', "" } } },
    { "a second lift saves the lifted state", { { "    if I.FindLift(frame) then return true end\n", "" } } },
    { "scale not compensated", { { '    if type(eff) == "number" then pcall(frame.SetScale, frame, eff) end\n', "" } } },
    -- The scale a drop puts back (#81)
    { "drop always puts back the recorded scale", { { "    local scale = I.DropScale(rec)                -- while still lifted\n",
                                                       "    local scale = rec.scale or 1\n" } } },
    { "keepLiftedScale ignored", { { "    if not (opts and opts.keepLiftedScale == true)\n       or ", "    if " } } },
    { "keepLiftedScale on by default", { { "    keepLiftedScale = false,\n", "    keepLiftedScale = true,\n" } } },
    { "the lifted scale not recorded", { { "    if frame.GetScale then rec.liftedScale = frame:GetScale() end\n", "" } } },
    { "drop rescales a frame nothing changed", { { "       or not frame.GetScale or frame:GetScale() == rec.liftedScale then",
                                                    "       or not frame.GetScale then" } } },
    { "drop rescales GameTooltip", { { " or frame == GameTooltip\n", "\n" } } },
    { "drop rescales an older copy's record", { { "       or rec.liftedScale == nil or frame == GameTooltip", "       or frame == GameTooltip" } } },
    { "drop scale read after the reparent", {
        { "    local scale = I.DropScale(rec)                -- while still lifted\n", "" },
        { "    pcall(frame.SetScale, frame, scale)\n", "    pcall(frame.SetScale, frame, I.DropScale(rec))\n" } } },
    { "a parentless frame's changed scale not kept", { { "    local pe = 1\n", "    local pe = 0\n" } } },
    { "a frame ignoring its parent's scale divided by it", { { "    if rec.parent and not ignores then", "    if rec.parent then" } } },
    { "level not restored", { { "    if rec.level then pcall(frame.SetFrameLevel, frame, rec.level) end\n", "" } } },
    { "the record cleared after the move", { { "    table.remove(st.lifts, i)\n    local ok = pcall(frame.SetParent, frame, rec.parent)",
                                               "    local ok = pcall(frame.SetParent, frame, rec.parent)\n    table.remove(st.lifts, i)" } } },
    -- Blizzard dialogs: never touched; a dialog over the hidden UI brings it back
    { "no StaticPopup_Show hook", { { '        hooksecurefunc("StaticPopup_Show", function() lib.impl.OnStaticPopupShow() end)\n', "" } } },
    { "no StaticPopupSpecial_Show hook", { { '        hooksecurefunc("StaticPopupSpecial_Show", function() lib.impl.OnStaticPopupSpecialShow() end)\n', "" } } },
    { "a refused dialog reveals", { { "    if st.uiHidden and I.AnyDialogShown() then", "    if st.uiHidden then" } } },
    { "the reveal acts with the UI up", { { "    if not inst or not st.uiHidden then return false end\n    I.ShowUI()\n    if st.uiHidden then", "    if not inst then return false end\n    I.ShowUI()\n    if st.uiHidden then" } } },
    { "the reveal read as Escape", { { "    I.ShowUI()\n    if st.uiHidden then\n", "    pcall(SetUIVisibility, true)\n    if false then\n" } } },
    { "the reveal ends the presentation", { { "    I.ShowUI()\n    if st.uiHidden then\n", "    I.Restore(inst, \"dialog\")\n    if false then\n" } } },
    { "onGameUIShown not called", { { "    I.NotifyShown(inst, reason)\n", "" } } },
    { "LiftPopup touches the dialog", { { '    if I.IsOwner(inst) then I.RevealForDialog("dialog") end\n',
                                          '    if I.IsOwner(inst) then I.RevealForDialog("dialog") end\n    if dialog then pcall(dialog.SetFrameStrata, dialog, "FULLSCREEN_DIALOG") end\n' } } },
    { "LiftPopup ignores the lease", { { '    if I.IsOwner(inst) then I.RevealForDialog("dialog") end\n', '    I.RevealForDialog("dialog")\n' } } },
    { "the reveal touches the dialog", { { "function I.OnStaticPopupShow()\n",
        "function I.OnStaticPopupShow()\n    StaticPopup_ForEachShownDialog(function(d) pcall(d.HookScript, d, \"OnHide\", function() end) end)\n" } } },
    -- The experimental popup
    { "no suppression before the offset write", { { "    I.SuppressExperimentalCVarPopup()\n    pcall(SetCVar, \"test_cameraOverShoulder\", desired)",
                                                    "    pcall(SetCVar, \"test_cameraOverShoulder\", desired)" } } },
    { "re-registered after a restore (taints the dialog pool)", {
        { "    if not st.uiHidden then I.DropAll() end\n    I.MaybeRelease()\n    if wasActive",
          "    if not st.uiHidden then I.DropAll() end\n    pcall(GameEvent.RegisterInternalEvent, POPUP_EVENT, GameEvent.HandleExperimentalCVarConfirmationNeeded)\n    I.MaybeRelease()\n    if wasActive" } } },
    { "an older copy's timer re-registers", {
        { "function I.UnsuppressPopup()\nend\n",
          "function I.UnsuppressPopup()\n    pcall(GameEvent.RegisterInternalEvent, POPUP_EVENT, function(...) return GameEvent.HandleExperimentalCVarConfirmationNeeded(...) end)\nend\n" } } },
    -- The camera
    { "the runner hangs from UIParent", { { 'CreateFrame("Frame", nil, WorldFrame)', 'CreateFrame("Frame", nil, UIParent)' } } },
    { "a missing CVar is created", { { "                if prev ~= nil then\n                    capture[cvar] = prev", "                if true then\n                    capture[cvar] = prev" } } },
    { "centring not restored", { { "            if cap[cvar] ~= nil then pcall(SetCVar, cvar, cap[cvar]) end\n", "" } } },
    { "the swing always turns right", { { "        local dir = cfg.yawOffset < 0 and -1 or 1\n", "        local dir = 1\n" } } },
    { "the presentation starts from view 3", { { "    pcall(SetView, 2)\n\n", "    pcall(SetView, 3)\n\n" } } },
    { "Exit does not put the view back", { { "    cam.viewDone = cam.capture and I.ExitView(cam.capture) or nil\n", "    cam.viewDone = nil\n" } } },
    { "re-entry during exit resumes", { { '        I.Restore(inst, "re-enter during exit")\n', '        cam.mode = "enter"\n        do return true end\n' } } },
    { "shoulder multiplier ignored", { { "    return I.ShoulderOffsetFor(race, cfg.shoulderRef or zoom, nil, sex) * cfg.shoulderMult", "    return I.ShoulderOffsetFor(race, cfg.shoulderRef or zoom, nil, sex)" } } },
    { "pitchlimit not restored", { { '    if cap.pitchLimit and type(ConsoleExec) == "function" then pcall(ConsoleExec, "pitchlimit 88") end\n', "" } } },
    { "castAware hears every unit", { { '        if unit ~= "player" then return end\n', "" } } },
    -- #75
    { "Enter saves on a following style", { { "    if not I.CameraFollows() and pcall(SaveView, cfg.savedViewSlot) then", "    if pcall(SaveView, cfg.savedViewSlot) then" } } },
    { "the capture claims a save that failed", { { "    if not I.CameraFollows() and pcall(SaveView, cfg.savedViewSlot) then", "    if not I.CameraFollows() and (pcall(SaveView, cfg.savedViewSlot) or true) then" } } },
    { "the cast swing ignores the turn speed", { { "CAST_RESET_YAW_SPEED * (180 / I.YawMoveSpeed()))", "CAST_RESET_YAW_SPEED)" } } },
    { "castAware saves its settled view again", { { "    I.NoteCastSlot(cam)\n    if cam.cfg.orbit", "    I.NoteCastSlot(cam)\n    if cam.cfg.castAware and cam.cfg.presentationViewSlot then cam.presentationViewSaved = pcall(SaveView, cam.cfg.presentationViewSlot) end\n    if cam.cfg.orbit" } } },
    { "Never snaps back with nothing saved", { { "    return not I.CameraFollows() and cap.savedViewSlot ~= nil\n", "    return not I.CameraFollows()\n" } } },
    { "the own view ignores the configured slot", { { "    return tonumber(cap.viewSlot) or tonumber(cap.savedViewSlot)\n", "    return tonumber(cap.savedViewSlot)\n" } } },
    { "an older capture's slot ignored", { { "    return tonumber(cap.viewSlot) or tonumber(cap.savedViewSlot)\n", "    return tonumber(cap.viewSlot)\n" } } },
    -- #66
    -- #72
    { "the exit ends on castAware's slot", { { " or v == cast then", " then" } } },
    { "the capture names no cast slot", { { "    if cfg.castAware and cfg.presentationViewSlot then capture.presentationViewSlot = cfg.presentationViewSlot end\n", "" } } },
    { "an older copy's exit keeps no cast slot", { { "    I.NoteCastSlot(cam)\n    cam.viewDone", "    cam.viewDone" } } },
    { "an older copy's restore keeps no cast slot", { { "        local moved = I.NoteCastSlot(cam)\n", "        local moved = false\n" } } },
    { "the fallback ignores castAware's slot", { { "    if slot ~= 2 and other ~= 2 then return 2 end", "    if slot ~= 2 then return 2 end" } } },
    { "an older copy's started exit trusted", { { "cam.viewDone and not moved)", "cam.viewDone)" } } },
    -- Review fixes (#4)
    { "a hidden UI does not lift the anchor", {
        { "        if anchor then I.Lift(inst, anchor, strata) end\n        return true\n", "        return true\n" } } },
    { "a dialog already up is hidden with the UI", {
        { "    if I.AnyDialogShown(false) or I.PromptOpen() then", "    if I.PromptOpen() then" } } },
    { "an open prompt is hidden with the UI", {
        { "    if I.AnyDialogShown(false) or I.PromptOpen() then", "    if I.AnyDialogShown(false) then" } } },
    { "the prompt events ignored", { { "    if I.OnPromptEvent(event, ...) then return end\n", "" } } },
    { "a prompt's end event ignored", { { "    elseif stop then\n", "    elseif false then\n" } } },
    { "a prompt never expires", {
        { "        if expires <= now then st.prompts[k] = nil else open = true end", "        open = true" } } },
    { "a prompt's own time limit ignored", {
        { "        if not seconds or seconds <= 0 then seconds = PROMPT_TIMEOUT end", "        seconds = PROMPT_TIMEOUT" } } },
    { "the client's prompt state ignored", { { "    return open or I.LivePromptOpen()", "    return open" } } },
    { "a live ready check ignored", { { '    if Ask("GetReadyCheckStatus", "player") == "waiting" then', '    if false then' } } },
    { "a live ready check never times out", {
        { '        if type(left) ~= "number" or left > 0 then return true end', "        return true" } } },
    { "a live LFG proposal ignored", { { '    if Ask("GetLFGProposal") == true then return true end\n', "" } } },
    { "a live role check ignored", { { '    if Ask("GetLFGRoleUpdate") == true then return true end\n', "" } } },
    { "a live loot roll ignored", {
        { '            if type(left) == "number" and left > 0 then return true end', "" } } },
    { "CANCEL_ALL_LOOT_ROLLS ends one roll", { { '        if key:sub(-1) == "*" then\n', "        if false then\n" } } },
    { "the heal ignores another instance's lease", {
        { "    if st.cam.active or (st.owner ~= nil and st.owner ~= inst) then return false end\n    local db = I.DB(inst)\n    if not db then return false end",
          "    if st.cam.active then return false end\n    local db = I.DB(inst)\n    if not db then return false end" } } },
    { "the reveal events not registered", {
        { "        pcall(lib.eventFrame.RegisterEvent, lib.eventFrame, ev)\n", "" } } },
    { "a missing shoulder CVar is created", {
        { "        if shoulder ~= nil then capture.shoulderOffset", "        if true then capture.shoulderOffset" } } },
    { "a cast reset writes a missing shoulder CVar", {
        { "    if not (cam.capture and cam.capture.shoulderOffset) then return nil end\n", "" } } },
    { "a missing zoom cap is created", { { "        if cap ~= nil then\n", "        if true then\n" } } },
    { "no heal before the capture", { { "    I.Heal(inst)\n\n    local cfg = I.Config(inst)", "    local cfg = I.Config(inst)" } } },
    { "an idle lease restored on combat", { { "        if I.Idle() then return end\n", "" } } },
    -- Self-heal
    { "the capture not written to the db", { { "    if db then db[lib.DB_KEY] = capture end\n", "" } } },
    { "the capture left in the db", { { "        if db and db[lib.DB_KEY] == cam.capture then db[lib.DB_KEY] = nil end\n", "" } } },
    { "no heal at login", { { "            I.Heal(inst)\n            I.RepairView(inst)\n", "            I.RepairView(inst)\n" } } },
    -- World names (#14)
    { "names hidden by default", { { "    hideWorldNames = false,\n    keepLiftedScale", "    hideWorldNames = true,\n    keepLiftedScale" } } },
    { "names never hidden", { { "function I.HideNames(inst)\n", "function I.HideNames(inst)\n    do return end\n" } } },
    { "a missing name CVar is created", { { '        if v ~= nil and v ~= "0" then cap[cvar] = v; n = n + 1 end',
                                            '        if v ~= "0" then cap[cvar] = v or "1"; n = n + 1 end' } } },
    { "a name already off is written", { { '        if v ~= nil and v ~= "0" then cap[cvar] = v; n = n + 1 end',
                                           '        if v ~= nil then cap[cvar] = v; n = n + 1 end' } } },
    { "names written before the capture is saved", {
        { "    if db and n > 0 then db[lib.NAMES_DB_KEY] = cap end\n    for _, cvar in ipairs(lib.WORLD_NAME_CVARS) do\n        if cap[cvar] then pcall(SetCVar, cvar, \"0\") end\n    end\n",
          "    for _, cvar in ipairs(lib.WORLD_NAME_CVARS) do\n        if cap[cvar] then pcall(SetCVar, cvar, \"0\") end\n    end\n    if db and n > 0 then db[lib.NAMES_DB_KEY] = cap end\n" } } },
    { "a second hide recaptures the zeroes", { { "    if inst and not st.names and not restoreOnly then\n", "    if inst and not restoreOnly then\n" } } },
    { "names not restored", { { "    I.RestoreNames(names.capture)\n", "" } } },
    { "names follow the UI, not the presentation", {
        { "        return cam.cfg and cam.cfg.hideWorldNames and inst or nil\n", "        return st.uiHidden and cam.cfg and cam.cfg.hideWorldNames and inst or nil\n" } } },
    { "camera OFF never hides names", { { "    return st.uiHidden and inst.opts.hideWorldNames == true and inst or nil", "    return nil" } } },
    { "the release does not restore names", { { "function I.MaybeRelease()\n    I.SyncNames(true)\n", "function I.MaybeRelease()\n" } } },
    { "the release check hides names", { { "function I.MaybeRelease()\n    I.SyncNames(true)\n", "function I.MaybeRelease()\n    I.SyncNames()\n" } } },
    { "the names capture left in the db", { { "    if type(db) == \"table\" and db[lib.NAMES_DB_KEY] == names.capture then db[lib.NAMES_DB_KEY] = nil end\n", "" } } },
    { "the db asked again at restore", { { "    local db = names.db\n", "    local db = I.DB(names.inst)\n" } } },
    { "no names heal", { { "    if not st.names and I.HealNames(inst, db) then healed = true end\n", "" } } },
    { "the live names capture healed", { { "    if not st.names and I.HealNames(inst, db) then", "    if I.HealNames(inst, db) then" } } },
    { "a stale names capture taken for the player's", { { "    if db then I.HealNames(inst, db) end\n", "" } } },
    { "a malformed names capture written", { { '        if (type(value) == "string" or type(value) == "number") and GetCVar(cvar) ~= nil then',
                                               "        if value ~= nil and GetCVar(cvar) ~= nil then" } } },
    { "a healed name CVar is created", { { '        if (type(value) == "string" or type(value) == "number") and GetCVar(cvar) ~= nil then',
                                           '        if (type(value) == "string" or type(value) == "number") then' } } },
    { "the heal writes any CVar", { { "    for _, cvar in ipairs(lib.WORLD_NAME_CVARS) do\n        local value = cap[cvar]\n",
                                      "    for cvar in pairs(cap) do\n        local value = type(cvar) == \"string\" and cap[cvar]\n" } } },
    { "HideGameUI does not hide names", { { "    if ok then I.SyncNames() else I.MaybeRelease() end", "    if not ok then I.MaybeRelease() end" } } },
    { "Enter does not hide names", { { "    I.SyncNames()\n    if cfg.castAware", "    if cfg.castAware" } } },
    { "the names capture not in the db", { { "    if db and n > 0 then db[lib.NAMES_DB_KEY] = cap end\n", "" } } },
    { "the names capture in the camera capture", { { "lib.NAMES_DB_KEY = \"LibShowcaseNames\"", "lib.NAMES_DB_KEY = \"LibShowcaseCapture\"" } } },
    -- #42: SetUIVisibility is blocked in a lockdown
    { "ShowUI ignores the lockdown", { { "    if not shown and Locked() then\n        st.showOwed = true\n        return false\n    end\n", "" } } },
    { "the lifts dropped while the show is owed", { { "    if not st.uiHidden then I.DropAll() end", "    I.DropAll()" } } },
    { "the owed reveal never told", { { "            I.NotifyShown(owner, reason)\n", "" } } },
    { "a blocked call read as Escape", { { "    if UIParent and UIParent.IsShown and not UIParent:IsShown() then return end\n", "" } } },
    { "the player's Escape shown again by the library", { { "    if st.uiHidden then I.ShowUI(true) end", "    if st.uiHidden then I.ShowUI() end" } } },
    -- #21: combat has started once the client's combat flag is up
    { "the client's combat flag ignored", {
        { '    return type(affecting) == "function" and affecting("player") == true\n', "    return false\n" } } },
    { "InCombat ignores the lockdown", {
        { "    if Locked() then return true end\n", "" } } },
    { "a drop deferred on the combat flag", {
        { "    if Locked() and IsProtectedFrame(frame) then\n        rec.deferred", "    if InCombat() and IsProtectedFrame(frame) then\n        rec.deferred" } } },
    -- #54: gamepad mode's temp CVars
    { "gamepad mode never detected", { { "    return ok and current == gamepad\n", "    return false\n" } } },
    { "gamepad mode's enum value wrong", { { "types.Gamepad or 1", "types.Gamepad or 0" } } },
    { "the centring written in gamepad mode", {
        { '        if I.GamepadMode() then\n            I.Debug(inst, "gamepad mode', '        if false then\n            I.Debug(inst, "gamepad mode' } } },
    { "the centring restore skipped in gamepad mode", {
        { "            if cap[cvar] ~= nil then pcall(SetCVar, cvar, cap[cvar]) end\n",
          "            if cap[cvar] ~= nil and not I.GamepadMode() then pcall(SetCVar, cvar, cap[cvar]) end\n" } } },
    -- #59: Skyborne takes the Blood Elf pairs (a male row removed falls back
    -- to the same default pair: an equivalent mutant, not listed)
    { "High Order Skyborne's female pair missing", { { "    [95] = { 0.3177,  0.0683 },  -- High Order Skyborne (#59)\n", "" } } },
    { "Windshaper Skyborne's female pair missing", { { "    [96] = { 0.3177,  0.0683 },  -- Windshaper Skyborne\n", "" } } },
    { "the Skyborne race file unknown", { { " Draenei = 11, Skyborne = 95,", " Draenei = 11," } } },
    -- #40: the pull countdown and the start timers bring the UI back
    { "a pull countdown not revealed", { { '    START_PLAYER_COUNTDOWN = function(_, timeRemaining)\n        return "countdown", tonumber(Plain(timeRemaining)), true\n    end,\n', "" } } },
    { "a start timer not revealed", { { '    START_TIMER         = function(timerType, timeRemaining)\n        return "timer:" .. tostring(Plain(timerType)), tonumber(Plain(timeRemaining)), true\n    end,\n', "" } } },
    { "a cancelled countdown stays open", { { '    CANCEL_PLAYER_COUNTDOWN = function() return "countdown" end,\n', "" } } },
    { "a stopped timer stays open", { { '    STOP_TIMER_OF_TYPE     = function(timerType) return "timer:" .. tostring(Plain(timerType)) end,\n', "" } } },
    { "a countdown's own time ignored", { { 'return "countdown", tonumber(Plain(timeRemaining)), true', 'return "countdown", nil, true' } } },
    -- Codex on #47: timers keep their whole time; a secret payload is never read
    { "a timer capped at the prompt timeout", { { "    local limit = timer and TIMER_LIMIT or PROMPT_TIMEOUT\n", "    local limit = PROMPT_TIMEOUT\n" } } },
    { "a countdown capped at the prompt timeout", { { 'return "countdown", tonumber(Plain(timeRemaining)), true', 'return "countdown", tonumber(Plain(timeRemaining))' } } },
    { "a start timer capped at the prompt timeout", { { "tostring(Plain(timerType)), tonumber(Plain(timeRemaining)), true", "tostring(Plain(timerType)), tonumber(Plain(timeRemaining))" } } },
    { "a secret countdown duration read", { { 'return "countdown", tonumber(Plain(timeRemaining)), true', 'return "countdown", tonumber(timeRemaining), true' } } },
    { "a secret value taken as plain", { { "    if ok and yes then return v end\n", "    do return v end\n" } } },
    -- #39: the orbit follows cameraYawMoveSpeed
    { "the orbit not scaled", { { "    return cfg.orbitSpeed * (180 / I.YawMoveSpeed())\n", "    return cfg.orbitSpeed\n" } } },
    { "a bad turn speed not sent to 180", { { "    if v <= 0 then v = 180 end\n", "" } } },
    -- Codex on #48: the setting is read when the orbit starts or resumes
    { "the settled orbit uses the speed of Enter", {
        { "    if cam.cfg.orbit then I.ApplyOrbit((cam.yawDir or 1) * I.OrbitSpeed(cam.cfg)) end\nend",
          "    if cam.cfg.orbit then I.ApplyOrbit((cam.yawDir or 1) * cam.yawToSpeed) end\nend" } } },
    { "the resumed orbit uses the speed of Enter", {
        { "    if cam.cfg.orbit then I.ApplyOrbit((cam.yawDir or 1) * I.OrbitSpeed(cam.cfg)) end\n    cam.mode, cam.elapsed",
          "    if cam.cfg.orbit then I.ApplyOrbit((cam.yawDir or 1) * cam.yawToSpeed) end\n    cam.mode, cam.elapsed" } } },
    -- #38: the female column
    { "the female column ignored", { { "local f = (tonumber(sex) == 3 and lib.FEMALE_SHOULDER_FACTORS[id])", "local f = (false and lib.FEMALE_SHOULDER_FACTORS[id])" } } },
    { "the player's sex not asked", { { '    if type(unitSex) == "function" then sex = unitSex("player") end\n', "" } } },
    { "the female table replaced on load", { { "lib.FEMALE_SHOULDER_FACTORS = fill(lib.FEMALE_SHOULDER_FACTORS or {}, {", "lib.FEMALE_SHOULDER_FACTORS = fill({}, {" } } },
    { "an unknown race not sent to the default", { { "    if not lib.SHOULDER_FACTORS[id] then id = 0 end\n", "" } } },
    { "the reveal told at once in the lockdown", { { "    I.ShowUI()\n    if st.uiHidden then\n", "    I.ShowUI()\n    if false then\n" } } },
    -- #51: the view an exit ends on, and the login repair
    { "the exit ends on the saved view", { { "    pcall(SetView, I.OwnView(cap))\n    if type(GetCameraZoom)", "    pcall(SetView, cap.viewSlot)\n    if type(GetCameraZoom)" } } },
    { "the exit leaves the zoom", { { "    pcall(SetView, I.OwnView(cap))\n    if type(GetCameraZoom) == \"function\" then I.SetZoom(cap.zoom or 0) end\n    return true", "    pcall(SetView, I.OwnView(cap))\n    return true" } } },
    { "the restore ends on the saved view", { { "pcall(SetView, snap and cap.savedViewSlot or I.OwnView(cap))", "pcall(SetView, cap.savedViewSlot or cap.viewSlot)" } } },
    { "the view set twice on an exit", { { "    if snap or viewDone ~= true then\n", "    if true then\n" } } },
    { "an older copy's exit taken as done", { { "I.RestoreCapture(cam.capture, cam.mode == \"exit\" and cam.viewDone and not moved)", "I.RestoreCapture(cam.capture, cam.mode == \"exit\" and not moved)" } } },
    { "the fallback is the saved slot", { { "    if slot ~= 2 and other ~= 2 then return 2 end", "    do return 2 end" } } },
    { "the repair goes to view 2 whatever the slot", { { "    local to = I.FallbackView(slot)\n", "    local to = 2\n" } } },
    { "Never treated as following", { { "    return style ~= 0\n", "    return true\n" } } },
    { "the own view not captured", { { "    if type(GetCVar) == \"function\" then capture.view = tonumber(GetCVar(\"cameraView\")) end\n", "" } } },
    { "the saved slot taken for the own view", { { " or v == slot or v == cast then", " or v == cast then" } } },
    { "Never's cameraView not written back", { { "        pcall(SetCVar, \"cameraView\", tostring(I.OwnView(cap)))\n", "" } } },
    { "no repair at login", { { "            I.Heal(inst)\n            I.RepairView(inst)\n", "            I.Heal(inst)\n" } } },
    { "no repair at New after login", { { "        I.Heal(inst)\n        I.RepairView(inst)\n    end", "        I.Heal(inst)\n    end" } } },
    { "the repair repeats", { { "    if not db or db[lib.VIEW_REPAIR_DB_KEY] then return false end\n", "    if not db then return false end\n" } } },
    { "the repair runs on Never", { { "    if not I.CameraFollows() then return false end\n    db[lib.VIEW_REPAIR_DB_KEY] = true\n", "    db[lib.VIEW_REPAIR_DB_KEY] = true\n" } } },
    { "the repair moves any view", { { "    if tonumber(GetCVar(\"cameraView\")) ~= slot then return false end\n", "" } } },
    { "the repair during a presentation", { { "function I.RepairView(inst)\n    if st.cam.active or (st.owner ~= nil and st.owner ~= inst) then return false end\n", "function I.RepairView(inst)\n" } } },
}

local source = read("LibShowcase.lua")
local tests = {}
for name in io.popen('dir /b tests\\test_*.lua 2>NUL || ls tests/test_*.lua'):lines() do
    tests[#tests + 1] = "tests/" .. name:gsub("^tests[/\\]", "")
end
table.sort(tests)

local mutant = os.tmpname()
if mutant:sub(1, 1) == "\\" then mutant = (os.getenv("TEMP") or ".") .. mutant end
local survived, bad, ran = {}, {}, 0

local function suiteRed()
    for _, t in ipairs(tests) do
        local rc = os.execute(('set "LIBSHOWCASE_MUTANT=%s" && "%s" %s >NUL 2>&1'):format(mutant, LUA, t))
        if rc ~= 0 and rc ~= true then return t end
    end
end

-- Control: the unmutated source, through the same path, must be green, or a
-- "red" below proves nothing.
do
    local f = assert(io.open(mutant, "wb")); f:write(source); f:close()
    local red = suiteRed()
    if red then
        io.write("control run FAILED in " .. red .. ": fix the suite before mutating\n")
        os.exit(1)
    end
    io.write("control run: green\n")
end

for _, m in ipairs(M) do
    if not filter or m[1]:find(filter, 1, true) then
        local src, ok = source, true
        for _, r in ipairs(m[2]) do
            local i, j = src:find(r[1], 1, true)
            if not i or src:find(r[1], j + 1, true) then ok = false; break end
            src = src:sub(1, i - 1) .. r[2] .. src:sub(j + 1)
        end
        if not ok then
            bad[#bad + 1] = m[1]
        else
            ran = ran + 1
            local f = assert(io.open(mutant, "wb")); f:write(src); f:close()
            local red = suiteRed()
            io.write(("%-50s %s\n"):format(m[1], red and ("red (" .. red:match("test_[%w_]+") .. ")") or "SURVIVED"))
            if not red then survived[#survived + 1] = m[1] end
        end
    end
end
os.remove(mutant)
io.write(("\n%d mutations, %d survived, %d did not apply\n"):format(ran, #survived, #bad))
for _, b in ipairs(bad) do io.write("  did not apply (fix the mutation): " .. b .. "\n") end
os.exit((#survived == 0 and #bad == 0) and 0 or 1)
