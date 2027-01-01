-- Baton: master loot panel and disenchanter.
--
-- When you're the master looter and open a boss's loot, a panel opens beside
-- the loot window with each item and three buttons:
--   Roll  starts a roll-off (the winner is handed the item automatically)
--   Give  pick a raider, confirm main spec / off spec, and hand it over
--   DE    send it to the raid's disenchanter (set at the top of the panel or
--         with /baton de <name>); recorded as disenchanted, never counts for +1
-- If the loot window is closed when a roll-off is awarded, the item is handed
-- over the next time you open that loot.

local _, ns = ...
local Skin = ns.Skin

local panel, picker
local pendingGive = {} -- awarded items waiting to be handed over: { itemID, link, name, time }
local testML -- test mode: { items = {...}, cands = {...} } stands in for a real corpse

local function SameName(a, b)
    if not a or not b then return false end
    return ns.NameKey(a) == ns.NameKey(b) or ns.FirstName(a) == ns.FirstName(b)
end

local function ItemID(link) return tonumber((link or ""):match("item:(%d+)")) end

------------------------------------------------------------------------
-- Master loot API, guarded
------------------------------------------------------------------------
function ns.IsMasterLooter()
    if testML then return true end
    if not IsInGroup() then return false end
    local method, partyID, raidID
    if GetLootMethod then
        method, partyID, raidID = ns.SafeCall(GetLootMethod)
    elseif C_PartyInfo and C_PartyInfo.GetLootMethod then
        method, partyID, raidID = ns.SafeCall(C_PartyInfo.GetLootMethod)
        if type(method) == "number" then method = (method == 2) and "master" or "other" end
    end
    if ns.IsSecret(method) or method ~= "master" then return false end
    if IsInRaid() then
        return raidID ~= nil and not ns.IsSecret(raidID) and UnitIsUnit("raid" .. raidID, "player")
    end
    return partyID == 0
end

-- Loot window items worth master looting: { slot, link, itemID, icon, quality }
local function LootItems()
    local out = {}
    if testML then
        for i, it in ipairs(testML.items) do
            out[#out + 1] = { slot = i, link = it.link, itemID = it.itemID, quality = it.quality }
        end
        return out
    end
    local n = ns.SafeCall(GetNumLootItems) or 0
    local threshold = (GetLootThreshold and ns.SafeCall(GetLootThreshold)) or 2
    for slot = 1, n do
        local link = ns.SafeCall(GetLootSlotLink, slot)
        if type(link) == "string" and not ns.IsSecret(link) and link:find("|Hitem:") then
            local icon, _, _, _, quality = ns.SafeCall(GetLootSlotInfo, slot)
            local id = ItemID(link)
            quality = (not ns.IsSecret(quality) and quality) or (ns.ItemQualityFromLink and ns.ItemQualityFromLink(link, id)) or 0
            if quality >= threshold then
                out[#out + 1] = { slot = slot, link = link, itemID = id, icon = icon, quality = quality }
            end
        end
    end
    return out
end

-- Who can receive this slot: { { index, name, class } }
local function Candidates(slot)
    local out = {}
    if testML then
        for i, c in ipairs(testML.cands) do out[#out + 1] = { index = i, name = c.name, class = c.class } end
        return out
    end
    for i = 1, 40 do
        local name = GetMasterLootCandidate and ns.SafeCall(GetMasterLootCandidate, slot, i)
        if name and not ns.IsSecret(name) then
            local _, class = UnitClass(name)
            out[#out + 1] = { index = i, name = name, class = class }
        end
    end
    return out
end

-- Hand an item in the open loot window to a player. Returns true if sent.
local function GiveNow(itemID, name)
    if testML then
        for i, it in ipairs(testML.items) do
            if it.itemID == itemID then
                table.remove(testML.items, i)
                if ns.RefreshMLPanel then ns.RefreshMLPanel() end
                return true
            end
        end
        return false
    end
    if not ns.IsMasterLooter() or not GiveMasterLoot then return false end
    for _, it in ipairs(LootItems()) do
        if it.itemID == itemID then
            for _, c in ipairs(Candidates(it.slot)) do
                if SameName(c.name, name) then
                    return (pcall(GiveMasterLoot, it.slot, c.index))
                end
            end
            print(ns.CHAT .. name .. " can't receive " .. it.link .. " (not eligible or out of range).")
            return false
        end
    end
    return false
end

-- Hand over everything awarded but not given yet. Called after an award
-- (a few times, in case the loot list is still updating from the last
-- give), whenever the loot window opens or changes, and by "Give now".
local function RetryPending()
    for i = #pendingGive, 1, -1 do
        local g = pendingGive[i]
        if time() - g.time > 1800 or GiveNow(g.itemID, g.name) then table.remove(pendingGive, i) end
    end
    if ns.RefreshMLPanel then ns.RefreshMLPanel() end
    return #pendingGive == 0
end
ns.RetryPendingGives = RetryPending

local function LootOpen()
    return (ns.SafeCall(GetNumLootItems) or 0) > 0
end

-- Used after a roll-off award: give it now; if the loot list isn't ready,
-- keep trying for a few seconds, then hand it over the next time the
-- loot is open
function ns.GiveLoot(itemID, name, link)
    if GiveNow(itemID, name) then return true end
    if not ns.IsMasterLooter() then return false end
    pendingGive[#pendingGive + 1] = { itemID = itemID, link = link, name = name, time = time() }
    if ns.RefreshMLPanel then ns.RefreshMLPanel() end
    for _, delay in ipairs({ 0.3, 0.8, 1.5, 2.5, 4 }) do
        C_Timer.After(delay, function()
            if #pendingGive == 0 then return end
            RetryPending()
        end)
    end
    C_Timer.After(4.5, function()
        for _, g in ipairs(pendingGive) do
            if g.itemID == itemID and g.name == name then
                print(ns.CHAT .. (LootOpen() and ("still handing " .. (link or "the item") .. " to " .. name .. ". Click Give now on the master loot panel.")
                    or ("open the boss's loot again and Baton will hand " .. (link or "the item") .. " to " .. name .. ".")))
                return
            end
        end
    end)
    return false
end

------------------------------------------------------------------------
-- Disenchanter (per raid; remembered until you change it)
------------------------------------------------------------------------
function ns.Disenchanter()
    local raid = ns.CurrentRaid and ns.CurrentRaid()
    return (raid and raid.enchanter) or ns.db.enchanter
end

-- An item handed to the disenchanter through the game's own master loot
-- menu (not Baton's buttons): log it as disenchanted. Needs master loot on,
-- an item at or above the loot threshold, and no roll attached to it.
function ns.MarkDisenchantGive(raid, entry)
    if not entry or entry.winRoll or entry.rollType then return false end
    local de = (raid and raid.enchanter) or ns.db.enchanter
    if not de or not SameName(de, entry.player) then return false end
    local method
    if GetLootMethod then
        method = ns.SafeCall(GetLootMethod)
    elseif C_PartyInfo and C_PartyInfo.GetLootMethod then
        method = ns.SafeCall(C_PartyInfo.GetLootMethod)
        if type(method) == "number" then method = (method == 2) and "master" or "other" end
    end
    if ns.IsSecret(method) or method ~= "master" then return false end
    local threshold = GetLootThreshold and ns.SafeCall(GetLootThreshold)
    if type(threshold) == "number" and not ns.IsSecret(threshold) and (entry.quality or 0) < threshold then return false end
    entry.rollType, entry.awarded, entry.autoDE = "DE", true, true
    entry.winRoll = { choice = "disenchanted" }
    return true
end

------------------------------------------------------------------------
-- Guild banker: who guild bank items (BoEs and the like) go to
------------------------------------------------------------------------
function ns.Banker()
    local raid = ns.CurrentRaid and ns.CurrentRaid()
    return (raid and raid.banker) or ns.db.banker
end

function ns.SetBanker(name)
    name = name and ns.Trim(name)
    if name == "" then name = nil end
    ns.db.banker = name
    local raid = ns.CurrentRaid and ns.CurrentRaid()
    if raid then raid.banker = name end
    print(ns.CHAT .. (name and ("guild banker set to " .. name .. ".") or "guild banker cleared."))
    if ns.RefreshHeld then ns.RefreshHeld() end
    if ns.RefreshUI then ns.RefreshUI() end
end

function ns.SetDisenchanter(name)
    name = name and ns.Trim(name)
    if name == "" then name = nil end
    ns.db.enchanter = name
    local raid = ns.CurrentRaid and ns.CurrentRaid()
    if raid then raid.enchanter = name end
    print(ns.CHAT .. (name and ("disenchanter set to " .. name .. ".") or "disenchanter cleared."))
    if ns.RefreshUI then ns.RefreshUI() elseif ns.RefreshMLPanel then ns.RefreshMLPanel() end
end

------------------------------------------------------------------------
-- Player picker: three columns of players (class icon, name, +1 tonight),
-- grouped by class, with a search box. Type a few letters, Enter picks the
-- first match.
------------------------------------------------------------------------
local PICK_COLS, PICK_W, PICK_H = 3, 172, 24
local CLASS_ORDER = { WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, SHAMAN = 6, MAGE = 7, WARLOCK = 8, DRUID = 9, DEATHKNIGHT = 10, MONK = 11, DEMONHUNTER = 12, EVOKER = 13 }

local function LayoutPicker()
    local q = (picker.search:GetText() or ""):lower()
    local shown = {}
    for _, p in ipairs(picker.people) do
        if q == "" or (p.name or ""):lower():find(q, 1, true) then shown[#shown + 1] = p end
    end
    picker.shown = shown
    local top = picker.itemLine:IsShown() and -112 or -80
    local rowsN = math.max(1, math.ceil(#shown / PICK_COLS))
    for i, b in ipairs(picker.buttons) do
        local p = shown[i]
        b.person = p
        if p then
            local col, row = (i - 1) % PICK_COLS, math.floor((i - 1) / PICK_COLS)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 16 + col * (PICK_W + 6), top - row * (PICK_H + 2))
            Skin.ClassIcon(b.class, p.class)
            b.text:SetText(ns.ColorName(p.name, p.class))
            local plus = ns.PlusOne and ns.PlusOne(p.name) or 0
            if plus > 0 then b.plus:SetLabel("+" .. plus) b.plus:Show() else b.plus:Hide() end
            b:Show()
        else
            b:Hide()
        end
    end
    picker.none:SetShown(#shown == 0)
    picker:SetHeight(-top + rowsN * (PICK_H + 2) + 18)
end

local function ShowPicker(title, people, onPick, item)
    if not picker then
        picker = Skin.LootLayer(Skin.Window("BatonPlayerPicker", 16 * 2 + PICK_COLS * PICK_W + (PICK_COLS - 1) * 6, 300, "Pick a player"))
        picker:SetFrameStrata("FULLSCREEN_DIALOG")
        picker.title:SetPoint("RIGHT", picker, "RIGHT", -44, 0)
        picker.title:SetWordWrap(false)
        -- The item being given
        picker.itemLine = CreateFrame("Frame", nil, picker)
        picker.itemLine:SetPoint("TOPLEFT", 16, -46)
        picker.itemLine:SetPoint("RIGHT", picker, "RIGHT", -16, 0)
        picker.itemLine:SetHeight(26)
        picker.itemIcon = Skin.ItemIcon(picker.itemLine, 24)
        picker.itemIcon:SetPoint("LEFT")
        picker.itemText = Skin.Text(picker.itemLine)
        picker.itemText:SetPoint("LEFT", picker.itemIcon, "RIGHT", 8, 0)
        picker.itemText:SetPoint("RIGHT", picker.itemLine, "RIGHT", 0, 0)
        picker.itemText:SetJustifyH("LEFT")
        picker.itemText:SetWordWrap(false)
        -- Search box
        local sb = CreateFrame("EditBox", nil, picker, "BackdropTemplate")
        sb:SetHeight(24)
        sb:SetAutoFocus(false)
        sb:SetFontObject(Skin.FontNormal or Skin.FontSmall)
        sb:SetTextInsets(8, 8, 0, 0)
        Skin.Backdrop(sb, Skin.C.surface2, Skin.C.border)
        sb.hint = Skin.Text(sb, Skin.FontSmall)
        sb.hint:SetPoint("LEFT", 8, 0)
        sb.hint:SetText(Skin.DIM .. "Type a name, Enter picks the first|r")
        sb:SetScript("OnTextChanged", function(self)
            self.hint:SetShown((self:GetText() or "") == "")
            LayoutPicker()
        end)
        sb:SetScript("OnEnterPressed", function(self)
            local p = picker.shown and picker.shown[1]
            self:ClearFocus()
            if p then
                picker:Hide()
                if picker.onPick then picker.onPick(p) end
            end
        end)
        sb:SetScript("OnEscapePressed", function(self) self:ClearFocus() picker:Hide() end)
        picker.search = sb
        picker.none = Skin.Text(picker, Skin.FontSmall)
        picker.none:SetText(Skin.MUTED .. "Nobody matches.|r")
        picker.buttons = {}
        for i = 1, 40 do
            local b = CreateFrame("Button", nil, picker, "BackdropTemplate")
            b:SetSize(PICK_W, PICK_H)
            Skin.Backdrop(b, Skin.C.surface, Skin.C.border)
            b.class = b:CreateTexture(nil, "ARTWORK")
            b.class:SetSize(16, 16)
            b.class:SetPoint("LEFT", 6, 0)
            b.text = Skin.Text(b, Skin.FontSmall)
            b.text:SetPoint("LEFT", b.class, "RIGHT", 6, 0)
            b.text:SetPoint("RIGHT", b, "RIGHT", -34, 0)
            b.text:SetJustifyH("LEFT")
            b.text:SetWordWrap(false)
            b.plus = Skin.Tag(b, "+1", { 0.94, 0.75, 0.38 })
            b.plus:SetPoint("RIGHT", -5, 0)
            b:SetScript("OnEnter", function(self) self:SetBackdropColor(Skin.C.hover[1], Skin.C.hover[2], Skin.C.hover[3], 1) end)
            b:SetScript("OnLeave", function(self) self:SetBackdropColor(Skin.C.surface[1], Skin.C.surface[2], Skin.C.surface[3], 1) end)
            b:SetScript("OnClick", function(self)
                picker:Hide()
                if picker.onPick and self.person then picker.onPick(self.person) end
            end)
            picker.buttons[i] = b
        end
    end
    picker.title:SetText(title)
    picker.onPick = onPick
    -- Item line (for Give); the search box sits below it
    picker.itemLine:SetShown(item ~= nil)
    if item then
        picker.itemIcon:SetItem(ItemID(item.link), item.quality, item.icon)
        picker.itemText:SetText(item.link)
    end
    picker.search:ClearAllPoints()
    picker.search:SetPoint("TOPLEFT", 16, item and -78 or -46)
    picker.search:SetPoint("RIGHT", picker, "RIGHT", -16, 0)
    picker.none:ClearAllPoints()
    picker.none:SetPoint("TOPLEFT", 18, item and -118 or -86)
    -- Grouped by class, then by name
    table.sort(people, function(a, b)
        local ca, cb = CLASS_ORDER[a.class or ""] or 99, CLASS_ORDER[b.class or ""] or 99
        if ca ~= cb then return ca < cb end
        return (a.name or "") < (b.name or "")
    end)
    picker.people = people
    picker.search:SetText("")
    LayoutPicker()
    -- Over the master loot window when it's open, else beside the loot window
    local ml = _G.BatonMLFrame
    if ml and ml:IsShown() then
        picker:ClearAllPoints()
        picker:SetPoint("TOP", ml, "TOP", 0, -40)
    elseif not Skin.PlaceBeside(picker, "BatonPlayerPicker") then
        picker:SetPoint("CENTER")
    end
    picker:Show()
end

local function GroupPeople()
    local out = {}
    if testML then
        for _, c in ipairs(testML.cands) do out[#out + 1] = { name = c.name, class = c.class } end
        return out
    end
    for _, m in ipairs(ns.ReadGroup()) do out[#out + 1] = { name = m.name, class = m.class } end
    return out
end

-- Pick anyone in the group (Held loot's "Give to…")
function ns.PickPlayer(title, onPick)
    ShowPicker(title or "Pick a player", GroupPeople(), onPick)
end

function ns.PickBanker(andThen)
    ShowPicker("Guild banker", GroupPeople(), function(p)
        ns.SetBanker(p.name)
        if andThen then andThen() end
    end)
end

function ns.PickDisenchanter(andThen)
    ShowPicker("Disenchanter", GroupPeople(), function(p)
        ns.SetDisenchanter(p.name)
        if andThen then andThen() end
    end)
end

-- Right-click a player (raid or party frame, target, chat name) →
-- "Set as disenchanter". Uses the game's menu system where it exists.
local function AddDisenchanterToMenu(_, root, ctx)
    if not ctx or not root or not root.CreateButton then return end
    local name
    if ctx.unit and UnitIsPlayer and UnitIsPlayer(ctx.unit) then name = GetUnitName and GetUnitName(ctx.unit, true) or UnitName(ctx.unit) end
    name = name or ctx.name
    if type(name) ~= "string" or ns.IsSecret(name) or name == "" then return end
    name = name:gsub("%-.*$", "")
    if root.CreateDivider then root:CreateDivider() end
    if root.CreateTitle then root:CreateTitle("Baton") end
    local cur = ns.Disenchanter()
    if cur and ns.FirstName(cur) == ns.FirstName(name) then
        root:CreateButton("Stop being disenchanter", function() ns.SetDisenchanter(nil) end)
    else
        root:CreateButton("Set as disenchanter", function() ns.SetDisenchanter(name) end)
    end
    local bank = ns.Banker()
    if bank and ns.FirstName(bank) == ns.FirstName(name) then
        root:CreateButton("Stop being guild banker", function() ns.SetBanker(nil) end)
    else
        root:CreateButton("Set as guild banker", function() ns.SetBanker(name) end)
    end
end

if Menu and Menu.ModifyMenu then
    for _, tag in ipairs({ "MENU_UNIT_SELF", "MENU_UNIT_PLAYER", "MENU_UNIT_PARTY", "MENU_UNIT_RAID_PLAYER",
        "MENU_UNIT_RAID", "MENU_UNIT_FRIEND", "MENU_UNIT_TARGET", "MENU_UNIT_FOCUS" }) do
        pcall(Menu.ModifyMenu, tag, AddDisenchanterToMenu)
    end
end
ns._AddDisenchanterToMenu = AddDisenchanterToMenu -- for tests

local function Announce(msg, quiet)
    if testML then print(ns.CHAT .. "|cff9499a8[test]|r " .. msg) return end
    local lead = UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")
    local channel = IsInRaid() and ((lead and not quiet) and "RAID_WARNING" or "RAID") or (IsInGroup() and "PARTY") or nil
    if channel and pcall(SendChatMessage, msg, channel) then return end
    print(ns.CHAT .. msg)
end

-- plus: does this give count for +1? (nil = main spec does, like before)
local function Hand(item, name, kind, plus)
    if kind == "DE" then plus = false elseif plus == nil then plus = kind == "MS" end
    if not GiveNow(item.itemID, name) then
        print(ns.CHAT .. "couldn't hand " .. item.link .. " to " .. name .. ".")
        return
    end
    local how = (kind == "DE" and "DE") or (kind and (kind .. ", assigned")) or "assigned"
    -- A give that counts for +1: say what they're on now
    local after = ""
    if plus and ns.PlusOne then after = " · " .. name .. " is now +" .. ((ns.PlusOne(name) or 0) + 1) end
    -- Quick gives below epic go to raid chat, not raid warning, to keep it quiet
    Announce(string.format("%s goes to %s (%s)%s", item.link, name, how, after), kind == nil)
    if ns.RecordGive then ns.RecordGive(item.link, item.itemID, name, kind, testML and ns.TestRaid() or nil, plus) end
    if ns.RefreshUI then ns.RefreshUI() end
end

------------------------------------------------------------------------
-- The master loot window: one place for everything.
--
--   Left   the drops (click one to pick it)
--   Right  the picked drop: Roll / Give / DE, then whichever is going on:
--          the live roll-off (with your own MS / OS buttons and Award),
--          a player grid to give it to someone, or a DE confirm.
-- Nothing opens on top of it. It sits near the top middle of the screen
-- and remembers where you drag it.
------------------------------------------------------------------------
local ROWS = 8
local W, LEFT_W, H = 640, 236, 372
local PANE_X = LEFT_W + 14
local PANE_W = W - PANE_X - 14
local ROLL_ROWS = 6
local GRID_COLS, GRID_W, GRID_H = 2, 176, 20
local GRID_MAX = 12 -- 6 rows of 2; search finds the rest

local sel      -- the picked drop: { slot, link, itemID, icon, quality }
local mode     -- nil | "roll" | "give" | "de"
local givePick -- { name, class } chosen in the player grid (Give and DE)
local givePlus -- Give: does it count for +1 (the switch; set when you pick someone)
local awardArmed -- Award clicked once with a warning showing

-- "Saber Shade-Realm" -> "Saber Shade" for showing (FirstName is a lookup key)
local function Show(n) return ((n or "?"):gsub("%-.*$", "")) end

local function SameItem(a, b)
    return a and b and a.itemID == b.itemID
end

local function RollFor(item)
    local r = ns.CurrentRoll and ns.CurrentRoll()
    if r and item and r.itemID == item.itemID then return r end
end

local function SetMode(m)
    mode, givePick, givePlus, awardArmed = m, nil, nil, false
    if panel and panel.search then panel.search:SetText("") panel.search:ClearFocus() end
    -- DE starts with your disenchanter picked; click anyone else to change it
    if m == "de" and sel then
        local de = ns.Disenchanter()
        for _, c in ipairs(Candidates(sel.slot)) do
            if de and SameName(de, c.name) then givePick = { name = c.name, class = c.class } break end
        end
    end
    ns.RefreshMLPanel()
end

local function Give(item)
    if #Candidates(item.slot) == 0 then print(ns.CHAT .. "nobody can receive " .. item.link .. " right now.") return end
    sel = item
    SetMode("give")
end

local function Disenchant(item)
    if #Candidates(item.slot) == 0 then print(ns.CHAT .. "nobody can receive " .. item.link .. " right now.") return end
    sel = item
    SetMode("de")
end

-- A roll-off is starting or running: show it in this window if it's open
function ns.MLPanelTakesRoll()
    if not panel or not panel:IsShown() then return false end
    local r = ns.CurrentRoll and ns.CurrentRoll()
    if not r then return false end
    for _, it in ipairs(LootItems()) do
        if it.itemID == r.itemID then sel = it break end
    end
    if not sel or sel.itemID ~= r.itemID then
        sel = { link = r.link, itemID = r.itemID, quality = ns.ItemQualityFromLink and ns.ItemQualityFromLink(r.link, r.itemID) }
    end
    mode, givePick, awardArmed = "roll", nil, false
    ns.RefreshMLPanel()
    return true
end

local function SortPeople(people)
    table.sort(people, function(a, b)
        local ca, cb = CLASS_ORDER[a.class or ""] or 99, CLASS_ORDER[b.class or ""] or 99
        if ca ~= cb then return ca < cb end
        return (a.name or "") < (b.name or "")
    end)
    return people
end

------------------------------------------------------------------------
-- Refresh
------------------------------------------------------------------------
local function RefreshList(items)
    for i = 1, ROWS do
        local row, it = panel.rows[i], items[i]
        row.item = it
        if it then
            row.icon:SetItem(it.itemID, it.quality, it.icon)
            row.name:SetText(it.link)
            local r = RollFor(it)
            row.state:SetText(r and (r.closed and (Skin.MUTED .. "Closed|r") or (Skin.ACCENT .. "Rolling|r")) or "")
            row.sel:SetShown(SameItem(sel, it))
            row:Show()
        else
            row:Hide()
        end
    end
    panel.empty:SetShown(#items == 0)
end

local function RefreshRoll(r)
    local P = panel.roll
    local left = math.max(0, math.ceil(r.ends - GetTime()))
    P.timer:SetText(r.closed and (Skin.MUTED .. "Rolls closed|r") or (Skin.ACCENT .. "Rolling · " .. left .. "s|r"))
    P.bar:SetMinMaxValues(0, r.seconds or 20)
    P.bar:SetValue(r.closed and 0 or math.max(0, r.ends - GetTime()))
    local list = ns.SortedRollOff(r)
    if r.selected and not r.rolls[ns.NameKey(r.selected.player)] then r.selected = nil end
    local tiedTop = ns.RollTieWith(list)
    local tiedSet = {}
    if tiedTop then
        tiedSet[list[1].player] = true
        for _, n in ipairs(tiedTop) do tiedSet[n] = true end
    end
    for i = 1, ROLL_ROWS do
        local row, e = P.rows[i], list[i]
        row.entry = e
        if e then
            local _, class = UnitClass(e.player)
            Skin.ClassIcon(row.class, class)
            row.name:SetText(ns.ColorName(Show(e.player), class))
            row.kind:SetText(e.kind == "MS" and (Skin.GOOD .. "MS|r") or (Skin.INFO .. "OS|r"))
            if e.kind == "MS" and e.plus > 0 then row.plus:SetLabel("+" .. e.plus) row.plus:Show() else row.plus:Hide() end
            local tiedHere = tiedSet[e.player] or false
            row.tie:SetShown(tiedHere)
            local leading = e == list[1] and not tiedHere
            row.leadTint:SetShown(leading)
            row.roll:SetText((leading and Skin.ACCENT or "") .. tostring(e.roll) .. (leading and "|r" or ""))
            row:SetAlpha(ns.RollSameTier(e, list[1]) and 1 or 0.4)
            row.selTex:SetShown(r.selected ~= nil and e == r.selected)
            row:Show()
        else
            row:Hide()
        end
    end
    P.waiting:SetShown(#list == 0)
    P.more:SetText(#list > ROLL_ROWS and (Skin.MUTED .. "+" .. (#list - ROLL_ROWS) .. " more|r") or "")
    -- Your own roll
    local mine = r.rolls[ns.NameKey(UnitName("player") or "")]
    P.myMS:SetShown(not r.closed and not mine)
    P.myOS:SetShown(not r.closed and not mine)
    P.myLabel:SetText(mine and (Skin.MUTED .. "You rolled " .. (mine.kind == "MS" and Skin.GOOD or Skin.INFO) .. mine.kind .. " " .. mine.roll .. "|r")
        or (r.closed and "" or (Skin.MUTED .. "Your roll|r")))
    -- Award line, with warnings shown here instead of a pop-up
    local target = r.selected or list[1]
    P.award:SetShown(target ~= nil)
    P.plusRow:SetShown(target ~= nil)
    if target then
        if P.plusFor ~= target then P.plusFor = target P.plusOn = target.kind == "MS" end
        P.plus:SetChecked(P.plusOn)
        local _, class = UnitClass(target.player)
        P.awardTo:SetText("to " .. ns.ColorName(Show(target.player), class))
    else
        P.awardTo:SetText("")
    end
    local warn
    local best = list[1]
    if target and best and target ~= best then
        warn = "Not the top roll: " .. Show(best.player) .. " has " .. ns.RollTierText(best) .. " " .. best.roll .. "."
    elseif target and ns.RollTieWith(list) and target == best then
        warn = "Tie with " .. table.concat(ns.RollTieWith(list), ", ") .. ". Have them /roll again, or award anyway."
    elseif target and not r.closed then
        warn = nil
    end
    P.warn:SetText(warn and (Skin.WARN .. warn .. "|r") or (r.closed and "" or (Skin.MUTED .. "MS > OS, lowest +1 first, then highest roll|r")))
    P.award:SetText((awardArmed and warn) and "Award anyway" or "Award")
    P.stop:SetText(r.closed and "Cancel" or "Stop rolls")
end

local function LayoutGrid()
    local G = panel.give
    local q = (panel.search:GetText() or ""):lower()
    local shown = {}
    for _, p in ipairs(G.people or {}) do
        if q == "" or (p.name or ""):lower():find(q, 1, true) then shown[#shown + 1] = p end
    end
    G.shown = shown
    for i, b in ipairs(G.buttons) do
        local p = shown[i]
        b.person = p
        if p then
            local col, row = (i - 1) % GRID_COLS, math.floor((i - 1) / GRID_COLS)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", G, "TOPLEFT", col * (GRID_W + 6), -34 - row * (GRID_H + 2))
            Skin.ClassIcon(b.class, p.class)
            b.text:SetText(ns.ColorName(Show(p.name), p.class))
            local plus = ns.PlusOne and ns.PlusOne(p.name) or 0
            if plus > 0 then b.plus:SetLabel("+" .. plus) b.plus:Show() else b.plus:Hide() end
            local picked = givePick and SameName(givePick.name, p.name)
            b:SetBackdropBorderColor((picked and Skin.C.accent or Skin.C.border)[1], (picked and Skin.C.accent or Skin.C.border)[2], (picked and Skin.C.accent or Skin.C.border)[3], 1)
            b:Show()
        else
            b:Hide()
        end
    end
    G.none:SetShown(#shown == 0)
    G.more:SetText(#shown > GRID_MAX and (Skin.MUTED .. "+" .. (#shown - GRID_MAX) .. " more, type to search|r") or "")
end

local function RefreshGive()
    local G = panel.give
    G.people = SortPeople(Candidates(sel.slot))
    LayoutGrid()
    local epic = (sel.quality or 4) >= 4
    local de = mode == "de"
    G.plusRow:SetShown(givePick ~= nil and not de)
    if givePick and de then
        G.confirm:SetText("Disenchant: " .. ns.ColorName(Show(givePick.name), givePick.class)
            .. Skin.MUTED .. "  · logged as DE, no +1|r")
        G.ms:SetText("Disenchant")
        G.ms:Show()
        G.os:Hide()
    elseif givePick then
        if givePlus == nil then givePlus = epic end
        G.plus:SetChecked(givePlus)
        local plus = ns.PlusOne and ns.PlusOne(givePick.name) or 0
        G.confirm:SetText("Give to " .. ns.ColorName(Show(givePick.name), givePick.class)
            .. (plus > 0 and (Skin.MUTED .. "  · they're +" .. plus .. "|r") or ""))
        G.ms:SetText(epic and "Main spec" or "Give")
        G.ms:Show()
        G.os:SetShown(epic)
    else
        G.confirm:SetText(Skin.MUTED .. (de and "Pick who disenchants it." or "Pick who gets it.") .. " Type to search; Enter picks the first.|r")
        G.ms:Hide()
        G.os:Hide()
    end
end

function ns.RefreshMLPanel()
    if not panel or not panel:IsShown() then return end
    local de = ns.Disenchanter()
    if de then
        local _, class = UnitClass(de)
        panel.de:SetText(Skin.MUTED .. "Disenchanter|r  " .. ns.ColorName(de, class))
    else
        panel.de:SetText(Skin.MUTED .. "Disenchanter|r  " .. Skin.WARN .. "not set|r")
    end
    local items = LootItems()
    -- Keep the picked drop if it's still there; else pick the roll's, else the first
    local found
    for _, it in ipairs(items) do if SameItem(sel, it) then found = it break end end
    local r = ns.CurrentRoll and ns.CurrentRoll()
    if not found and r then
        for _, it in ipairs(items) do if it.itemID == r.itemID then found = it mode = "roll" break end end
    end
    if not found and not (sel and RollFor(sel)) then
        found = items[1]
        if not SameItem(found, sel) then mode, givePick = nil, nil end
    end
    if found then sel = found end
    RefreshList(items)

    -- Waiting to be handed over
    local waiting = not testML and #pendingGive > 0
    if waiting then
        local g = pendingGive[1]
        panel.wait:SetText(Skin.WARN .. "Waiting:|r " .. (g.link or "item") .. Skin.MUTED .. " to " .. g.name .. "|r"
            .. (#pendingGive > 1 and (Skin.DIM .. "  +" .. (#pendingGive - 1) .. " more|r") or ""))
    end
    panel.wait:SetShown(waiting)
    panel.giveNow:SetShown(waiting)

    -- Right pane
    local P = panel
    P.paneEmpty:SetShown(sel == nil)
    P.head:SetShown(sel ~= nil)
    P.actions:SetShown(sel ~= nil)
    local rr = sel and RollFor(sel)
    if sel and rr then mode = "roll" end
    if sel and mode == "roll" and not rr then mode = nil end
    P.roll:SetShown(sel ~= nil and mode == "roll")
    P.give:SetShown(sel ~= nil and (mode == "give" or mode == "de"))
    P.hint:SetShown(sel ~= nil and mode == nil)
    if not sel then return end
    P.headIcon:SetItem(sel.itemID, sel.quality, sel.icon)
    P.headText:SetText(sel.link)
    for k, b in pairs(P.actionBtns) do
        b:SetSelected(mode == (k == "Roll" and "roll" or (k == "Give" and "give" or "de")))
    end
    local other = r and not RollFor(sel) and not r.closed
    P.hint:SetText(other and (Skin.WARN .. "A roll-off for " .. r.link .. " is still open.|r\n" .. Skin.MUTED .. "Pick it on the left to award it first.|r")
        or (Skin.MUTED .. "Roll starts a roll-off in raid warning; Baton hands the item to the winner.\nGive hands it to someone you pick. DE sends it to your disenchanter.|r"))
    if mode == "roll" and rr then RefreshRoll(rr)
    elseif mode == "give" or mode == "de" then RefreshGive() end
end

------------------------------------------------------------------------
-- Build
------------------------------------------------------------------------
local function Pane(parent, top, height)
    local f = CreateFrame("Frame", nil, parent)
    f:SetPoint("TOPLEFT", parent, "TOPLEFT", PANE_X, top)
    f:SetSize(PANE_W, height)
    return f
end

local function BuildRoll()
    local P = Pane(panel, -134, 226)
    panel.roll = P
    P.timer = Skin.Text(P, Skin.FontSmall)
    P.timer:SetPoint("TOPLEFT", 0, 0)
    local track = CreateFrame("Frame", nil, P, "BackdropTemplate")
    track:SetPoint("TOPLEFT", 0, -16)
    track:SetPoint("RIGHT", P, "RIGHT", 0, 0)
    track:SetHeight(4)
    Skin.Backdrop(track, { 0.047, 0.051, 0.067, 1 }, Skin.C.border)
    P.bar = CreateFrame("StatusBar", nil, track)
    P.bar:SetPoint("TOPLEFT", 1, -1)
    P.bar:SetPoint("BOTTOMRIGHT", -1, 1)
    P.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    P.bar:SetStatusBarColor(Skin.C.accent[1], Skin.C.accent[2], Skin.C.accent[3], 1)
    P.rows = {}
    for i = 1, ROLL_ROWS do
        local row = CreateFrame("Button", nil, P)
        row:SetPoint("TOPLEFT", 0, -26 - (i - 1) * 20)
        row:SetPoint("RIGHT", P, "RIGHT", 0, 0)
        row:SetHeight(19)
        row.leadTint = row:CreateTexture(nil, "BACKGROUND")
        row.leadTint:SetAllPoints()
        row.leadTint:SetColorTexture(Skin.C.accent[1], Skin.C.accent[2], Skin.C.accent[3], 0.12)
        row.selTex = Skin.Selection(row)
        row.class = row:CreateTexture(nil, "ARTWORK")
        row.class:SetSize(14, 14)
        row.class:SetPoint("LEFT", 4, 0)
        row.name = Skin.Text(row, Skin.FontSmall)
        row.name:SetPoint("LEFT", row.class, "RIGHT", 6, 0)
        row.tie = Skin.Tag(row, "TIE", { 0.94, 0.39, 0.43 })
        row.tie:SetLabel("TIE")
        row.tie:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
        row.roll = Skin.Text(row)
        row.roll:SetPoint("RIGHT", -6, 0)
        row.kind = Skin.Text(row, Skin.FontSmall)
        row.kind:SetPoint("RIGHT", -40, 0)
        row.plus = Skin.Tag(row, "+1", { 0.94, 0.75, 0.38 })
        row.plus:SetPoint("RIGHT", row.kind, "LEFT", -6, 0)
        row:SetScript("OnClick", function(self)
            local r = ns.CurrentRoll and ns.CurrentRoll()
            if r and self.entry then
                r.selected = (r.selected == self.entry) and nil or self.entry
                awardArmed = false
                ns.RefreshMLPanel()
            end
        end)
        P.rows[i] = row
    end
    P.waiting = Skin.Text(P, Skin.FontSmall)
    P.waiting:SetPoint("TOPLEFT", 4, -32)
    P.waiting:SetText(Skin.DIM .. "Waiting for /roll…|r")
    P.more = Skin.Text(P, Skin.FontSmall)
    P.more:SetPoint("TOPLEFT", 4, -28 - ROLL_ROWS * 20)
    -- Your own roll (the raider popup skips roll-offs you run)
    P.myLabel = Skin.Text(P, Skin.FontSmall)
    P.myLabel:SetPoint("TOPRIGHT", P, "TOPRIGHT", -118, 0)
    P.myMS = Skin.Button(P, "Roll MS", 56, 18)
    P.myMS:SetPoint("TOPRIGHT", P, "TOPRIGHT", -58, 2)
    P.myMS:SetScript("OnClick", function() if RandomRoll then RandomRoll(1, 100) end end)
    P.myOS = Skin.Button(P, "Roll OS", 54, 18, "ghost")
    P.myOS:SetPoint("TOPRIGHT", P, "TOPRIGHT", 0, 2)
    P.myOS:SetScript("OnClick", function() if RandomRoll then RandomRoll(1, 99) end end)
    -- Warning / rule line, award line
    P.warn = Skin.Text(P, Skin.FontSmall)
    P.warn:SetPoint("BOTTOMLEFT", 0, 34)
    P.warn:SetPoint("RIGHT", P, "RIGHT", 0, 0)
    P.warn:SetJustifyH("LEFT")
    P.warn:SetWordWrap(false)
    P.award = Skin.Button(P, "Award", 110, 26, "primary")
    P.award:SetPoint("BOTTOMLEFT", 0, 0)
    P.award:SetScript("OnClick", function()
        local r = ns.CurrentRoll and ns.CurrentRoll()
        if not r then return end
        local list = ns.SortedRollOff(r)
        local target = r.selected or list[1]
        if not target then return end
        local warn = (target ~= list[1]) or (target == list[1] and ns.RollTieWith(list))
        if warn and not awardArmed then
            awardArmed = true
            ns.RefreshMLPanel()
            return
        end
        awardArmed = false
        mode = nil
        ns.AwardRoll(target, P.plusOn)
        ns.RefreshMLPanel()
    end)
    Skin.Tooltip(P.award, "Award", "Announces the winner in raid, hands them the item and records it. Click a name to pick someone other than the top roll.")
    P.awardTo = Skin.Text(P, Skin.FontSmall)
    P.awardTo:SetPoint("BOTTOMLEFT", P.award, "TOPLEFT", 0, 4)
    P.awardTo:Hide()
    P.plusRow = CreateFrame("Frame", nil, P)
    P.plusRow:SetPoint("LEFT", P.award, "RIGHT", 8, 0)
    P.plusRow:SetSize(112, 26)
    P.plus = Skin.Toggle(P.plusRow, function(on) P.plusOn = on end)
    P.plus:SetPoint("LEFT", 0, 0)
    local pl = Skin.Text(P.plusRow, Skin.FontSmall)
    pl:SetPoint("LEFT", P.plus, "RIGHT", 6, 0)
    pl:SetText("Counts as +1")
    P.de = Skin.Button(P, "DE", 40, 26, "ghost")
    P.de:SetPoint("BOTTOMRIGHT", P, "BOTTOMRIGHT", -84, 0)
    P.de:SetScript("OnClick", function()
        -- Nobody needs it: end the roll-off and pick who disenchants it
        if sel and sel.slot then
            local item = sel
            ns.CancelRoll(true)
            sel = item
            SetMode("de")
        else
            mode = nil ns.DisenchantRoll() ns.RefreshMLPanel()
        end
    end)
    Skin.Tooltip(P.de, "Disenchant", "Nobody needs it: end the roll-off and pick who disenchants it.")
    P.stop = Skin.Button(P, "Stop rolls", 80, 26)
    P.stop:SetPoint("BOTTOMRIGHT", 0, 0)
    P.stop:SetScript("OnClick", function()
        local r = ns.CurrentRoll and ns.CurrentRoll()
        if r and not r.closed then ns.CloseRoll(true) else mode = nil ns.CancelRoll() end
        ns.RefreshMLPanel()
    end)
    -- Award line: "Award  to Molly  [x] Counts as +1"
    P.awardTo:ClearAllPoints()
    P.awardTo:SetPoint("BOTTOMLEFT", P.award, "TOPLEFT", 0, 4)
    P.awardTo:Show()
    P.warn:ClearAllPoints()
    P.warn:SetPoint("BOTTOMLEFT", P.awardTo, "TOPLEFT", 0, 4)
    P.warn:SetPoint("RIGHT", P, "RIGHT", 0, 0)
end

local function BuildGive()
    local G = Pane(panel, -134, 226)
    panel.give = G
    local sb = CreateFrame("EditBox", nil, G, "BackdropTemplate")
    sb:SetPoint("TOPLEFT", 0, 0)
    sb:SetPoint("RIGHT", G, "RIGHT", 0, 0)
    sb:SetHeight(24)
    sb:SetAutoFocus(false)
    sb:SetFontObject(Skin.FontNormal or Skin.FontSmall)
    sb:SetTextInsets(8, 8, 0, 0)
    Skin.Backdrop(sb, Skin.C.surface2, Skin.C.border)
    sb.hint = Skin.Text(sb, Skin.FontSmall)
    sb.hint:SetPoint("LEFT", 8, 0)
    sb.hint:SetText(Skin.DIM .. "Search…|r")
    sb:SetScript("OnTextChanged", function(self)
        self.hint:SetShown((self:GetText() or "") == "")
        if G:IsShown() then LayoutGrid() end
    end)
    sb:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        local p = G.shown and G.shown[1]
        if p then givePick, givePlus = p, nil ns.RefreshMLPanel() end
    end)
    sb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    panel.search = sb
    G.none = Skin.Text(G, Skin.FontSmall)
    G.none:SetPoint("TOPLEFT", 4, -36)
    G.none:SetText(Skin.MUTED .. "Nobody matches.|r")
    G.buttons = {}
    for i = 1, GRID_MAX do
        local b = CreateFrame("Button", nil, G, "BackdropTemplate")
        b:SetSize(GRID_W, GRID_H)
        Skin.Backdrop(b, Skin.C.surface, Skin.C.border)
        b.class = b:CreateTexture(nil, "ARTWORK")
        b.class:SetSize(14, 14)
        b.class:SetPoint("LEFT", 5, 0)
        b.text = Skin.Text(b, Skin.FontSmall)
        b.text:SetPoint("LEFT", b.class, "RIGHT", 6, 0)
        b.text:SetPoint("RIGHT", b, "RIGHT", -30, 0)
        b.text:SetJustifyH("LEFT")
        b.text:SetWordWrap(false)
        b.plus = Skin.Tag(b, "+1", { 0.94, 0.75, 0.38 })
        b.plus:SetPoint("RIGHT", -4, 0)
        b:SetScript("OnEnter", function(self) self:SetBackdropColor(Skin.C.hover[1], Skin.C.hover[2], Skin.C.hover[3], 1) end)
        b:SetScript("OnLeave", function(self) self:SetBackdropColor(Skin.C.surface[1], Skin.C.surface[2], Skin.C.surface[3], 1) end)
        b:SetScript("OnClick", function(self)
            if self.person then givePick, givePlus = self.person, nil ns.RefreshMLPanel() end
        end)
        G.buttons[i] = b
    end
    G.more = Skin.Text(G, Skin.FontSmall)
    G.more:SetPoint("TOPLEFT", 2, -34 - 6 * (GRID_H + 2) - 2)
    G.confirm = Skin.Text(G, Skin.FontSmall)
    G.confirm:SetPoint("BOTTOMLEFT", 0, 32)
    G.confirm:SetJustifyH("LEFT")
    G.confirm:SetWordWrap(false)
    G.plusRow = CreateFrame("Frame", nil, G)
    G.plusRow:SetPoint("BOTTOMRIGHT", G, "BOTTOMRIGHT", 0, 30)
    G.plusRow:SetSize(116, 22)
    G.plus = Skin.Toggle(G.plusRow, function(on) givePlus = on ns.RefreshMLPanel() end)
    G.plus:SetPoint("LEFT", 0, 0)
    local pl = Skin.Text(G.plusRow, Skin.FontSmall)
    pl:SetPoint("LEFT", G.plus, "RIGHT", 6, 0)
    pl:SetText("Counts as +1")
    G.confirm:SetPoint("RIGHT", G.plusRow, "LEFT", -8, 0)
    G.ms = Skin.Button(G, "Main spec", 100, 26, "primary")
    G.ms:SetPoint("BOTTOMLEFT", 0, 0)
    G.ms:SetScript("OnClick", function()
        if not sel or not givePick then return end
        local epic = (sel.quality or 4) >= 4
        local item, who, plus, de = sel, givePick.name, givePlus and true or false, mode == "de"
        mode, givePick, givePlus = nil, nil, nil
        if de then
            -- Nobody set as disenchanter yet: remember this one for tonight
            if not ns.Disenchanter() then ns.SetDisenchanter(who) end
            Hand(item, who, "DE")
        else
            Hand(item, who, epic and "MS" or nil, plus)
        end
        ns.RefreshMLPanel()
    end)
    G.os = Skin.Button(G, "Off spec", 90, 26)
    G.os:SetPoint("LEFT", G.ms, "RIGHT", 6, 0)
    G.os:SetScript("OnClick", function()
        if not sel or not givePick then return end
        local item, who, plus = sel, givePick.name, givePlus and true or false
        mode, givePick, givePlus = nil, nil, nil
        Hand(item, who, "OS", plus)
        ns.RefreshMLPanel()
    end)
    G.back = Skin.Button(G, "Back", 64, 26, "ghost")
    G.back:SetPoint("BOTTOMRIGHT", 0, 0)
    G.back:SetScript("OnClick", function() SetMode(nil) end)
end

-- DE uses the Give pane (same player grid, the disenchanter picked first)
local function BuildDE()
    panel.deBox = panel.give
    panel.deBox.go = panel.give.ms
end

local function CreatePanel()
    panel = Skin.LootLayer(Skin.Window("BatonMLFrame", W, H, "Master loot"), "mlPos")
    panel:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        ns.db.mlPos = Skin.Pin(self) or ns.db.mlPos
    end)
    panel.de = Skin.Text(panel, Skin.FontSmall)
    panel.de:SetPoint("TOPRIGHT", -124, -20)
    local set = Skin.Button(panel, "Change", 64, 20, "ghost")
    set:SetPoint("TOPRIGHT", -46, -16)
    set:SetScript("OnClick", function()
        ns.PickDisenchanter(function() ns.RefreshMLPanel() end)
    end)
    Skin.Tooltip(set, "Disenchanter", "Who DE items are sent to. You can also right-click any player and choose Set as disenchanter.")

    -- Divider between the list and the pane
    local div = panel:CreateTexture(nil, "ARTWORK")
    div:SetColorTexture(Skin.C.border[1], Skin.C.border[2], Skin.C.border[3], 1)
    div:SetPoint("TOPLEFT", LEFT_W + 4, -50)
    div:SetPoint("BOTTOMLEFT", LEFT_W + 4, 14)
    div:SetWidth(1)

    -- Left: the drops
    panel.rows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Button", nil, panel)
        row:SetPoint("TOPLEFT", 10, -52 - (i - 1) * 34)
        row:SetSize(LEFT_W - 10, 32)
        Skin.RowBackground(row, i)
        row.sel = Skin.Selection(row)
        row.icon = Skin.ItemIcon(row, 26)
        row.icon:SetPoint("LEFT", 4, 0)
        row.name = Skin.Text(row, Skin.FontSmall)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
        row.name:SetPoint("RIGHT", row, "RIGHT", -54, 0)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row.state = Skin.Text(row, Skin.FontSmall)
        row.state:SetPoint("RIGHT", -6, 0)
        row:SetScript("OnClick", function(self)
            if not self.item then return end
            if not SameItem(sel, self.item) then sel = self.item mode, givePick, awardArmed = nil, nil, false end
            ns.RefreshMLPanel()
        end)
        row:SetScript("OnEnter", function(self)
            if not self.item then return end
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            if testML then pcall(GameTooltip.SetHyperlink, GameTooltip, self.item.link)
            else pcall(GameTooltip.SetLootItem, GameTooltip, self.item.slot) end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
        -- Old names the tests and other code use
        row.buttons = {
            Roll = { _scripts = { OnClick = function() if row.item then sel = row.item ns.MLRoll() end end } },
            Give = { _scripts = { OnClick = function() if row.item then Give(row.item) end end } },
            DE = { _scripts = { OnClick = function() if row.item then Disenchant(row.item) end end } },
        }
        panel.rows[i] = row
    end
    panel.empty = Skin.Text(panel, Skin.FontSmall)
    panel.empty:SetPoint("TOPLEFT", 18, -60)
    panel.empty:SetText(Skin.DIM .. "Nothing above the loot threshold.|r")

    -- Awarded but not handed over yet (under the list)
    panel.wait = Skin.Text(panel, Skin.FontSmall)
    panel.wait:SetPoint("BOTTOMLEFT", 14, 20)
    panel.wait:SetWidth(LEFT_W - 90)
    panel.wait:SetJustifyH("LEFT")
    panel.wait:SetWordWrap(false)
    panel.giveNow = Skin.Button(panel, "Give now", 72, 22, "primary")
    panel.giveNow:SetPoint("BOTTOMLEFT", LEFT_W - 72, 16)
    panel.giveNow:SetScript("OnClick", function() RetryPending() end)

    -- Right: the picked drop
    panel.paneEmpty = Skin.Text(panel, Skin.FontSmall)
    panel.paneEmpty:SetPoint("TOPLEFT", PANE_X, -60)
    panel.paneEmpty:SetText(Skin.DIM .. "Open a boss's loot to hand it out.|r")
    panel.head = CreateFrame("Button", nil, panel)
    panel.head:SetPoint("TOPLEFT", PANE_X, -52)
    panel.head:SetSize(PANE_W, 34)
    panel.headIcon = Skin.ItemIcon(panel.head, 32)
    panel.headIcon:SetPoint("LEFT")
    panel.headText = Skin.Text(panel.head, Skin.FontLarge)
    panel.headText:SetPoint("LEFT", panel.headIcon, "RIGHT", 10, 0)
    panel.headText:SetPoint("RIGHT", panel.head, "RIGHT", 0, 0)
    panel.headText:SetJustifyH("LEFT")
    panel.headText:SetWordWrap(false)
    panel.head:SetScript("OnEnter", function(self)
        if not sel then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        pcall(GameTooltip.SetHyperlink, GameTooltip, sel.link)
        GameTooltip:Show()
    end)
    panel.head:SetScript("OnLeave", GameTooltip_Hide)

    panel.actions = CreateFrame("Frame", nil, panel)
    panel.actions:SetPoint("TOPLEFT", PANE_X, -94)
    panel.actions:SetSize(PANE_W, 28)
    panel.actionBtns = {}
    local prev
    for _, k in ipairs({ "Roll", "Give", "DE" }) do
        local b = Skin.Chip(panel.actions, k)
        b:SetWidth(k == "DE" and 56 or 80)
        b:SetHeight(26)
        if prev then b:SetPoint("LEFT", prev, "RIGHT", 6, 0) else b:SetPoint("LEFT", 0, 0) end
        panel.actionBtns[k] = b
        prev = b
    end
    panel.actionBtns.Roll:SetScript("OnClick", function() ns.MLRoll() end)
    panel.actionBtns.Give:SetScript("OnClick", function() if sel then Give(sel) end end)
    panel.actionBtns.DE:SetScript("OnClick", function() if sel then Disenchant(sel) end end)
    Skin.Tooltip(panel.actionBtns.Roll, "Roll", "Starts a roll-off in raid warning. Award the winner here and Baton hands them the item.")
    Skin.Tooltip(panel.actionBtns.Give, "Give", "Pick who gets it. Epics ask main spec (counts for +1) or off spec.")
    Skin.Tooltip(panel.actionBtns.DE, "Disenchant", "Send it to your disenchanter.")

    panel.hint = Skin.Text(panel, Skin.FontSmall)
    panel.hint:SetPoint("TOPLEFT", PANE_X, -138)
    panel.hint:SetWidth(PANE_W)
    panel.hint:SetJustifyH("LEFT")

    BuildRoll()
    BuildGive()
    BuildDE()

    -- Near the top middle by default; remembers where you drag it
    local p = ns.db.mlPos
    panel:ClearAllPoints()
    if p then panel:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else panel:SetPoint("TOP", UIParent, "TOP", 0, -140) end
end

-- Start (or show) the roll-off for the picked drop
function ns.MLRoll()
    if not sel then return end
    local r = ns.CurrentRoll and ns.CurrentRoll()
    if r and not r.closed and r.itemID ~= sel.itemID then
        print(ns.CHAT .. "a roll for " .. r.link .. " is still open. Award or cancel it first.")
        return
    end
    if not RollFor(sel) then
        if testML then ns.TestRoll(sel.link) else ns.StartRoll(sel.link) end
    end
    mode = "roll"
    ns.RefreshMLPanel()
end

------------------------------------------------------------------------
-- Keep loot for the end of the raid: everything at or above the master loot
-- threshold goes to you, one item at a time (the loot list updates after each
-- give), and Held.lua lists it for rolling later.
------------------------------------------------------------------------
local keeping = false
local tried = {} -- [slot] = { itemID, entry } this loot window
local keepGen = 0 -- which loot window a pending step belongs to
local function Recording() return ns.CurrentRaid and ns.CurrentRaid() ~= nil end
local function KeepNext(tries, gen)
    if gen ~= keepGen then return end -- that loot window is gone
    if not ns.IsMasterLooter() or testML or (tries or 0) > 40 or not Recording() then keeping = false return end
    local me = UnitName("player")
    local items = LootItems()
    -- Still there after we gave it: bags full, or not allowed
    local waiting = false
    for _, it in ipairs(items) do
        local t = tried[it.slot]
        if t and t.itemID == it.itemID and not t.failed then
            t.checks = (t.checks or 0) + 1
            if t.checks < 5 then
                waiting = true -- the give may still be on its way
            else
                t.failed = true
                if t.entry and ns.UnrecordHeld then ns.UnrecordHeld(t.entry) end
                print(ns.CHAT .. "couldn't keep " .. it.link .. " (bags full?). Hand it out from the master loot window.")
            end
        end
    end
    for _, it in ipairs(items) do
        local t = tried[it.slot]
        if not t or t.itemID ~= it.itemID then
            for _, c in ipairs(Candidates(it.slot)) do
                if SameName(c.name, me) then
                    local ok = pcall(GiveMasterLoot, it.slot, c.index)
                    local entry = ok and ns.RecordHeld and ns.RecordHeld(it.link, it.itemID, it.quality) or nil
                    if ok and not entry then
                        print(ns.CHAT .. "kept " .. it.link .. " but couldn't add it to Held loot. It's in your bags.")
                    end
                    tried[it.slot] = { itemID = it.itemID, entry = entry }
                    C_Timer.After(0.35, function() KeepNext((tries or 0) + 1, gen) end)
                    return
                end
            end
            tried[it.slot] = { itemID = it.itemID, failed = true }
        end
    end
    if waiting then
        C_Timer.After(0.4, function() KeepNext((tries or 0) + 1, gen) end)
        return
    end
    keeping = false
    if ns.RefreshHeld then ns.RefreshHeld() end
    -- Anything left (couldn't be kept): show the master loot window for it
    local left = 0
    for _, it in ipairs(LootItems()) do if tried[it.slot] and tried[it.slot].failed then left = left + 1 end end
    if left > 0 and ns.db.mlPanel ~= false then
        if not panel then CreatePanel() end
        panel:Show()
        ns.RefreshMLPanel()
    end
end

function ns.KeepingLoot() return ns.db.keepLoot and ns.IsMasterLooter() end

local warnedWhere
function ns.OnLootOpened()
    if ns.db.keepLoot and ns.IsMasterLooter() and not testML then
        if Recording() then
            -- Keep it all for the end; nothing to hand out now
            if not keeping and #LootItems() > 0 then
                keeping = true
                keepGen = keepGen + 1
                for k in pairs(tried) do tried[k] = nil end
                KeepNext(0, keepGen)
            end
            return
        end
        -- Not recording a raid (a dungeon, the open world): Held loot couldn't
        -- list it, so hand out as usual. Say so once per place.
        local where = (GetInstanceInfo and ns.SafeCall(GetInstanceInfo)) or "here"
        if warnedWhere ~= where then
            warnedWhere = where
            print(ns.CHAT .. "Keep loot for the end only works in a raid Baton is recording. Here the master loot window works as usual.")
        end
    end
    if ns.db.mlPanel == false or not ns.IsMasterLooter() then return end
    if not panel then CreatePanel() end
    panel:Show()
    if ns.HideRollWindow then ns.HideRollWindow() end
    -- Hand over anything awarded while this loot was closed
    RetryPending()
    ns.RefreshMLPanel()
end

function ns.OnLootChanged()
    if #pendingGive > 0 and ns.IsMasterLooter() then RetryPending() end
    if panel and panel:IsShown() then ns.RefreshMLPanel() end
end

function ns.OnLootClosed()
    if testML then return end -- the test panel stays until you close it
    -- Stop keeping from this window; a give already sent still arrives and is logged
    keepGen, keeping = keepGen + 1, false
    for k in pairs(tried) do tried[k] = nil end
    if panel then panel:Hide() end
    if picker then picker:Hide() end
    -- A roll-off still running: keep it in its own small window so you can award it
    local r = ns.CurrentRoll and ns.CurrentRoll()
    if r and ns.ShowRollWindow then ns.ShowRollWindow() end
end

------------------------------------------------------------------------
-- Test mode: master loot. A pretend boss corpse with four drops and the
-- test raiders as people who can receive them. Roll, Give and DE all work;
-- nothing is sent to chat and the results go to the "Test mode" night.
------------------------------------------------------------------------
function ns.TestMasterLoot()
    local cands = { { name = UnitName("player"), class = select(2, UnitClass("player")) } }
    for _, p in ipairs(ns.TEST_ROLLERS) do cands[#cands + 1] = { name = p[1], class = p[2] } end
    local items = {}
    for _, it in ipairs(ns.TEST_ITEMS) do items[#items + 1] = { link = it.link, itemID = it.itemID, quality = it.quality } end
    testML = { items = items, cands = cands }
    ns.TestRaid()
    if not panel then CreatePanel() end
    sel, mode, givePick = nil, nil, nil
    panel.title:SetText("Master loot  |cff9499a8(test)|r")
    panel:Show()
    ns.RefreshMLPanel()
    panel.close:SetScript("OnClick", function() ns.EndTestMasterLoot() end)
    print(ns.CHAT .. "|cff9499a8[test]|r master loot: a pretend boss corpse. Try Roll, Give and DE on each item; close the panel to finish.")
end

-- Items left on the test corpse, or nil when the master loot test isn't running
function ns.TestMLState()
    if testML then return #testML.items end
end

function ns.EndTestMasterLoot()
    testML = nil
    if panel then
        panel:Hide()
        panel.title:SetText("Master loot")
        panel.close:SetScript("OnClick", function() panel:Hide() end)
    end
    if picker then picker:Hide() end
end
