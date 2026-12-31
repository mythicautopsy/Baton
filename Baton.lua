-- Baton: loot for WoW Forever raids.
-- Roll-offs with +1 (MS beats OS), a roll popup for raiders, a master loot
-- panel (Roll / Give / DE), a disenchanter, and a loot log per raid night
-- that exports to Discord.

local ADDON, ns = ...

local function Defaults(db)
    db.raids = db.raids or {}
    if db.lootMinQuality == nil then db.lootMinQuality = 2 end
    if db.trackLoot == nil then db.trackLoot = true end
    if db.rollSeconds == nil then db.rollSeconds = 20 end
end

-- First run: copy loot logs, the disenchanter and roll settings from Cohort
-- (which used to do loot). Raid nights with no loot are left behind.
local function CopyFromCohort(db)
    if db.copiedFromCohort then return end
    db.copiedFromCohort = true
    local old = _G.CohortDB
    if type(old) ~= "table" or type(old.raids) ~= "table" then return end
    local nights, items = 0, 0
    for id, r in pairs(old.raids) do
        if type(r.loot) == "table" and #r.loot > 0 and not db.raids[id] then
            local players = {}
            for key, pl in pairs(r.players or {}) do players[key] = { name = pl.name, class = pl.class } end
            local bosses = {}
            for i, b in ipairs(r.bosses or {}) do bosses[i] = { name = b.name, encounterID = b.encounterID, time = b.time } end
            local loot = {}
            for i, l in ipairs(r.loot) do
                local copy = {}
                for k, v in pairs(l) do copy[k] = v end
                loot[i] = copy
            end
            db.raids[id] = {
                id = id, date = r.date, started = r.started, ended = r.ended, instance = r.instance,
                instanceID = r.instanceID, difficulty = r.difficulty, test = r.test, enchanter = r.enchanter,
                players = players, bosses = bosses, loot = loot,
            }
            nights, items = nights + 1, items + #loot
        end
    end
    for _, k in ipairs({ "enchanter", "rollSeconds", "altRoll", "rollPopup", "mlPanel", "rollPos", "popupPos" }) do
        if old[k] ~= nil then db[k] = old[k] end
    end
    if nights > 0 then
        print(string.format("%scopied %d raid night%s (%d item%s) from Cohort's loot history.", ns.CHAT,
            nights, nights == 1 and "" or "s", items, items == 1 and "" or "s"))
    end
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, e in ipairs({
    "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "GROUP_ROSTER_UPDATE",
    "ENCOUNTER_END", "CHAT_MSG_LOOT", "START_LOOT_ROLL", "CANCEL_LOOT_ROLL", "CANCEL_ALL_LOOT_ROLLS", "CHAT_MSG_SYSTEM", "LOOT_OPENED", "LOOT_SLOT_CLEARED", "LOOT_CLOSED",
    "CHAT_MSG_RAID_WARNING", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
}) do
    ev:RegisterEvent(e)
end
-- Loot roll history: newer clients have the per-drop event, older ones the
-- per-item events. Unknown events are skipped.
for _, e in ipairs({ "LOOT_READY", "LOOT_HISTORY_UPDATE_DROP", "LOOT_HISTORY_ROLL_CHANGED", "LOOT_HISTORY_ROLL_COMPLETE", "LOOT_HISTORY_FULL_UPDATE" }) do
    pcall(ev.RegisterEvent, ev, e)
end

local function InRaidInstance()
    local inInstance, kind = IsInInstance()
    return inInstance and kind == "raid" and IsInRaid()
end

ev:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= ADDON then return end
        BatonDB = BatonDB or {}
        ns.db = BatonDB
        Defaults(ns.db)

    elseif event == "PLAYER_LOGIN" then
        CopyFromCohort(ns.db) -- every addon's saved data is loaded by now
        if ns.CheckShortCommand then ns.CheckShortCommand() end
        ns.HookLoot()
        ns.SetupGroupRolls()

    elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        if InRaidInstance() then ns.StartRaid() elseif ns.currentRaidId then ns.StopRaid() end

    elseif event == "GROUP_ROSTER_UPDATE" then
        ns.OnRollsGroupChanged()
        if ns.currentRaidId then ns.MarkSeen() elseif InRaidInstance() then ns.StartRaid() end

    elseif event == "ENCOUNTER_END" then
        ns.OnEncounterEnd(...)
        ns.RefreshUI()

    elseif event == "CHAT_MSG_RAID_WARNING" or event == "CHAT_MSG_RAID" or event == "CHAT_MSG_RAID_LEADER"
        or event == "CHAT_MSG_PARTY" or event == "CHAT_MSG_PARTY_LEADER" then
        ns.OnRollAnnounce(...)

    elseif event == "START_LOOT_ROLL" then
        ns.OnStartLootRoll(...)
    elseif event == "CANCEL_LOOT_ROLL" then
        ns.OnCancelLootRoll(...)
    elseif event == "CANCEL_ALL_LOOT_ROLLS" then
        ns.OnCancelAllLootRolls()

    elseif event == "LOOT_OPENED" then
        ns.OnLootOpened()
    elseif event == "LOOT_SLOT_CLEARED" or event == "LOOT_READY" then
        ns.OnLootChanged()
    elseif event == "LOOT_CLOSED" then
        ns.OnLootClosed()

    elseif event == "CHAT_MSG_SYSTEM" then
        ns.OnSystemMessage(...)

    elseif event == "LOOT_HISTORY_UPDATE_DROP" then
        ns.OnLootHistoryDrop(...)
    elseif event == "LOOT_HISTORY_ROLL_CHANGED" or event == "LOOT_HISTORY_ROLL_COMPLETE" or event == "LOOT_HISTORY_FULL_UPDATE" then
        local idx = ...
        ns.OnLootHistoryItem(event == "LOOT_HISTORY_FULL_UPDATE" and nil or idx)
    elseif event == "CHAT_MSG_LOOT" then
        ns.OnRollMessage(...)
        ns.OnRollChat(...)
        ns.OnLootMessage(...)
    end
end)

-- The game's addon list (the AddOns button on the minimap) opens the window
function Baton_OnAddonCompartmentClick()
    ns.ToggleWindow()
end

------------------------------------------------------------------------
-- Slash commands
------------------------------------------------------------------------
local HELP = {
    "/ba (or /baton) - open the loot log",
    "/ba roll [item] - roll off an item (or Alt+click it)",
    "/ba roll <5-120> - how long roll-offs last (now %ds)",
    "/ba settings - settings",
    "/loot - open or close the Loot rolls table (same as /ba rolls)",
    "/ba card - loot card of the latest night, to screenshot for Discord",
    "/ba bar - raid bar on/off (ready check, pull, loot method, target and ground markers)",
    "/ba ready - ready check, with a window of everyone's answer and role",
    "/ba roles - the raid check window; /ba roles check - a role check",
    "/ba break [minutes] - start a break timer (again: end it)",
    "/ba ml [epic|rare|green] - master loot (you); /ba group - group loot",
    "/ba held - loot you're holding for the end of the raid (on/off: keep loot; next: roll next; post: post the list)",
    "/ba test - Test mode: practise a raid roll-off, the roll popup, group loot or master loot",
    "/ba testroll - practice roll-off on your own",
    "/ba de <name> - set the disenchanter (or target them and type /ba de)",
    "/ba rolls - Loot rolls: every roll this run, who won and everyone's rolls",
    "/ba rolls toggle - Need/Greed/Pass rows for group loot on/off",
    "/ba rolls test - sample rows, to see and move them",
    "/ba rollpopup - roll popup on/off",
    "/ba mlpanel - master loot panel on/off",
    "/ba altroll - Alt+click to roll off on/off",
    "/ba scale <0.6-1.5> - window size",
}

SLASH_BATON1 = "/baton"

SlashCmdList.BATON = function(msg)
    local raw = ns.Trim(msg or "")
    msg = raw:lower()
    local cmd, arg = msg:match("^(%S*)%s*(.-)$")
    local rawArg = raw:match("^%S*%s*(.-)$") or ""
    if cmd == "" then
        ns.ToggleWindow()
    elseif cmd == "roll" then
        local n = tonumber(arg)
        if rawArg:find("|Hitem:") then
            ns.StartRoll(rawArg:match("|c[^|]+|Hitem:.-|h|r") or rawArg)
        elseif n and n >= 5 and n <= 120 then
            ns.db.rollSeconds = n
            print(ns.CHAT .. "roll-offs now last " .. n .. " seconds.")
            ns.RefreshUI()
        elseif ns.CurrentRoll() then
            ns.ShowRollWindow()
        else
            print(ns.CHAT .. "Alt+click an item, or type /ba roll and shift-click the item. /ba roll <5 to 120> sets the time.")
        end
    elseif cmd == "testroll" then
        ns.TestRoll()
    elseif cmd == "test" then
        ns.ShowTests()
    elseif cmd == "card" then
        local id = ns.SelectedRaidId and ns.SelectedRaidId() or (ns.CurrentRaidId and ns.CurrentRaidId())
        if not id then
            -- Newest night
            local best
            for rid, r in pairs(ns.db.raids or {}) do
                if not best or (r.started or 0) > (ns.db.raids[best].started or 0) then best = rid end
            end
            id = best
        end
        ns.ShowLootCard(id)
    elseif cmd == "ready" or cmd == "rc" then
        ns.StartReadyCheck()
    elseif cmd == "roles" or cmd == "role" then
        if arg == "check" or arg == "poll" then ns.StartRoleCheck() else ns.ToggleRaidCheck() end
    elseif cmd == "check" then
        ns.ToggleRaidCheck()
    elseif cmd == "held" or cmd == "hold" or cmd == "keep" then
        if arg == "on" or arg == "off" then
            ns.db.keepLoot = arg == "on"
            print(ns.CHAT .. (ns.db.keepLoot and "keeping loot for the end of the raid." or "no longer keeping loot."))
            if ns.RefreshHeld then ns.RefreshHeld() end
        elseif arg == "next" then
            ns.RollNextHeld()
        elseif arg == "post" then
            ns.PostHeldList()
        else
            ns.ToggleHeld()
        end
    elseif cmd == "ml" or cmd == "master" then
        local q = ({ epic = 4, rare = 3, blue = 3, green = 2, uncommon = 2 })[arg or ""]
        ns.SetMasterLoot(q)
    elseif cmd == "group" then
        ns.SetGroupLoot()
    elseif cmd == "break" then
        local m = tonumber(arg)
        if m and m > 0 and m <= 60 then ns.db.breakMinutes = math.floor(m) end
        ns.StartBreak()
    elseif cmd == "bar" then
        ns.ToggleRaidBar()
    elseif cmd == "settings" or cmd == "options" then
        ns.ShowSettings()
    elseif cmd == "de" or cmd == "disenchanter" then
        if rawArg == "clear" then
            ns.SetDisenchanter(nil)
        elseif rawArg ~= "" then
            ns.SetDisenchanter(rawArg)
        elseif UnitExists("target") and UnitIsPlayer("target") then
            ns.SetDisenchanter(GetUnitName("target", true))
        elseif IsInGroup() then
            ns.PickDisenchanter()
        else
            print(ns.CHAT .. "disenchanter: " .. (ns.Disenchanter() or "not set") .. ". /ba de <name>, or target them and type /ba de.")
        end
        ns.RefreshUI()
    elseif cmd == "rolls" then
        if arg == "" or arg == nil then
            ns.ToggleRollsWindow()
        elseif arg == "test" then
            ns.ToggleSampleRolls()
        elseif arg == "debug" then
            ns.rollDebug = not ns.rollDebug
            local LH = C_LootHistory
            print(ns.CHAT .. "roll debug " .. (ns.rollDebug and "on: loot lines print in chat, marked read or not read." or "off.")
                .. (ns.rollDebug and ("  Loot history: " .. ((LH and LH.GetSortedInfoForDrop) and "per drop" or ((LH and LH.GetItem) and "per item" or "none"))) or ""))
        elseif arg ~= "toggle" then
            print(ns.CHAT .. "/ba rolls opens Loot rolls · /ba rolls toggle turns the Need/Greed/Pass rows on or off · /ba rolls test shows sample rows · /ba rolls debug shows loot lines.")
        elseif ns.db.groupRolls == false then
            ns.db.groupRolls = true
            ns.SetupGroupRolls()
            print(ns.CHAT .. "Need/Greed/Pass rows on. /ba rolls test shows sample rows to move them.")
        else
            ns.db.groupRolls = false
            print(ns.CHAT .. "Need/Greed/Pass rows off. Type /reload to get the game's own roll popups back.")
        end
    elseif cmd == "rollpopup" then
        ns.db.rollPopup = (ns.db.rollPopup == false)
        print(ns.CHAT .. "roll popup " .. (ns.db.rollPopup and "on." or "off."))
    elseif cmd == "mlpanel" then
        ns.db.mlPanel = (ns.db.mlPanel == false)
        print(ns.CHAT .. "master loot panel " .. (ns.db.mlPanel and "on." or "off."))
    elseif cmd == "altroll" then
        ns.db.altRoll = (ns.db.altRoll == false)
        print(ns.CHAT .. "Alt+click to start a roll-off " .. (ns.db.altRoll and "on." or "off."))
    elseif cmd == "scale" then
        local s = tonumber(arg)
        if s and s >= 0.6 and s <= 1.5 then
            ns.db.scale = s
            if _G.BatonFrame then _G.BatonFrame:SetScale(s) end
        else
            print(ns.CHAT .. "use /ba scale 0.6 to 1.5")
        end
    else
        print(ns.CHAT .. "commands:")
        for _, line in ipairs(HELP) do print("  " .. line:format(ns.db.rollSeconds or 20)) end
    end
end

-- Short commands, unless another addon already owns them:
-- /loot opens the Loot rolls table, /ba is /baton
local function Taken(key, cmd)
    for other in pairs(SlashCmdList) do
        if other ~= key then
            for n = 1, 9 do
                local c = _G["SLASH_" .. other .. n]
                if not c then break end
                if type(c) == "string" and c:lower() == cmd then return true end
            end
        end
    end
    return false
end

local function ShortCommand(key, cmd, fn)
    for other in pairs(SlashCmdList) do
        if other ~= key then
            for n = 1, 9 do
                local c = _G["SLASH_" .. other .. n]
                if not c then break end
                if type(c) == "string" and c:lower() == cmd then return false end
            end
        end
    end
    _G["SLASH_" .. key .. "1"] = cmd
    SlashCmdList[key] = fn
    return true
end
ShortCommand("BATONLOOT", "/loot", function() ns.ToggleRollsWindow() end)
-- /ba is short for /baton; the help and messages say /ba. Checked again at
-- login (once every addon is loaded): if another addon has /ba, it keeps it.
SLASH_BATON2 = "/ba"
function ns.CheckShortCommand()
    if Taken("BATON", "/ba") then
        SLASH_BATON2 = nil
        if hash_SlashCmdList then hash_SlashCmdList["/BA"] = nil end
        print(ns.CHAT .. "another addon uses /ba, so type /baton for Baton's commands (where Baton says /ba).")
    end
end
