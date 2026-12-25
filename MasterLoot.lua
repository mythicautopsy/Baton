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

local panel, picker, giveBox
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
    entry.rollType, entry.awarded = "DE", true
    entry.winRoll = { choice = "disenchanted" }
    return true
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
    if not Skin.PlaceBeside(picker, "BatonPlayerPicker") then picker:SetPoint("CENTER") end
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
end

if Menu and Menu.ModifyMenu then
    for _, tag in ipairs({ "MENU_UNIT_SELF", "MENU_UNIT_PLAYER", "MENU_UNIT_PARTY", "MENU_UNIT_RAID_PLAYER",
        "MENU_UNIT_RAID", "MENU_UNIT_FRIEND", "MENU_UNIT_TARGET", "MENU_UNIT_FOCUS" }) do
        pcall(Menu.ModifyMenu, tag, AddDisenchanterToMenu)
    end
end
ns._AddDisenchanterToMenu = AddDisenchanterToMenu -- for tests

------------------------------------------------------------------------
-- Give / DE confirmation
------------------------------------------------------------------------
local function ShowGiveBox(item, name, class, buttons, note)
    if not giveBox then
        giveBox = Skin.LootLayer(Skin.Window("BatonGiveConfirm", 360, 172, "Give item"))
        giveBox:SetFrameStrata("FULLSCREEN_DIALOG")
        giveBox.item = Skin.Text(giveBox, Skin.FontLarge)
        giveBox.item:SetPoint("TOPLEFT", 18, -48)
        giveBox.item:SetPoint("RIGHT", giveBox, "RIGHT", -18, 0)
        giveBox.item:SetJustifyH("LEFT")
        giveBox.who = Skin.Text(giveBox, Skin.FontTitle)
        giveBox.who:SetPoint("TOPLEFT", giveBox.item, "BOTTOMLEFT", 0, -12)
        giveBox.note = Skin.Text(giveBox, Skin.FontSmall)
        giveBox.note:SetPoint("TOPLEFT", giveBox.who, "BOTTOMLEFT", 0, -6)
        giveBox.btns = {}
        for i = 1, 3 do
            local b = Skin.Button(giveBox, "", 100, 30, i == 1 and "primary" or (i == 3 and "ghost" or "default"))
            b:SetPoint("BOTTOMLEFT", 18 + (i - 1) * 110, 16)
            b:SetScript("OnClick", function(self) giveBox:Hide() if self.fn then self.fn() end end)
            giveBox.btns[i] = b
        end
    end
    giveBox.item:SetText(item.link)
    giveBox.who:SetText("to " .. ns.ColorName(name, class) .. "?")
    giveBox.note:SetText(note and (Skin.MUTED .. note .. "|r") or "")
    for i, b in ipairs(giveBox.btns) do
        local spec = buttons[i]
        if spec then b:SetText(spec.text) b.fn = spec.fn b:Show() else b:Hide() end
    end
    -- Beside the master loot panel (or the roll window, if one is open)
    if not Skin.PlaceBeside(giveBox, "BatonPlayerPicker") then
        giveBox:ClearAllPoints()
        giveBox:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    end
    giveBox:Show()
end

local function Announce(msg, quiet)
    if testML then print(ns.CHAT .. "|cff9499a8[test]|r " .. msg) return end
    local lead = UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")
    local channel = IsInRaid() and ((lead and not quiet) and "RAID_WARNING" or "RAID") or (IsInGroup() and "PARTY") or nil
    if channel and pcall(SendChatMessage, msg, channel) then return end
    print(ns.CHAT .. msg)
end

local function Hand(item, name, kind)
    if not GiveNow(item.itemID, name) then
        print(ns.CHAT .. "couldn't hand " .. item.link .. " to " .. name .. ".")
        return
    end
    local how = (kind == "DE" and "DE") or (kind and (kind .. ", assigned")) or "assigned"
    -- A main-spec give adds +1 too: say what they're on now
    local after = ""
    if kind == "MS" and ns.PlusOne then after = " · " .. name .. " is now +" .. ((ns.PlusOne(name) or 0) + 1) end
    -- Quick gives below epic go to raid chat, not raid warning, to keep it quiet
    Announce(string.format("%s goes to %s (%s)%s", item.link, name, how, after), kind == nil)
    if ns.RecordGive then ns.RecordGive(item.link, item.itemID, name, kind, testML and ns.TestRaid() or nil) end
    if ns.RefreshUI then ns.RefreshUI() end
end

local function Give(item)
    local people = Candidates(item.slot)
    if #people == 0 then print(ns.CHAT .. "nobody can receive " .. item.link .. " right now.") return end
    ShowPicker("Give to", people, function(p)
        -- Below epic: send straight away, no MS/OS (never counts for +1)
        if (item.quality or 4) < 4 then
            Hand(item, p.name, nil)
            return
        end
        local plus = ns.PlusOne and ns.PlusOne(p.name) or 0
        ShowGiveBox(item, p.name, p.class, {
            { text = "Main spec", fn = function() Hand(item, p.name, "MS") end },
            { text = "Off spec", fn = function() Hand(item, p.name, "OS") end },
            { text = "Cancel" },
        }, "Main spec counts toward +1." .. (plus > 0 and (" " .. p.name .. " is +" .. plus .. " tonight.") or ""))
    end, item)
end

local function Disenchant(item)
    local de = ns.Disenchanter()
    if not de then
        print(ns.CHAT .. "pick your disenchanter first.")
        ns.PickDisenchanter(function() Disenchant(item) end)
        return
    end
    local _, class = UnitClass(de)
    ShowGiveBox(item, de, class, {
        { text = "Disenchant", fn = function() Hand(item, de, "DE") end },
        { text = "Cancel" },
    }, "Sends it to your disenchanter. Doesn't count for +1.")
end

------------------------------------------------------------------------
-- Panel
------------------------------------------------------------------------
local ROWS = 8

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
    for i = 1, ROWS do
        local row, it = panel.rows[i], items[i]
        row.item = it
        if it then
            row.icon:SetTexture(it.icon or 134400)
            row.name:SetText(it.link)
            row:Show()
        else
            row:Hide()
        end
    end
    panel.empty:SetShown(#items == 0)
    local waiting = not testML and #pendingGive > 0
    if waiting then
        local g = pendingGive[1]
        panel.wait:SetText(Skin.WARN .. "Waiting:|r " .. (g.link or "item") .. Skin.MUTED .. " → " .. g.name .. "|r"
            .. (#pendingGive > 1 and (Skin.DIM .. "  +" .. (#pendingGive - 1) .. " more|r") or ""))
    end
    panel.wait:SetShown(waiting)
    panel.giveNow:SetShown(waiting)
    panel:SetHeight(96 + math.max(1, math.min(#items, ROWS)) * 36 + (waiting and 36 or 0))
end

local function CreatePanel()
    panel = Skin.LootLayer(Skin.Window("BatonMLFrame", 420, 200, "Master loot"))
    panel.de = Skin.Text(panel, Skin.FontSmall)
    panel.de:SetPoint("TOPLEFT", 18, -44)
    local set = Skin.Button(panel, "Change", 70, 22, "ghost")
    set:SetPoint("TOPRIGHT", -18, -40)
    set:SetScript("OnClick", function() ns.PickDisenchanter() end)
    Skin.Tooltip(set, "Disenchanter", "Who DE items are sent to. Remembered for this raid and the next until you change it.")

    -- Awarded but not handed over yet
    panel.wait = Skin.Text(panel, Skin.FontSmall)
    panel.wait:SetPoint("BOTTOMLEFT", 18, 16)
    panel.wait:SetPoint("RIGHT", panel, "RIGHT", -110, 0)
    panel.wait:SetJustifyH("LEFT")
    panel.wait:SetWordWrap(false)
    panel.giveNow = Skin.Button(panel, "Give now", 84, 24, "primary")
    panel.giveNow:SetPoint("BOTTOMRIGHT", -14, 12)
    panel.giveNow:SetScript("OnClick", function() RetryPending() end)

    panel.rows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Frame", nil, panel)
        row:SetPoint("TOPLEFT", 12, -68 - (i - 1) * 36)
        row:SetPoint("RIGHT", panel, "RIGHT", -12, 0)
        row:SetHeight(34)
        Skin.RowBackground(row, i)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(26, 26)
        row.icon:SetPoint("LEFT", 6, 0)
        row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        local hover = CreateFrame("Button", nil, row)
        hover:SetPoint("LEFT", 6, 0)
        hover:SetSize(190, 30)
        hover:SetScript("OnEnter", function(self)
            if not row.item then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetLootItem, GameTooltip, row.item.slot)
            GameTooltip:Show()
        end)
        hover:SetScript("OnLeave", GameTooltip_Hide)
        row.name = Skin.Text(row)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
        row.name:SetWidth(170)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)

        local de = Skin.Button(row, "DE", 40, 24, "ghost")
        de:SetPoint("RIGHT", -4, 0)
        de:SetScript("OnClick", function() if row.item then Disenchant(row.item) end end)
        local give = Skin.Button(row, "Give", 52, 24)
        give:SetPoint("RIGHT", de, "LEFT", -4, 0)
        give:SetScript("OnClick", function() if row.item then Give(row.item) end end)
        local roll = Skin.Button(row, "Roll", 52, 24, "primary")
        roll:SetPoint("RIGHT", give, "LEFT", -4, 0)
        roll:SetScript("OnClick", function()
            if not row.item then return end
            if testML then ns.TestRoll(row.item.link) else ns.StartRoll(row.item.link) end
        end)
        Skin.Tooltip(roll, "Roll", "Starts a roll-off. When you award it, Baton hands the item to the winner.")
        Skin.Tooltip(give, "Give", "Pick a raider to give it to. Epics then ask main spec or off spec; anything below epic is sent straight away.")
        Skin.Tooltip(de, "Disenchant", "Send it to your disenchanter.")
        row.buttons = { Roll = roll, Give = give, DE = de }
        panel.rows[i] = row
    end
    panel.empty = Skin.Text(panel, Skin.FontSmall)
    panel.empty:SetPoint("TOP", 0, -84)
    panel.empty:SetText(Skin.DIM .. "Nothing above the loot threshold.|r")
end

function ns.OnLootOpened()
    if ns.db.mlPanel == false or not ns.IsMasterLooter() then return end
    if not panel then CreatePanel() end
    if not Skin.PlaceBeside(panel, "BatonMLFrame") then
        panel:SetPoint("LEFT", UIParent, "CENTER", 120, 80)
    end
    panel:Show()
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
    if panel then panel:Hide() end
    if picker then picker:Hide() end
    if giveBox then giveBox:Hide() end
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
    panel:ClearAllPoints()
    panel:SetPoint("LEFT", UIParent, "CENTER", 60, 60)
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
    if giveBox then giveBox:Hide() end
end
