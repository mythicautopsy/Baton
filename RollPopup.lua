-- Baton: roll popup for raiders.
--
-- When a roll-off is announced in raid (or party) chat, by Baton or by a
-- master looter using Gargul, everyone with Baton gets a small popup: the item, a countdown bar, and Roll MS (/roll),
-- Roll OS (/roll 99) and Pass. It reads the chat announcement itself, so it
-- needs no addon messages (which the game blocks during boss fights).
-- Turn it off with /baton rollpopup.

local _, ns = ...
local Skin = ns.Skin

local pop
local state -- { link, itemID, ends, seconds, rolled, closed }

local function ItemID(link) return tonumber((link or ""):match("item:(%d+)")) end

local function Icon(id)
    local icon = C_Item and C_Item.GetItemIconByID and ns.SafeCall(C_Item.GetItemIconByID, id)
    if not icon and GetItemIcon then icon = ns.SafeCall(GetItemIcon, id) end
    if ns.IsSecret(icon) then icon = nil end
    return icon or 134400 -- question mark
end

local function SetButtons(enabled)
    for _, btn in ipairs({ pop.ms, pop.os }) do
        btn:SetEnabled(enabled)
        btn:SetAlpha(enabled and 1 or 0.35)
    end
end

-- One line under the item: time left and how to roll, what you rolled, or
-- the result
local function Refresh()
    if not pop or not state then return end
    local left = math.max(0, state.ends - GetTime())
    pop.bar:SetMinMaxValues(0, state.seconds)
    pop.bar:SetValue(state.closed and 0 or left)
    local secs = string.format("%s%ds|r", left <= 5 and Skin.WARN or Skin.ACCENT, math.ceil(left))
    if state.result then
        pop.timer:SetText(state.result)
    elseif state.closed then
        pop.timer:SetText(Skin.MUTED .. "Rolls closed · waiting for the award|r")
    elseif state.rolled then
        pop.timer:SetText(state.rolled .. Skin.DIM .. "  ·  |r" .. secs)
    else
        pop.timer:SetText(secs .. Skin.DIM .. "  ·  MS /roll · OS /roll 99" .. (state.source == "gargul" and " · Gargul" or " · lowest +1 wins") .. "|r")
    end
    SetButtons(not state.closed and not state.rolled and not state.result)
end

local function Roll(high)
    if not state or state.closed or state.rolled then return end
    if state.test then -- test: a pretend /roll, nothing goes to chat
        local value = math.random(1, high)
        state.kind = high == 100 and "MS" or "OS"
        ns.OnPopupRoll(string.format(RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)", UnitName("player"), value, 1, high))
        return
    end
    state.rolled = Skin.MUTED .. "Rolling " .. (high == 100 and "main spec" or "off spec") .. "…|r"
    state.kind = high == 100 and "MS" or "OS"
    if RandomRoll then
        pcall(RandomRoll, 1, high)
    elseif C_RandomRoll and C_RandomRoll.RandomRoll then
        pcall(C_RandomRoll.RandomRoll, 1, high)
    end
    Refresh()
end

-- A choice button like the Need / Greed / Pass rows: coloured label
local function ChoiceButton(label, rgb, onClick, tipTitle, tipText)
    local b = CreateFrame("Button", nil, pop, "BackdropTemplate")
    b:SetSize(50, 26)
    Skin.Backdrop(b, Skin.C.surface2, Skin.C.border)
    b.text = b:CreateFontString(nil, "OVERLAY")
    b.text:SetFontObject(Skin.FontButton)
    b.text:SetPoint("CENTER")
    b.text:SetText(label)
    b.text:SetTextColor(rgb[1], rgb[2], rgb[3])
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
        self:SetBackdropColor(Skin.C.hover[1], Skin.C.hover[2], Skin.C.hover[3], 1)
        if tipTitle then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(tipTitle, 1, 1, 1)
            GameTooltip:AddLine(tipText, 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self)
        self:SetBackdropColor(Skin.C.surface2[1], Skin.C.surface2[2], Skin.C.surface2[3], 1)
        GameTooltip:Hide()
    end)
    return b
end

-- Compact, like a roll bar row: icon, item, one status line, MS / OS /
-- Pass, a timer line along the bottom, and a gold line on top (a roll-off
-- call, not group loot)
local function Create()
    pop = CreateFrame("Frame", "BatonRollPopup", UIParent, "BackdropTemplate")
    pop:SetSize(420, 56)
    Skin.Backdrop(pop, Skin.C.bg, Skin.C.border)
    Skin.LootLayer(pop, "popupPos")
    pop:SetMovable(true)
    pop:EnableMouse(true)
    pop:SetClampedToScreen(true)
    pop:RegisterForDrag("LeftButton")
    pop:SetScript("OnDragStart", function(self) if not ns.db.rollsLocked then self:StartMoving() end end)
    pop:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        ns.db.popupPos = Skin.Pin(self) or ns.db.popupPos
    end)
    local p = ns.db.popupPos
    if p and #p == 4 then
        pop:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    elseif p then -- older save: { point, x, y }
        pop:SetPoint(p[1], UIParent, p[1], p[2], p[3])
        ns.db.popupPos = Skin.Pin(pop) or p
    else
        pop:SetPoint("TOP", UIParent, "TOP", 0, -180)
    end
    pop:Hide()
    local top = pop:CreateTexture(nil, "ARTWORK")
    top:SetPoint("TOPLEFT", 1, -1)
    top:SetPoint("TOPRIGHT", -1, -1)
    top:SetHeight(1)
    top:SetColorTexture(Skin.C.accent[1], Skin.C.accent[2], Skin.C.accent[3], 1)

    pop.iconFrame = Skin.ItemIcon(pop, 38)
    pop.iconFrame:SetPoint("LEFT", 8, 0)

    pop.pass = ChoiceButton("Pass", { 0.58, 0.6, 0.66 }, function() pop:Hide() end)
    pop.pass:SetPoint("RIGHT", -8, 0)
    pop.os = ChoiceButton("OS", { 0.56, 0.66, 1 }, function() Roll(99) end, "Off spec", "Rolls /roll 99 (1-99).")
    pop.os:SetPoint("RIGHT", pop.pass, "LEFT", -4, 0)
    pop.ms = ChoiceButton("MS", { 0.36, 0.84, 0.54 }, function() Roll(100) end, "Main spec",
        "Rolls /roll (1-100). Main spec beats off spec; with Baton, fewer main-spec wins tonight (+1) go first.")
    pop.ms:SetPoint("RIGHT", pop.os, "LEFT", -4, 0)

    local item = CreateFrame("Button", nil, pop)
    item:SetPoint("TOPLEFT", pop.iconFrame, "TOPRIGHT", 10, 0)
    item:SetPoint("BOTTOMRIGHT", pop.ms, "BOTTOMLEFT", -10, -6)
    item:RegisterForDrag("LeftButton")
    item:SetScript("OnDragStart", function() if not ns.db.rollsLocked then pop:StartMoving() end end)
    item:SetScript("OnDragStop", function() pop:GetScript("OnDragStop")(pop) end)
    pop.item = Skin.Text(item)
    pop.item:SetPoint("TOPLEFT", 0, -3)
    pop.item:SetPoint("RIGHT", item, "RIGHT", 0, 0)
    pop.item:SetJustifyH("LEFT")
    pop.item:SetWordWrap(false)
    pop.timer = Skin.Text(item, Skin.FontSmall)
    pop.timer:SetPoint("TOPLEFT", pop.item, "BOTTOMLEFT", 0, -5)
    pop.timer:SetPoint("RIGHT", item, "RIGHT", 0, 0)
    pop.timer:SetJustifyH("LEFT")
    pop.timer:SetWordWrap(false)
    pop.status = pop.timer
    item:SetScript("OnEnter", function(self)
        if not state then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        pcall(GameTooltip.SetHyperlink, GameTooltip, state.link)
        GameTooltip:Show()
    end)
    item:SetScript("OnLeave", GameTooltip_Hide)

    pop.bar = CreateFrame("StatusBar", nil, pop)
    pop.bar:SetPoint("BOTTOMLEFT", 1, 1)
    pop.bar:SetPoint("BOTTOMRIGHT", -1, 1)
    pop.bar:SetHeight(2)
    pop.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    pop.bar:SetStatusBarColor(Skin.C.accent[1], Skin.C.accent[2], Skin.C.accent[3], 1)

    local elapsed = 0
    pop:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.1 then return end
        elapsed = 0
        if state and not state.closed and GetTime() >= state.ends then state.closed = true end
        Refresh()
    end)
end

local function Show(link, seconds, source)
    if ns.db.rollPopup == false then return end
    if not pop then Create() end
    local id = ItemID(link)
    -- Already showing this roll-off (your own: once from Baton, once back from chat)
    if state and state.itemID == id and not state.closed and not state.result and source ~= "test" then return end
    state = { link = link, itemID = id, seconds = seconds, ends = GetTime() + seconds, source = source }
    local q = ns.ItemQualityFromLink and ns.ItemQualityFromLink(link, id) or 4
    pop.iconFrame:SetItem(id, q, Icon(id))
    local rgb = Skin.QUALITY_RGB[q or 4] or Skin.QUALITY_RGB[4]
    pop.bar:SetStatusBarColor(rgb[1], rgb[2], rgb[3], 1)
    Skin.Backdrop(pop, Skin.C.bg, Skin.C.border)
    pop.item:SetText(link)
    pop:Show()
    Skin.Sound("start")
    Refresh()
end

local function Finish(result, hideAfter, reshow)
    if not state or state.result then return end
    if reshow and pop then
        pop:Show()
        Skin.Backdrop(pop, Skin.C.bg, Skin.C.accent) -- gold edge: it's yours
        Skin.Sound("win")
    end
    state.closed = true
    state.result = result
    Refresh()
    local mine = state
    C_Timer.After(hideAfter or 4, function()
        if state == mine and pop then pop:Hide() state = nil end
    end)
end

------------------------------------------------------------------------
-- Raid/party chat (and test roll-offs): Baton's own announcements
------------------------------------------------------------------------
function ns.OnRollAnnounce(msg)
    if type(msg) ~= "string" or ns.IsSecret(msg) then return end
    -- "Roll [item] · /roll = MS, /roll 99 = OS · ... · 20s"
    local link = msg:match("^Roll (|c[^|]+|Hitem:.-|h|r)")
    if link and msg:find("/roll 99 = OS", 1, true) then
        Show(link, tonumber(msg:match("(%d+)s$")) or 20)
        return
    end
    -- "You have 30 seconds to roll on [item]" (maybe " - note"): Gargul, and
    -- Baton since 1.0.10 (its note has the +1 rule)
    local secs, glink = msg:match("^You have (%d+) seconds to roll on (|c[^|]+|Hitem:.-|h|r)")
    if glink then
        Show(glink, tonumber(secs) or 30, not msg:find("MS +1 > OS", 1, true) and "gargul" or nil)
        return
    end
    if not state then return end
    -- "Stop your rolls!" (no item; it's the open one)
    if msg:find("^Stop your rolls") then
        state.closed = true
        Refresh()
        -- If the item is handed out without a message, don't stay up forever
        local mine = state
        C_Timer.After(60, function() if state == mine and pop and not state.result then pop:Hide() state = nil end end)
        return
    end
    -- Gargul: "[item] was awarded to Name. Congrats!" (or "... for 3 points. Congrats!")
    local gl2, gwinner = msg:match("^(|c[^|]+|Hitem:.-|h|r) was awarded to (.-)%. Congrats")
    if not gl2 then gl2, gwinner = msg:match("^(|c[^|]+|Hitem:.-|h|r) was awarded to (.-) for .-%. Congrats") end
    if gl2 and ItemID(gl2) == state.itemID then
        gwinner = gwinner:gsub("%-.*$", "")
        local how = msg:match("Congrats! %((.-)%)") -- Baton adds how they won
        how = how and how:gsub(" · now %+%d+", "") or nil
        local me = ns.FirstName(gwinner) == ns.FirstName(UnitName("player"))
        local tail = how and (" (" .. how .. ")") or ""
        Finish(me and (Skin.GOOD .. "You won it!" .. tail .. "|r") or (Skin.MUTED .. "Won by|r " .. gwinner .. Skin.MUTED .. tail .. "|r"), me and 8 or 4, me)
        return
    end
    -- "[item] will be disenchanted by Name."
    local gl3 = msg:match("^(|c[^|]+|Hitem:.-|h|r) will be disenchanted by ")
    if gl3 and ItemID(gl3) == state.itemID then
        Finish(Skin.MUTED .. "Disenchanted|r", 3)
        return
    end
    -- "[item] goes to Name (MS +1, rolled 87)"
    -- Older Baton: "[item] goes to Name (MS +1, rolled 87)", "Rolls closed for [item]."
    local l2, winner, how = msg:match("^(|c[^|]+|Hitem:.-|h|r) goes to (.-) %((.-)%)")
    if l2 and ItemID(l2) == state.itemID then
        local me = ns.FirstName(winner) == ns.FirstName(UnitName("player"))
        Finish(me and (Skin.GOOD .. "You won it! (" .. how .. ")|r") or (Skin.MUTED .. "Won by|r " .. winner .. Skin.MUTED .. " (" .. how .. ")|r"), me and 8 or 4, me)
        return
    end
    local l3 = msg:match("^Roll for (|c[^|]+|Hitem:.-|h|r) cancelled%.$")
    if l3 and ItemID(l3) == state.itemID then
        Finish(Skin.MUTED .. "Roll cancelled|r", 2)
        return
    end
    local l4 = msg:match("^Rolls closed for (|c[^|]+|Hitem:.-|h|r)%.$") or msg:match("^No rolls for (|c[^|]+|Hitem:.-|h|r)%.$")
    if l4 and ItemID(l4) == state.itemID then
        state.closed = true
        Refresh()
    end
end

-- My own /roll result, from the system chat
function ns.OnPopupRoll(msg)
    if not state or state.closed or not ns.ParseRoll then return end
    local player, value, low, high = ns.ParseRoll(msg)
    if not player or low ~= 1 or (high ~= 100 and high ~= 99) then return end
    if ns.FirstName(player) ~= ns.FirstName(UnitName("player")) then return end
    if state.rolledValue then return end -- first roll counts
    state.rolledValue = value
    state.rolled = string.format("You rolled %s%d|r %s", Skin.ACCENT, value, high == 100 and "(MS)" or "(OS)")
    Refresh()
    -- Close shortly after rolling; it comes back if you win
    local mine = state
    C_Timer.After(1.2, function()
        if state == mine and pop and not state.result then pop:Hide() end
    end)
end

------------------------------------------------------------------------
-- Test mode: what a raider sees. A pretend raid leader announces a
-- roll-off; roll from the popup, and after 15 seconds the winner is
-- announced (you, if you rolled main spec above 70).
------------------------------------------------------------------------
-- The running popup test, if any, and a way to stop it (Test mode tab)
function ns.TestPopupStateAny() return state end

function ns.TestPopupState()
    if state and state.test and not state.result then return state end
end

function ns.StopTestPopup()
    if state and state.test then
        state = nil
        if pop then pop:Hide() end
    end
end

function ns.TestPopup()
    local it = ns.TEST_ITEMS[2]
    ns.OnRollAnnounce("You have 15 seconds to roll on " .. it.link .. " - /roll = MS, /roll 99 = OS · MS > OS, MS +1 > OS")
    if not state then
        print(ns.CHAT .. "the roll popup is turned off. Turn it on in Settings first.")
        return
    end
    state.test = true
    local mine = state
    print(ns.CHAT .. "|cff9499a8[test]|r roll popup: a pretend roll-off has started. Roll from the popup; the winner is announced in 15 seconds.")
    C_Timer.After(15, function()
        if state ~= mine then return end
        local me = UnitName("player")
        local won = mine.rolledValue and mine.kind == "MS" and mine.rolledValue > 70
        local msg = won and string.format("%s was awarded to %s. Congrats! (MS, rolled %d)", it.link, me, mine.rolledValue)
            or string.format("%s was awarded to Bun Bunbun. Congrats! (MS, rolled 71)", it.link)
        print(ns.CHAT .. "|cff9499a8[test]|r " .. msg)
        ns.OnRollAnnounce(msg)
    end)
end
