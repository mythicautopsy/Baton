-- Baton: raid bar. One small, movable strip for the raid leader:
--
--   [Ready] [Pull 10] [Loot: ML]         Ready check, pull countdown (right-
--                                        click for 5 / 10 / 15s), loot method
--   (8 target icons)  [x]                click: mark your target (again: clear)
--   (8 world flares)  [x]                click: place a ground marker; right-
--                                        click: remove it. Works in combat.
--
-- Shown only in a group, and only when you can use it (party, or raid
-- leader / assist). World markers are secure buttons, so the bar's
-- visibility uses a state driver and is only changed out of combat.

local _, ns = ...
local Skin = ns.Skin

local BTN = 22
local bar
local pending -- visibility change waiting for the end of combat

-- World markers 1-8 and the raid icon that matches each colour
local WORLD_ICON = { 6, 4, 3, 7, 1, 2, 5, 8 } -- square, triangle, diamond, cross, star, circle, moon, skull
local WORLD_NAME = { "Blue square", "Green triangle", "Purple diamond", "Red cross", "Yellow star", "Orange circle", "Silver moon", "White skull" }
local TARGET_NAME = { "Star", "Circle", "Diamond", "Triangle", "Moon", "Square", "Cross", "Skull" }

-- Order on the bar and the ring: Skull, Cross, Moon, then the rest
local ICON_ORDER = { 8, 7, 5, 6, 4, 3, 2, 1 }
local WORLD_OF_ICON = {}
for w, icon in ipairs(WORLD_ICON) do WORLD_OF_ICON[icon] = w end

local function IconPath(i) return "Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. i end

local function CanLead()
    if not IsInGroup() then return false end
    if not IsInRaid() then return true end
    return UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")
end

------------------------------------------------------------------------
-- Actions
------------------------------------------------------------------------
local pullEnds = 0

local function Pull()
    local secs = tonumber(ns.db.pullSeconds) or 10
    local cd = C_PartyInfo and C_PartyInfo.DoCountdown
    if GetTime() < pullEnds then
        -- Running: cancel it
        if cd then pcall(cd, 0) end
        pullEnds = 0
        ns.RefreshRaidBar()
        return
    end
    if cd then
        pcall(cd, secs)
    else
        print(ns.CHAT .. "the pull countdown isn't available on this client.")
        return
    end
    pullEnds = GetTime() + secs
    ns.RefreshRaidBar()
    C_Timer.After(secs + 0.2, function() if GetTime() >= pullEnds then ns.RefreshRaidBar() end end)
end

local function LootMethod()
    if GetLootMethod then return ns.SafeCall(GetLootMethod) end
    if C_PartyInfo and C_PartyInfo.GetLootMethod then
        local m = ns.SafeCall(C_PartyInfo.GetLootMethod)
        if m == 2 then return "master" elseif m == 3 or m == 4 then return "group" end
        return m
    end
end

local QUALITY_NAME = { [2] = "Uncommon", [3] = "Rare", [4] = "Epic" }

local function SetThreshold(q)
    ns.db.mlThreshold = q
    if SetLootThreshold then pcall(SetLootThreshold, q) end
end

-- Master loot (you) with your threshold, or back to group loot
local function ToggleLoot()
    if IsInRaid() and not UnitIsGroupLeader("player") then
        print(ns.CHAT .. "only the raid leader can change the loot method.")
        return
    end
    local me = UnitName("player")
    if LootMethod() == "master" then
        if SetLootMethod then pcall(SetLootMethod, "group")
        elseif C_PartyInfo and C_PartyInfo.SetLootMethod then pcall(C_PartyInfo.SetLootMethod, 3) end
    else
        if SetLootMethod then pcall(SetLootMethod, "master", me)
        elseif C_PartyInfo and C_PartyInfo.SetLootMethod then pcall(C_PartyInfo.SetLootMethod, 2, me) end
        -- The threshold can only be set once the method has changed
        C_Timer.After(1, function() SetThreshold(tonumber(ns.db.mlThreshold) or 4) end)
    end
    C_Timer.After(1.2, function() ns.RefreshRaidBar() end)
end

local function MarkTarget(i)
    if not UnitExists("target") then
        print(ns.CHAT .. "target something first.")
        return
    end
    local cur = GetRaidTargetIndex and GetRaidTargetIndex("target")
    if SetRaidTarget then SetRaidTarget("target", cur == i and 0 or i) end
end

-- Remove every target marker: put each on yourself, then take it off
local function ClearTargets()
    if not SetRaidTarget then return end
    for i = 1, 8 do SetRaidTarget("player", i) end
    SetRaidTarget("player", 0)
end

------------------------------------------------------------------------
-- Building the bar
------------------------------------------------------------------------
local function TextButton(label, w, onClick, tipTitle, tipText)
    local b = Skin.Button(bar, label, w, BTN)
    b:SetScript("OnClick", onClick)
    if tipTitle then Skin.Tooltip(b, tipTitle, tipText) end
    return b
end

local function IconButton(parent, icon, size)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(size, size)
    Skin.Backdrop(b, Skin.C.surface2, Skin.C.border)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetPoint("TOPLEFT", 3, -3)
    b.tex:SetPoint("BOTTOMRIGHT", -3, 3)
    b.tex:SetTexture(icon)
    b:SetScript("OnEnter", function(self)
        self:SetBackdropColor(Skin.C.hover[1], Skin.C.hover[2], Skin.C.hover[3], 1)
        if self.tipTitle then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(self.tipTitle, 1, 1, 1)
            if self.tipText then GameTooltip:AddLine(self.tipText, 0.8, 0.8, 0.8, true) end
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self)
        self:SetBackdropColor(Skin.C.surface2[1], Skin.C.surface2[2], Skin.C.surface2[3], 1)
        GameTooltip:Hide()
    end)
    return b
end

local function CreateBar()
    bar = CreateFrame("Frame", "BatonRaidBar", UIParent, "BackdropTemplate")
    Skin.Backdrop(bar, Skin.C.bg, Skin.C.border)
    Skin.LootLayer(bar, "raidBarPos")
    bar:SetFrameStrata("HIGH") -- a toolbar: below Baton's loot windows
    bar:SetMovable(true)
    bar:EnableMouse(true)
    bar:SetClampedToScreen(true)
    local function StartMove()
        if not ns.db.raidBarLocked and not InCombatLockdown() then bar:StartMoving() end
    end
    local function StopMove()
        bar:StopMovingOrSizing()
        ns.db.raidBarPos = Skin.Pin(bar) or ns.db.raidBarPos
    end
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", StartMove)
    bar:SetScript("OnDragStop", StopMove)
    local p = ns.db.raidBarPos
    if p then bar:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else bar:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 20, -220) end

    local pad, gap = 6, 3
    local LABEL_W = 50
    local left = pad + LABEL_W
    local width = left + 9 * BTN + 8 * gap + pad

    -- Left column: a grip to drag the bar (right-click locks it) and the
    -- row names, so target and ground markers can't be mixed up
    local handle = CreateFrame("Button", nil, bar)
    handle:SetPoint("TOPLEFT", 1, -1)
    handle:SetPoint("BOTTOMLEFT", 1, 1)
    handle:SetWidth(LABEL_W + pad - 2)
    handle:RegisterForDrag("LeftButton")
    handle:RegisterForClicks("RightButtonUp")
    handle:SetScript("OnDragStart", StartMove)
    handle:SetScript("OnDragStop", StopMove)
    handle:SetScript("OnClick", function()
        ns.db.raidBarLocked = not ns.db.raidBarLocked
        print(ns.CHAT .. "raid bar " .. (ns.db.raidBarLocked and "locked in place." or "unlocked: drag the dots to move it."))
        ns.RefreshRaidBar()
    end)
    handle:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Raid bar", 1, 1, 1)
        GameTooltip:AddLine(ns.db.raidBarLocked and "Locked. Right-click to unlock." or "Drag here to move it. Right-click to lock it in place.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    handle:SetScript("OnLeave", GameTooltip_Hide)
    bar.grip = {}
    for r = 0, 2 do
        for c = 0, 1 do
            local d = handle:CreateTexture(nil, "ARTWORK")
            d:SetSize(3, 3)
            d:SetPoint("CENTER", handle, "TOPLEFT", (LABEL_W + pad) / 2 - 3 + c * 6, -(pad + BTN / 2) + 6 - r * 6)
            bar.grip[#bar.grip + 1] = d
        end
    end
    local function RowLabel(text, row)
        local t = Skin.Text(handle, Skin.FontSmall)
        t:SetPoint("LEFT", bar, "TOPLEFT", pad + 2, -(pad + row * (BTN + gap) + BTN / 2))
        t:SetText(Skin.MUTED .. text .. "|r")
        return t
    end
    RowLabel("Target", 1)
    RowLabel("Ground", 2)

    -- Row 1: Ready, Pull, Loot
    local rowW = 9 * BTN + 8 * gap
    local readyW, pullW = 58, 62
    bar.ready = TextButton("Ready", readyW, function() if DoReadyCheck then DoReadyCheck() end end,
        "Ready check", "Ask the group if everyone is ready.")
    bar.ready:SetPoint("TOPLEFT", left, -pad)
    bar.pull = TextButton("Pull", pullW, function(_, button)
        if button == "RightButton" then
            local items = {}
            for _, s in ipairs({ 5, 10, 15 }) do
                items[#items + 1] = { text = s .. " seconds" .. ((tonumber(ns.db.pullSeconds) or 10) == s and "  (current)" or ""),
                    fn = function() ns.db.pullSeconds = s ns.RefreshRaidBar() end }
            end
            Skin.Menu(bar.pull, items)
        else
            Pull()
        end
    end, "Pull countdown", "Starts the game's countdown for everyone. Click again to cancel. Right-click to choose 5, 10 or 15 seconds.")
    bar.pull:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    bar.pull:SetPoint("LEFT", bar.ready, "RIGHT", gap, 0)
    bar.loot = TextButton("Loot", rowW - readyW - pullW - 2 * gap, function(_, button)
        if button == "RightButton" then
            local items = {}
            for _, q in ipairs({ 2, 3, 4 }) do
                items[#items + 1] = { text = "Threshold: " .. QUALITY_NAME[q] .. (((tonumber(ns.db.mlThreshold) or 4) == q) and "  (current)" or ""),
                    fn = function() SetThreshold(q) ns.RefreshRaidBar() end }
            end
            Skin.Menu(bar.loot, items)
        else
            ToggleLoot()
        end
    end)
    bar.loot:HookScript("OnEnter", function(self)
        local isML = LootMethod() == "master"
        local q = QUALITY_NAME[tonumber(ns.db.mlThreshold) or 4] or "Epic"
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Loot method: " .. (isML and "master loot" or "group loot"), 1, 1, 1)
        GameTooltip:AddLine(isML and "Click to switch back to group loot."
            or ("Click to switch to master loot (you), threshold " .. q .. "."), 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine("Right-click to choose the threshold.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    bar.loot:HookScript("OnLeave", GameTooltip_Hide)
    bar.loot:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    bar.loot:SetPoint("LEFT", bar.pull, "RIGHT", gap, 0)

    -- Row 2: target markers
    bar.targets = {}
    for pos, i in ipairs(ICON_ORDER) do
        local b = IconButton(bar, IconPath(i), BTN)
        b:SetPoint("TOPLEFT", left + (pos - 1) * (BTN + gap), -(pad + BTN + gap))
        b.tipTitle = TARGET_NAME[i] .. " (target marker)"
        b.tipText = "Puts it on your target. Click again to remove it."
        b:SetScript("OnClick", function() MarkTarget(i) end)
        bar.targets[i] = b
    end
    local clearT = IconButton(bar, "Interface\\Buttons\\UI-GroupLoot-Pass-Up", BTN)
    clearT:SetPoint("TOPLEFT", left + 8 * (BTN + gap), -(pad + BTN + gap))
    clearT.tipTitle = "Clear all target markers"
    clearT:SetScript("OnClick", ClearTargets)

    -- Row 3: world markers (secure: they work in combat)
    bar.world = {}
    -- Same column order as the target row, so each icon sits above its twin
    for pos, icon in ipairs(ICON_ORDER) do
        local i = WORLD_OF_ICON[icon]
        local b = CreateFrame("Button", nil, bar, "SecureActionButtonTemplate,BackdropTemplate")
        b:SetSize(BTN, BTN)
        Skin.Backdrop(b, Skin.C.surface2, Skin.C.border)
        b.tex = b:CreateTexture(nil, "ARTWORK")
        b.tex:SetPoint("TOPLEFT", 3, -3)
        b.tex:SetPoint("BOTTOMRIGHT", -3, 3)
        b.tex:SetTexture(IconPath(WORLD_ICON[i]))
        b.tex:SetDesaturated(false)
        -- A thin coloured base line marks these as ground markers
        local base = b:CreateTexture(nil, "OVERLAY")
        base:SetPoint("BOTTOMLEFT", 2, 1)
        base:SetPoint("BOTTOMRIGHT", -2, 1)
        base:SetHeight(2)
        base:SetColorTexture(Skin.C.accent[1], Skin.C.accent[2], Skin.C.accent[3], 0.9)
        b:SetAttribute("type1", "worldmarker")
        b:SetAttribute("marker1", i)
        b:SetAttribute("action1", "set")
        b:SetAttribute("type2", "worldmarker")
        b:SetAttribute("marker2", i)
        b:SetAttribute("action2", "clear")
        b:RegisterForClicks("AnyUp", "AnyDown")
        b:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(WORLD_NAME[i] .. " (ground marker)", 1, 1, 1)
            GameTooltip:AddLine("Click, then click the ground to place it. Right-click to remove it.", 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end)
        b:HookScript("OnLeave", GameTooltip_Hide)
        b:SetPoint("TOPLEFT", left + (pos - 1) * (BTN + gap), -(pad + 2 * (BTN + gap)))
        bar.world[i] = b
    end
    local clearW = CreateFrame("Button", nil, bar, "SecureActionButtonTemplate,BackdropTemplate")
    clearW:SetSize(BTN, BTN)
    Skin.Backdrop(clearW, Skin.C.surface2, Skin.C.border)
    local cw = clearW:CreateTexture(nil, "ARTWORK")
    cw:SetPoint("TOPLEFT", 3, -3)
    cw:SetPoint("BOTTOMRIGHT", -3, 3)
    cw:SetTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
    clearW:SetAttribute("type", "macro")
    clearW:SetAttribute("macrotext", "/cwm all")
    clearW:RegisterForClicks("AnyUp", "AnyDown")
    clearW:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Clear all ground markers", 1, 1, 1)
        GameTooltip:Show()
    end)
    clearW:HookScript("OnLeave", GameTooltip_Hide)
    clearW:SetPoint("TOPLEFT", left + 8 * (BTN + gap), -(pad + 2 * (BTN + gap)))

    bar:SetSize(width, pad * 2 + 3 * BTN + 2 * gap)
    bar:Hide()
end

------------------------------------------------------------------------
-- Showing and refreshing
------------------------------------------------------------------------
function ns.RefreshRaidBar()
    if not bar then return end
    local secs = tonumber(ns.db.pullSeconds) or 10
    bar.pull:SetText(GetTime() < pullEnds and "Cancel" or ("Pull " .. secs))
    local m = LootMethod()
    local isML = m == "master"
    local q = QUALITY_NAME[tonumber(ns.db.mlThreshold) or 4] or "Epic"
    bar.loot:SetText(isML and ("Master · " .. (q == "Uncommon" and "Green" or q)) or "Group loot")
    local a = ns.db.raidBarLocked and 0.25 or 0.8
    for _, d in ipairs(bar.grip) do d:SetColorTexture(Skin.C.accent[1], Skin.C.accent[2], Skin.C.accent[3], a) end
end

-- Show in a group when you can lead; hide otherwise. Only out of combat.
function ns.UpdateRaidBar()
    if not ns.db then return end
    if InCombatLockdown() then pending = true return end
    pending = false
    local want = ns.db.raidBar ~= false and CanLead()
    if want and not bar then CreateBar() end
    if not bar then return end
    if want then
        RegisterStateDriver(bar, "visibility", "[group] show; hide")
    else
        UnregisterStateDriver(bar, "visibility")
        bar:Hide()
    end
    ns.RefreshRaidBar()
end

function ns.ToggleRaidBar()
    ns.db.raidBar = ns.db.raidBar == false
    ns.UpdateRaidBar()
    print(ns.CHAT .. "raid bar " .. (ns.db.raidBar ~= false and "on. It shows when you're in a group and can lead (party, or raid leader / assist)." or "off."))
    if ns.RefreshUI then ns.RefreshUI() end
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "GROUP_ROSTER_UPDATE", "PARTY_LEADER_CHANGED", "PLAYER_REGEN_ENABLED" }) do ev:RegisterEvent(e) end
pcall(ev.RegisterEvent, ev, "PARTY_LOOT_METHOD_CHANGED")
ev:SetScript("OnEvent", function(_, event)
    if event == "PARTY_LOOT_METHOD_CHANGED" then
        ns.RefreshRaidBar()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pending then ns.UpdateRaidBar() end
    else
        ns.UpdateRaidBar()
    end
end)

------------------------------------------------------------------------
-- Double-click marking: double-click a unit in the world and a ring of
-- the 8 markers opens at the cursor. Pick one to mark that unit (pick
-- its current marker to take it off; the middle clears it).
--
-- Combat safe: it listens to GLOBAL_MOUSE_UP (an event, not a hook on a
-- protected frame), the ring is a plain frame, and SetRaidTarget isn't
-- blocked in combat. The first click of the double-click targets the
-- unit, so the ring marks "target".
------------------------------------------------------------------------
local ring
local DOUBLE = 0.35 -- seconds between the two clicks
local lastUp = 0

local function CanMark()
    if not IsInRaid() then return true end
    return UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")
end

local function OverWorld()
    if GetMouseFoci then
        local foci = GetMouseFoci()
        local f = foci and foci[1]
        return f == nil or f == WorldFrame
    elseif GetMouseFocus then
        local f = GetMouseFocus()
        return f == nil or f == WorldFrame
    end
    return true
end

local function CurrentMark()
    local ok, i = pcall(GetRaidTargetIndex, "target")
    if not ok or ns.IsSecret(i) then return nil end
    return i
end

local function CloseRing()
    if ring then ring:Hide() end
end

local function CreateRing()
    ring = CreateFrame("Frame", "BatonMarkRing", UIParent)
    ring:SetSize(120, 120)
    ring:SetFrameStrata("TOOLTIP")
    ring:SetClampedToScreen(true)
    ring:Hide()
    ring.buttons = {}
    local R = 40
    for pos, i in ipairs(ICON_ORDER) do
        local b = IconButton(ring, IconPath(i), 28)
        -- Skull at the top, then clockwise: Cross, Moon, ...
        local a = math.rad(90 - (pos - 1) * 45)
        b:SetPoint("CENTER", ring, "CENTER", R * math.cos(a), R * math.sin(a))
        b.tipTitle = TARGET_NAME[i]
        b:SetScript("OnClick", function()
            if UnitExists("target") and SetRaidTarget then
                SetRaidTarget("target", CurrentMark() == i and 0 or i)
            end
            CloseRing()
        end)
        ring.buttons[i] = b
    end
    local clear = IconButton(ring, "Interface\\Buttons\\UI-GroupLoot-Pass-Up", 24)
    clear:SetPoint("CENTER")
    clear.tipTitle = "Remove marker"
    clear:SetScript("OnClick", function()
        if UnitExists("target") and SetRaidTarget then SetRaidTarget("target", 0) end
        CloseRing()
    end)
    -- Close after a few seconds without the mouse on it
    ring:SetScript("OnUpdate", function(self, dt)
        if self:IsMouseOver(10, -10, -10, 10) then self.idle = 0 return end
        self.idle = (self.idle or 0) + dt
        if self.idle > 3 then CloseRing() end
    end)
    ring:SetScript("OnShow", function(self) self.idle = 0 end)
end

local function OpenRing()
    if not ring then CreateRing() end
    local cur = CurrentMark()
    for i, b in ipairs(ring.buttons) do
        local c = (cur == i) and Skin.C.accent or Skin.C.border
        b:SetBackdropBorderColor(c[1], c[2], c[3], 1)
    end
    local x, y = GetCursorPosition()
    local s = UIParent:GetEffectiveScale() or 1
    ring:ClearAllPoints()
    ring:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / s, y / s)
    ring:Show()
    if ns.db.lootSounds ~= false and PlaySound and SOUNDKIT and SOUNDKIT.U_CHAT_SCROLL_BUTTON then
        pcall(PlaySound, SOUNDKIT.U_CHAT_SCROLL_BUTTON)
    end
end

local mouse = CreateFrame("Frame")
pcall(mouse.RegisterEvent, mouse, "GLOBAL_MOUSE_DOWN")
pcall(mouse.RegisterEvent, mouse, "GLOBAL_MOUSE_UP")
mouse:SetScript("OnEvent", function(_, event, button)
    if not ns.db or ns.db.dblMark == false then return end
    if event == "GLOBAL_MOUSE_DOWN" then
        -- A click anywhere off the ring closes it
        if ring and ring:IsShown() and not ring:IsMouseOver() then CloseRing() end
        return
    end
    if button ~= "LeftButton" then return end
    if not OverWorld() or not UnitExists("mouseover") then lastUp = 0 return end
    local now = GetTime()
    if now - lastUp <= DOUBLE then
        lastUp = 0
        if CanMark() then OpenRing() end
    else
        lastUp = now
    end
end)

function ns.ToggleDoubleClickMark()
    ns.db.dblMark = ns.db.dblMark == false
    print(ns.CHAT .. "double-click marking " .. (ns.db.dblMark ~= false and "on. Double-click an enemy or player to pick a marker." or "off."))
    if ns.RefreshUI then ns.RefreshUI() end
end
