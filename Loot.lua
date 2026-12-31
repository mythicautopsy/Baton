-- Baton: roll-offs and awards.
--
-- Kept small:
--   * Roll-off: Alt+click an item (bags, loot window) or type /baton roll [item].
--     Baton announces it in raid warning, collects /roll results for the time
--     limit (/roll = main spec "need", /roll 99 = off spec "greed", first roll
--     counts), shows them in a small window, and announces and records the
--     winner you award.
--   * +1: every main-spec item a player wins tonight adds +1. Main spec beats
--     off spec; among main-spec rolls the lowest +1 wins, then the highest roll.
--   * Tags on loot entries: MS / OS (older Gargul tags still display).

local _, ns = ...
local Skin = ns.Skin

------------------------------------------------------------------------
-- How an item was won, as short tags
------------------------------------------------------------------------
function ns.LootTags(l, skipRollType)
    local t = {}
    if l.rollType and not skipRollType then t[#t + 1] = l.rollType end
    if l.softRes then t[#t + 1] = "SR" end
    if l.prio then t[#t + 1] = "Prio" end
    if l.wishlist then t[#t + 1] = "WL" end
    if l.lc then t[#t + 1] = "LC" end
    if l.gdkp then t[#t + 1] = l.gdkp .. "g" end
    return table.concat(t, " ")
end

local current  -- the open roll-off (see below)
local confirm  -- the award confirmation window

local function Say(msg, warn)
    -- Test roll-offs stay in your own chat window
    if current and current.test then
        print(ns.CHAT .. "|cff9499a8[test]|r " .. msg)
        if ns.OnRollAnnounce then ns.OnRollAnnounce(msg) end -- so the popup shows in tests too
        return
    end
    local channel
    if IsInRaid() then
        -- Every roll-off message is a raid warning (needs lead or assist; else raid chat)
        local lead = UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")
        channel = lead and "RAID_WARNING" or "RAID"
    elseif IsInGroup() then
        channel = "PARTY"
    end
    if channel then
        local ok = pcall(SendChatMessage, msg, channel)
        if ok then return end
    end
    print(ns.CHAT .. msg)
end

local function ItemNameFor(id)
    local name = C_Item and C_Item.GetItemNameByID and ns.SafeCall(C_Item.GetItemNameByID, id)
    if not name and GetItemInfo then name = ns.SafeCall(GetItemInfo, id) end
    if ns.IsSecret(name) then name = nil end
    return name or ("item " .. id)
end

local function SameName(a, b)
    if not a or not b then return false end
    if ns.NameKey(a) == ns.NameKey(b) then return true end
    return ns.FirstName(a) == ns.FirstName(b)
end

-- +1: main-spec items this player has been awarded in tonight's raid
-- Does this award count for +1? Main-spec awards do, unless you changed it
-- (award confirmation switch, or right-click in the loot log: l.plusOne)
function ns.CountsPlusOne(l)
    if not l or not l.awarded or l.allPassed then return false end
    if l.plusOne ~= nil then return l.plusOne and true or false end
    return l.rollType == "MS"
end

function ns.PlusOneIn(raid, name)
    if not raid then return 0 end
    local n = 0
    for _, l in ipairs(raid.loot) do
        if ns.CountsPlusOne(l) and SameName(l.player, name) then n = n + 1 end
    end
    return n
end

function ns.PlusOne(name)
    return ns.PlusOneIn(ns.CurrentRaid and ns.CurrentRaid(), name)
end

function ns.HookLoot()
    if ns.lootHooked then return end
    ns.lootHooked = true
    -- Alt+click an item to start a roll-off
    if HandleModifiedItemClick and hooksecurefunc then
        hooksecurefunc("HandleModifiedItemClick", function(link)
            if ns.db.altRoll == false or not IsAltKeyDown() or IsShiftKeyDown() or IsControlKeyDown() then return end
            if type(link) ~= "string" or ns.IsSecret(link) or not link:find("|Hitem:") then return end
            if IsInGroup() then
                ns.StartRoll(link)
            else
                ns.TestRoll(link) -- solo: a practice roll-off on this item
            end
        end)
    end
end

------------------------------------------------------------------------
-- Roll-off
------------------------------------------------------------------------
-- current = { link, itemID, ends, closed, rolls = { [key] = { player, roll, kind, plus } }, selected, test, raid }
local ticker

local RollPattern
local function BuildRollPattern()
    local fmt = RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)"
    local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("%%%%s", "(.+)"):gsub("%%%%d", "(%%d+)")
    RollPattern = "^" .. p .. "$"
end

function ns.SortedRollOff(roll)
    roll = roll or current
    local list = {}
    if not roll then return list end
    for _, r in pairs(roll.rolls) do list[#list + 1] = r end
    table.sort(list, function(a, b)
        if a.kind ~= b.kind then return a.kind == "MS" end
        if a.kind == "MS" and a.plus ~= b.plus then return a.plus < b.plus end
        if a.roll ~= b.roll then return a.roll > b.roll end
        return a.player < b.player
    end)
    return list
end

function ns.CurrentRoll() return current end

-- Close the rolls (Stop rolls); defined below, exported for the master loot window
local Close

Close = function(announce)
    if not current or current.closed then return end
    current.closed = true
    if ticker then ticker:Cancel() ticker = nil end
    if announce then
        local top = ns.SortedRollOff()[1]
        Say(top and ("Rolls closed for " .. current.link .. ".") or ("No rolls for " .. current.link .. "."))
    end
    if ns.RefreshRollWindow then ns.RefreshRollWindow() end
end
ns.CloseRoll = function(announce) Close(announce) end

-- The roll-off you're running right now, if any (the raider popup skips it)
function ns.MyOpenRollLink()
    return current and not current.closed and current.link or nil
end

-- held: an item you're holding (Held.lua); the winner then gets it by trade
function ns.StartRoll(link, seconds, testRaid, held)
    if current and not current.closed then
        print(ns.CHAT .. "a roll for " .. current.link .. " is still open. Award or cancel it first.")
        if ns.ShowRollWindow then ns.ShowRollWindow() end
        return
    end
    local itemID = tonumber(link:match("item:(%d+)"))
    if not itemID then return end
    seconds = seconds or ns.db.rollSeconds or 20
    current = { link = link, itemID = itemID, started = time(), ends = GetTime() + seconds, seconds = seconds, rolls = {},
        test = testRaid and true or nil, raid = testRaid or (held and held.raid), held = held }
    Say(string.format("Roll %s · /roll = MS, /roll 99 = OS · MS > OS, MS +1 > OS · %ds", link, seconds), true)
    local warned = false
    if ticker then ticker:Cancel() end
    ticker = C_Timer.NewTicker(1, function()
        if not current or current.closed then return end
        local left = current.ends - GetTime()
        if left <= 5.5 and not warned and seconds > 8 then
            warned = true
            Say("5 seconds left to roll for " .. current.link .. ".")
        end
        if left <= 0 then Close(true) end
        if ns.RefreshRollWindow then ns.RefreshRollWindow() end
    end)
    if ns.ShowRollWindow then ns.ShowRollWindow() end
end

-- "Name rolls 87 (1-100)" -> player, value, low, high
function ns.ParseRoll(msg)
    if type(msg) ~= "string" or ns.IsSecret(msg) then return nil end
    if not RollPattern then BuildRollPattern() end
    local player, value, low, high = msg:match(RollPattern)
    if not player then
        player, value, low, high = msg:match("^(.+) rolls (%d+) %((%d+)%-(%d+)%)$")
    end
    return player, tonumber(value), tonumber(low), tonumber(high)
end

function ns.OnSystemMessage(msg)
    if ns.OnPopupRoll then ns.OnPopupRoll(msg) end
    if not current or current.closed then return end
    local player, value, low, high = ns.ParseRoll(msg)
    if not player or not value or low ~= 1 then return end
    local kind = (high == 100 and "MS") or (high == 99 and "OS") or nil
    if not kind then return end
    local key = ns.NameKey(player)
    if current.rolls[key] then return end -- first roll counts
    current.rolls[key] = { player = player, roll = value, kind = kind, plus = kind == "MS" and ns.PlusOneIn(current.raid or (ns.CurrentRaid and ns.CurrentRaid()), player) or 0 }
    if ns.RefreshRollWindow then ns.RefreshRollWindow() end
end

-- "MS +1", "MS", "OS"
local function PlusText(r)
    if r.kind ~= "MS" and r.kind ~= "OS" then return r.kind end
    if r.kind == "MS" and (r.plus or 0) > 0 then return "MS +" .. r.plus end
    return r.kind
end

-- Record an award in tonight's raid. Takes over the matching "receives loot"
-- entry (same item, not yet awarded, last 30 minutes) or adds one.
function ns.RecordAward(roll, winner)
    local raid = roll.raid or (ns.CurrentRaid and ns.CurrentRaid())
    if roll.held then raid = roll.held.raid end
    if not raid then return nil end
    local now = time()
    local entry = roll.held and roll.held.entry
    for i = #raid.loot, 1, -1 do
        if entry then break end
        local l = raid.loot[i]
        if l.itemID == roll.itemID and not l.allPassed and now - (l.time or now) <= 1800
            and (not l.awarded or (l.autoDE and SameName(l.player, winner.player))) then
            entry = l
            break
        end
    end
    if not entry then
        local boss = raid.bosses[#raid.bosses]
        if boss and now - (boss.time or 0) > 1800 then boss = nil end
        entry = {
            itemID = roll.itemID, itemName = roll.link:match("%[(.-)%]") or ItemNameFor(roll.itemID),
            quality = (ns.ItemQualityFromLink and ns.ItemQualityFromLink(roll.link, roll.itemID)) or 4,
            count = 1, boss = boss and boss.name or nil, time = now,
            awaitingLoot = true, -- the "You receive loot" line that follows is this item
        }
        raid.loot[#raid.loot + 1] = entry
    end
    local pl = ns.RaidPlayerFor(raid, winner.player)
    entry.player = pl and pl.name or winner.player
    entry.awarded, entry.source = true, "baton"
    entry.rollType = winner.kind
    entry.rolls = {}
    if roll.rolls then
        for _, r in ipairs(ns.SortedRollOff(roll)) do
            entry.rolls[#entry.rolls + 1] = { player = r.player, choice = PlusText(r), roll = r.roll }
        end
    end
    entry.winRoll = { choice = PlusText(winner), roll = winner.roll }
    return entry
end

-- Give / DE from the master loot panel (or DE from the roll window)
-- plus: counts for +1 (nil = only main spec does). DE never does.
function ns.RecordGive(link, itemID, name, kind, raid, plus)
    local fake = { link = link, itemID = itemID, raid = raid }
    local entry = ns.RecordAward(fake, { player = name, kind = kind })
    if entry then
        if kind == "DE" then entry.plusOne = false elseif plus ~= nil then entry.plusOne = plus and true or false end
        entry.rolls, entry.assigned = nil, kind ~= "DE" or nil
        entry.winRoll = (kind == "DE" and { choice = "disenchanted" }) or { choice = kind and (kind .. " (assigned)") or "assigned" }
    end
    return entry
end

-- Called from Attendance on every "X receives loot": true if it's an item
-- already awarded (roll-off, Give or DE) before it was looted, so it isn't
-- logged twice. Matches when I looted it (then traded) or the winner did
-- (master loot hand-out).
function ns.TakeAwardedDrop(raid, itemID, who)
    local now = time()
    local me = UnitName("player")
    for i = #raid.loot, 1, -1 do
        local l = raid.loot[i]
        if l.awaitingLoot and l.itemID == itemID and now - (l.time or now) <= 1800
            and (not who or who == me or SameName(l.player, who)) then
            l.awaitingLoot = nil
            return true
        end
    end
end

function ns.AwardRoll(winner, countsPlus)
    if not current then return end
    if confirm then confirm:Hide() end
    winner = winner or current.selected or ns.SortedRollOff()[1]
    if not winner then return end
    if countsPlus == nil then countsPlus = winner.kind == "MS" end
    Close(false)
    -- Say what the winner is on now when this win counts for +1
    local now = ns.PlusOneIn(current.raid or (ns.CurrentRaid and ns.CurrentRaid()), winner.player)
    local after = countsPlus and (" · " .. winner.player .. " is now +" .. (now + 1)) or ""
    Say(string.format("%s goes to %s (%s, rolled %d)%s", current.link, winner.player, PlusText(winner), winner.roll, after), true)
    local entry = ns.RecordAward(current, winner)
    if entry then entry.plusOne = countsPlus end
    if not entry then
        print(ns.CHAT .. "not recording a raid right now, so this award isn't in History (and doesn't count for +1).")
    end
    if current.held and entry then
        -- You're holding it: they get it by trade
        entry.held, entry.awaitingLoot = "won", nil
        Say(winner.player .. ": trade " .. UnitName("player") .. " for " .. current.link .. ".")
    elseif not current.test and ns.GiveLoot then
        ns.GiveLoot(current.itemID, winner.player, current.link)
    end
    current = nil
    if ns.HideRollWindow then ns.HideRollWindow() end
    if ns.RefreshUI then ns.RefreshUI() end
    if ns.RefreshHeld then ns.RefreshHeld() end
end

-- Nobody wants it: send to the disenchanter
function ns.DisenchantRoll()
    if not current then return end
    local de = ns.Disenchanter and ns.Disenchanter()
    if not de then
        print(ns.CHAT .. "pick your disenchanter first.")
        if ns.PickDisenchanter then ns.PickDisenchanter(ns.DisenchantRoll) end
        return
    end
    if confirm then confirm:Hide() end
    Close(false)
    Say(string.format("%s goes to %s (DE)", current.link, de), true)
    if current.held then
        if ns.MarkHeldDE then ns.MarkHeldDE(current.held, de) end
        current = nil
        if ns.HideRollWindow then ns.HideRollWindow() end
        if ns.RefreshUI then ns.RefreshUI() end
        return
    end
    if not ns.RecordGive(current.link, current.itemID, de, "DE") then
        print(ns.CHAT .. "not recording a raid right now, so this isn't in History.")
    end
    if not current.test and ns.GiveLoot then ns.GiveLoot(current.itemID, de, current.link) end
    current = nil
    if ns.HideRollWindow then ns.HideRollWindow() end
    if ns.RefreshUI then ns.RefreshUI() end
end

function ns.CancelRoll(quiet)
    if not current then return end
    if confirm then confirm:Hide() end
    if not current.closed and not quiet then Say("Roll for " .. current.link .. " cancelled.") end
    if ticker then ticker:Cancel() ticker = nil end
    current = nil
    if ns.HideRollWindow then ns.HideRollWindow() end
    if ns.RefreshHeld then ns.RefreshHeld() end
end

------------------------------------------------------------------------
-- Test roll-off (/baton testroll): fake raiders roll, you can /roll too, and the
-- award goes into the "Test mode" night in the Baton window. Nothing is sent to chat.
------------------------------------------------------------------------
local TEST_ROLLERS = {
    { "Bearatrice Fluffington", "DRUID" }, { "Molly Mini", "PALADIN" }, { "Bun Bunbun", "ROGUE" },
    { "Saber Shade", "ROGUE" }, { "Airr Teressa", "PRIEST" }, { "Onehit God", "PALADIN" },
}

local function TestItemLink()
    local GetLink = C_Container and C_Container.GetContainerItemLink
    if GetLink then
        local first
        for bag = 0, 4 do
            local slots = C_Container.GetContainerNumSlots and ns.SafeCall(C_Container.GetContainerNumSlots, bag) or 0
            for slot = 1, slots do
                local link = ns.SafeCall(GetLink, bag, slot)
                if type(link) == "string" and not ns.IsSecret(link) and link:find("|Hitem:") then
                    local id = tonumber(link:match("item:(%d+)"))
                    local q = id and ns.ItemQualityFromLink and ns.ItemQualityFromLink(link, id)
                    if q and q >= 2 then return link end
                    first = first or link
                end
            end
        end
        if first then return first end
    end
    return "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury, Blessed Blade of the Windseeker]|h|r"
end

local function TestRaid()
    local day = date("%Y-%m-%d")
    local id = "test-" .. day
    local raid = ns.db.raids[id]
    if not raid then
        raid = { id = id, date = day, started = time(), instance = "Test mode", test = true,
            players = {}, bosses = {}, loot = {} }
        ns.db.raids[id] = raid
    end
    local me = UnitName("player")
    local everyone = { { me, select(2, UnitClass("player")) } }
    for _, r in ipairs(TEST_ROLLERS) do everyone[#everyone + 1] = r end
    for _, r in ipairs(everyone) do
        local key = ns.NameKey(r[1])
        if key and not raid.players[key] then
            raid.players[key] = { name = r[1], class = r[2], kills = {}, firstSeen = time(), lastSeen = time(), signed = true }
        end
    end
    return raid
end

ns.TEST_ROLLERS = TEST_ROLLERS
ns.TestRaid = function() return TestRaid() end

-- A few real Forever drops (from The Barrow Deeps) for the test scenarios
ns.TEST_ITEMS = {
    { link = "|cnIQ4:|Hitem:278933::::|h[Riptide Pendant]|h|r", itemID = 278933, name = "Riptide Pendant", quality = 4 },
    { link = "|cnIQ4:|Hitem:278657::::|h[Deepwell Armguards]|h|r", itemID = 278657, name = "Deepwell Armguards", quality = 4 },
    { link = "|cnIQ3:|Hitem:277172::::|h[Corrupted Chillhowl Shard]|h|r", itemID = 277172, name = "Corrupted Chillhowl Shard", quality = 3 },
    { link = "|cnIQ2:|Hitem:7080::::|h[Essence of Water]|h|r", itemID = 7080, name = "Essence of Water", quality = 2 },
}

-- The open test roll-off, if any (for the Test mode tab)
function ns.TestRollState() return current and current.test and current or nil end

-- Remove every test night (and any open test roll-off)
function ns.ClearTestData()
    if current and current.test then ns.CancelRoll() end
    local n = 0
    for id, r in pairs(ns.db.raids) do
        if r.test then ns.db.raids[id] = nil n = n + 1 end
    end
    print(ns.CHAT .. (n > 0 and "test data cleared." or "no test data to clear."))
    if ns.RefreshUI then ns.RefreshUI() end
end

function ns.TestRoll(itemLink)
    if current and not current.closed then
        print(ns.CHAT .. "a roll for " .. current.link .. " is still open. Award or cancel it first.")
        ns.ShowRollWindow()
        return
    end
    local raid = TestRaid()
    local link = itemLink or TestItemLink()
    local id = tonumber(link:match("item:(%d+)"))
    -- Give Molly an earlier main-spec win so a +1 shows up
    local seeded = false
    for _, l in ipairs(raid.loot) do if l.awarded then seeded = true break end end
    if not seeded then
        raid.loot[#raid.loot + 1] = {
            player = "Molly Mini", itemID = id, itemName = link:match("%[(.-)%]") or "Test item", quality = 4, count = 1,
            time = time() - 600, awarded = true, source = "baton", rollType = "MS", winRoll = { choice = "MS", roll = 88 },
        }
    end
    ns.StartRoll(link, 15, raid)
    print(ns.CHAT .. "test roll-off: fake raiders are rolling. Join in with /roll (main spec) or /roll 99 (off spec), then click Award. The result goes into the \"Test mode\" night in the Baton window (/ba).")
    local fmt = RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)"
    for i, r in ipairs(TEST_ROLLERS) do
        local high = (i == 3 or i == 5) and 99 or 100
        C_Timer.After(0.8 * i + math.random() * 1.5, function()
            if current and current.test and not current.closed then
                ns.OnSystemMessage(string.format(fmt, r[1], math.random(1, high), 1, high))
            end
        end)
    end
end

------------------------------------------------------------------------
-- Roll window
------------------------------------------------------------------------
local win
local ROWS = 8

-- Rolls in the same tier as the best one can win: MS +0 beats MS +1 beats OS
local function SameTier(a, b)
    return a and b and a.kind == b.kind and (a.kind ~= "MS" or a.plus == b.plus)
end

local function TierText(e)
    if e.kind == "MS" then return e.plus > 0 and ("MS +" .. e.plus) or "MS" end
    return "OS"
end

-- Players tied with the top roll (same tier, same number), or nil
local function TieWith(list)
    local top, tied = list[1], {}
    if not top then return nil end
    for i = 2, #list do
        local e = list[i]
        if SameTier(top, e) and e.roll == top.roll then tied[#tied + 1] = e.player end
    end
    return #tied > 0 and tied or nil
end

ns.RollSameTier, ns.RollTieWith, ns.RollTierText = SameTier, TieWith, TierText

------------------------------------------------------------------------
-- Award confirmation (like Gargul's): item, winner, how they won, ties
------------------------------------------------------------------------
local function ShowConfirm(target, list)
    if not confirm then
        confirm = Skin.LootLayer(Skin.Window("BatonAwardConfirm", 340, 222, "Award item"))
        confirm:SetFrameStrata("FULLSCREEN_DIALOG")
        confirm.item = Skin.Text(confirm, Skin.FontLarge)
        confirm.item:SetPoint("TOPLEFT", 18, -48)
        confirm.item:SetPoint("RIGHT", confirm, "RIGHT", -18, 0)
        confirm.item:SetJustifyH("LEFT")
        confirm.who = Skin.Text(confirm, Skin.FontTitle)
        confirm.who:SetPoint("TOPLEFT", confirm.item, "BOTTOMLEFT", 0, -12)
        confirm.how = Skin.Text(confirm, Skin.FontSmall)
        confirm.how:SetPoint("TOPLEFT", confirm.who, "BOTTOMLEFT", 0, -6)
        confirm.how:SetPoint("RIGHT", confirm, "RIGHT", -18, 0)
        confirm.how:SetJustifyH("LEFT")
        -- Counts for +1? On for main spec, off for off spec; change it here
        confirm.plusLabel = Skin.Text(confirm)
        confirm.plusLabel:SetPoint("BOTTOMLEFT", 18, 60)
        confirm.plusLabel:SetText("Counts as +1")
        confirm.plusNote = Skin.Text(confirm, Skin.FontSmall)
        confirm.plusNote:SetPoint("LEFT", confirm.plusLabel, "RIGHT", 8, 0)
        confirm.plus = Skin.Toggle(confirm, function(on) confirm.plusOn = on confirm.plusNote:SetText("") end)
        confirm.plus:SetPoint("BOTTOMRIGHT", -18, 58)
        confirm.yes = Skin.Button(confirm, "Award", 150, 30, "primary")
        confirm.yes:SetPoint("BOTTOMLEFT", 18, 16)
        confirm.yes:SetScript("OnClick", function()
            local t = confirm.target
            confirm:Hide()
            if t then ns.AwardRoll(t, confirm.plusOn) end
        end)
        confirm.no = Skin.Button(confirm, "Cancel", 110, 30, "ghost")
        confirm.no:SetPoint("BOTTOMRIGHT", -18, 16)
        confirm.no:SetScript("OnClick", function() confirm:Hide() end)
    end
    confirm.target = target
    local _, class = UnitClass(target.player)
    confirm.item:SetText(current.link)
    confirm.who:SetText("to " .. ns.ColorName(target.player, class) .. "?")
    local how = string.format("%s, rolled %d", TierText(target), target.roll)
    local best = list[1]
    if best and target ~= best and not SameTier(target, best) then
        how = how .. "\n" .. Skin.WARN .. "Not the top roll: " .. best.player .. " has " .. TierText(best) .. " " .. best.roll .. ".|r"
    elseif best and target ~= best then
        how = how .. "\n" .. Skin.WARN .. "Not the top roll: " .. best.player .. " rolled " .. best.roll .. ".|r"
    end
    local tied = target == best and TieWith(list)
    if tied then
        how = how .. "\n" .. Skin.WARN .. "Tied with " .. table.concat(tied, ", ") .. ". Cancel and have them /roll again, or award anyway.|r"
    end
    if not current.closed then
        how = how .. "\n" .. Skin.MUTED .. "Rolls are still open; awarding closes them.|r"
    end
    confirm.how:SetText(Skin.MUTED .. how .. "|r")
    confirm.plusOn = target.kind == "MS"
    confirm.plus:SetChecked(confirm.plusOn)
    Skin.PlaceUnder(confirm, win)
    confirm.plusNote:SetText(Skin.DIM .. (confirm.plusOn and "(main spec)" or "(off spec)") .. "|r")
    confirm:Show()
end

function ns.ConfirmAward()
    if not current then return end
    local list = ns.SortedRollOff()
    local target = current.selected or list[1]
    if target then ShowConfirm(target, list) end
end

function ns.HideRollWindow()
    if win then win:Hide() end
    if ns.RefreshMLPanel then ns.RefreshMLPanel() end
end

function ns.RefreshRollWindow()
    if ns.RefreshMLPanel then ns.RefreshMLPanel() end
    if not win or not win:IsShown() then return end
    local r = current
    if not r then win:Hide() return end
    win.item:SetText(r.link)
    local q = ns.ItemQualityFromLink and ns.ItemQualityFromLink(r.link, r.itemID)
    win.icon:SetItem(r.itemID, q)
    local qc = Skin.QUALITY_RGB[q or 4] or Skin.QUALITY_RGB[4]
    win.bar:SetStatusBarColor(qc[1], qc[2], qc[3], 1)
    local left = math.max(0, math.ceil(r.ends - GetTime()))
    win.timer:SetText(r.closed and (Skin.MUTED .. "Closed|r") or (Skin.ACCENT .. left .. "s|r"))
    win.sr:SetText(Skin.MUTED .. "MS beats OS · lowest +1 wins · then highest roll|r")
    local list = ns.SortedRollOff(r)
    if r.selected and not r.rolls[ns.NameKey(r.selected.player)] then r.selected = nil end
    -- Who is tied for the top spot (shown with a TIE tag)
    local tiedSet = {}
    local tiedTop = TieWith(list)
    if tiedTop then
        tiedSet[list[1].player] = true
        for _, n in ipairs(tiedTop) do tiedSet[n] = true end
    end
    for i = 1, ROWS do
        local row, e = win.rows[i], list[i]
        row.entry = e
        if e then
            local _, class = UnitClass(e.player)
            Skin.ClassIcon(row.class, class)
            row.name:SetText(ns.ColorName(e.player, class))
            local contender = SameTier(e, list[1])
            row.kind:SetText(e.kind == "MS" and (Skin.GOOD .. "MS|r") or (Skin.INFO .. "OS|r"))
            if e.kind == "MS" and e.plus > 0 then row.plus:SetLabel("+" .. e.plus) row.plus:Show() else row.plus:Hide() end
            local tiedHere = tiedSet[e.player] or false
            row.tie:SetShown(tiedHere)
            local leading = e == list[1] and not tiedHere
            row.lead:SetShown(leading)
            row.leadTint:SetShown(leading)
            row.roll:SetText((leading and Skin.ACCENT or "") .. tostring(e.roll) .. (leading and "|r" or ""))
            row:SetAlpha(contender and 1 or 0.4)
            row.sel:SetShown(r.selected ~= nil and e == r.selected)
            row:Show()
        else
            row:Hide()
        end
    end
    win.empty:SetShown(#list == 0)
    win.more:SetText(#list > ROWS and (Skin.MUTED .. "+" .. (#list - ROWS) .. " more|r") or "")
    local target = r.selected or list[1]
    win.award:SetEnabled(target ~= nil)
    win.award:SetText(target and ("Award to " .. ns.FirstName(target.player)) or "Award")
    local tied = not r.selected and TieWith(list)
    if tied then
        win.sr:SetText(Skin.WARN .. "Tie: " .. list[1].player .. " and " .. table.concat(tied, ", ") .. " · have them /roll again|r")
    elseif list[1] and #list > 1 and not SameTier(list[1], list[#list]) then
        win.sr:SetText(Skin.MUTED .. "Greyed-out rolls can't win: " ..
            (list[1].kind == "MS" and (list[1].plus == 0 and "MS beats MS +1 and OS" or "lower +1 goes first") or "") .. "|r")
    end
    win.stop:SetText(r.closed and "Cancel" or "Stop rolls")
    local mine = r.rolls[ns.NameKey(UnitName("player") or "")]
    win.myMS:SetShown(not r.closed and not mine)
    win.myOS:SetShown(not r.closed and not mine)
end

local function CreateRollWindow()
    win = Skin.LootLayer(Skin.Window("BatonRollFrame", 360, 180 + ROWS * 26, "Roll-off"))
    win:SetPoint("CENTER", UIParent, "CENTER", 300, 80)
    if ns.db.rollPos then
        win:ClearAllPoints()
        win:SetPoint(ns.db.rollPos[1], UIParent, ns.db.rollPos[1], ns.db.rollPos[2], ns.db.rollPos[3])
    end
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, _, x, y = self:GetPoint()
        ns.db.rollPos = { p, x, y }
    end)
    win.timer = Skin.Text(win, Skin.FontLarge)
    win.timer:SetPoint("TOPRIGHT", -42, -17)

    -- Item: icon with a quality border, then the name (hover for the tooltip)
    local itemBtn = CreateFrame("Button", nil, win)
    itemBtn:SetPoint("TOPLEFT", 18, -46)
    itemBtn:SetPoint("RIGHT", win, "RIGHT", -18, 0)
    itemBtn:SetHeight(32)
    win.icon = Skin.ItemIcon(itemBtn, 32)
    win.icon:SetPoint("LEFT")
    win.item = Skin.Text(itemBtn, Skin.FontLarge)
    win.item:SetPoint("LEFT", win.icon, "RIGHT", 10, 0)
    win.item:SetPoint("RIGHT", itemBtn, "RIGHT", -122, 0)
    win.item:SetJustifyH("LEFT")
    win.item:SetWordWrap(false)
    -- Your own roll (the raider popup skips roll-offs you run)
    win.myOS = Skin.Button(win, "Roll OS", 56, 22, "ghost")
    win.myOS:SetPoint("TOPRIGHT", -18, -51)
    win.myOS:SetScript("OnClick", function() if RandomRoll then RandomRoll(1, 99) end end)
    win.myMS = Skin.Button(win, "Roll MS", 58, 22)
    win.myMS:SetPoint("RIGHT", win.myOS, "LEFT", -4, 0)
    win.myMS:SetScript("OnClick", function() if RandomRoll then RandomRoll(1, 100) end end)

    -- Countdown bar, like the raider popup
    local track = CreateFrame("Frame", nil, win, "BackdropTemplate")
    track:SetPoint("TOPLEFT", 18, -88)
    track:SetPoint("RIGHT", win, "RIGHT", -18, 0)
    track:SetHeight(4)
    Skin.Backdrop(track, { 0.047, 0.051, 0.067, 1 }, Skin.C.border)
    win.bar = CreateFrame("StatusBar", nil, track)
    win.bar:SetPoint("TOPLEFT", 1, -1)
    win.bar:SetPoint("BOTTOMRIGHT", -1, 1)
    win.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    win.bar:SetStatusBarColor(Skin.C.accent[1], Skin.C.accent[2], Skin.C.accent[3], 1)
    local elapsed = 0
    win:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.1 or not current then return end
        elapsed = 0
        win.bar:SetMinMaxValues(0, current.seconds or 20)
        win.bar:SetValue(current.closed and 0 or math.max(0, current.ends - GetTime()))
    end)
    itemBtn:SetScript("OnEnter", function(self)
        if not current then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        pcall(GameTooltip.SetHyperlink, GameTooltip, current.link)
        GameTooltip:Show()
    end)
    itemBtn:SetScript("OnLeave", GameTooltip_Hide)

    win.sr = Skin.Text(win, Skin.FontSmall)
    win.sr:SetPoint("TOPLEFT", 18, -100)
    win.sr:SetPoint("RIGHT", win, "RIGHT", -18, 0)
    win.sr:SetJustifyH("LEFT")

    win.rows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Button", nil, win)
        row:SetPoint("TOPLEFT", 12, -116 - (i - 1) * 26)
        row:SetPoint("RIGHT", win, "RIGHT", -12, 0)
        row:SetHeight(24)
        Skin.RowBackground(row, i)
        row.sel = Skin.Selection(row)
        -- Gold edge and tint on the roll that would win
        row.lead = row:CreateTexture(nil, "ARTWORK")
        row.lead:SetPoint("TOPLEFT")
        row.lead:SetPoint("BOTTOMLEFT")
        row.lead:SetWidth(3)
        row.lead:SetColorTexture(Skin.C.accent[1], Skin.C.accent[2], Skin.C.accent[3], 1)
        row.leadTint = row:CreateTexture(nil, "BACKGROUND", nil, 1)
        row.leadTint:SetAllPoints()
        row.leadTint:SetColorTexture(Skin.C.accent[1], Skin.C.accent[2], Skin.C.accent[3], 0.08)
        row.class = row:CreateTexture(nil, "ARTWORK")
        row.class:SetSize(16, 16)
        row.class:SetPoint("LEFT", 10, 0)
        row.name = Skin.Text(row)
        row.name:SetPoint("LEFT", row.class, "RIGHT", 6, 0)
        row.tie = Skin.Tag(row, "TIE", { 0.94, 0.39, 0.43 })
        row.tie:SetLabel("TIE")
        row.tie:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
        row.roll = Skin.Text(row, Skin.FontLarge)
        row.roll:SetPoint("RIGHT", -10, 0)
        row.kind = Skin.Text(row, Skin.FontSmall)
        row.kind:SetPoint("RIGHT", -48, 0)
        row.plus = Skin.Tag(row, "+1", { 0.94, 0.75, 0.38 })
        row.plus:SetPoint("RIGHT", row.kind, "LEFT", -6, 0)
        row:SetScript("OnClick", function(self)
            if current and self.entry then
                current.selected = (current.selected == self.entry) and nil or self.entry
                ns.RefreshRollWindow()
            end
        end)
        win.rows[i] = row
    end
    win.empty = Skin.Text(win, Skin.FontSmall)
    win.empty:SetPoint("TOP", 0, -132)
    win.empty:SetText(Skin.DIM .. "Waiting for /roll…|r")
    win.more = Skin.Text(win, Skin.FontSmall)
    win.more:SetPoint("TOPLEFT", 18, -118 - ROWS * 26)

    win.award = Skin.Button(win, "Award", 150, 30, "primary")
    win.award:SetPoint("BOTTOMLEFT", 12, 12)
    win.award:SetScript("OnClick", function() ns.ConfirmAward() end)
    Skin.Tooltip(win.award, "Award", "Asks you to confirm, then announces the winner in raid and records it in tonight's loot log. Click a name first to pick someone other than the top roll.")
    win.de = Skin.Button(win, "DE", 50, 30, "ghost")
    win.de:SetPoint("LEFT", win.award, "RIGHT", 6, 0)
    win.de:SetScript("OnClick", function() ns.DisenchantRoll() end)
    Skin.Tooltip(win.de, "Disenchant", "Nobody needs it: send it to your disenchanter (set it in the master loot panel or with /ba de <name>).")
    win.stop = Skin.Button(win, "Stop rolls", 110, 30)
    win.stop:SetPoint("BOTTOMRIGHT", -12, 12)
    win.stop:SetScript("OnClick", function()
        if current and not current.closed then Close(true) else ns.CancelRoll() end
    end)
    win.close:SetScript("OnClick", function() win:Hide() end)
end

function ns.ShowRollWindow()
    if not current then return end
    -- The master loot window is open: the roll-off lives in it
    if ns.MLPanelTakesRoll and ns.MLPanelTakesRoll() then
        if win then win:Hide() end
        return
    end
    if not win then CreateRollWindow() end
    -- Rolling from a loot window: line up beside it and the master loot panel
    if Skin.PlaceBeside(win, "BatonRollFrame") then
        -- placed
    elseif ns.db.rollPos then
        win:SetPoint(ns.db.rollPos[1], UIParent, ns.db.rollPos[1], ns.db.rollPos[2], ns.db.rollPos[3])
    else
        win:SetPoint("CENTER", UIParent, "CENTER", 300, 80)
    end
    win:Show()
    ns.RefreshRollWindow()
end
