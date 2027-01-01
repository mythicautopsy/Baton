-- Baton: raid bar. One small, movable strip for the raid leader:
--
--   [Ready] [Roles] [Pull 10] [Break 5]  Ready check, role check (both open
--                                        RaidCheck.lua's window; right-click
--                                        either for just the window), pull
--                                        countdown, break timer (right-click
--                                        Pull / Break for the length)
--   (grip: drag to move; right-click: loot method and lock)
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
local UpdateLive, UpdateMarkers -- defined further down; the bar's OnUpdate calls them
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
local pullEnds, pullTotal = 0, 0

-- A countdown started (by you or another leader): remember when it ends
local function OnPullStart(secs)
    secs = tonumber(secs)
    if not secs or ns.IsSecret(secs) or secs <= 0 then return end
    pullTotal = secs
    pullEnds = GetTime() + secs
end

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
    OnPullStart(secs)
    ns.RefreshRaidBar()
end

------------------------------------------------------------------------
-- Break timer: a raid warning at the start, one minute before the end and
-- at the end, and a countdown on the bar. Other leaders with Baton see the
-- countdown too (addon message); everyone else gets the raid warnings.
------------------------------------------------------------------------
local brk = { ends = 0, total = 0, mine = false, warned = false }
local PREFIX = "BatonBar"
if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end

local function Announce(text)
    local channel = IsInRaid() and ((UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) and "RAID_WARNING" or "RAID")
        or (IsInGroup() and "PARTY") or nil
    if channel then pcall(SendChatMessage, text, channel) else print(ns.CHAT .. text) end
end

local function Tell(msg)
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) or not IsInGroup() then return end
    pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, IsInRaid() and "RAID" or "PARTY")
end

local function BackAt(secs)
    if not GetGameTime then return "" end
    local h, m = GetGameTime()
    if type(h) ~= "number" or type(m) ~= "number" or ns.IsSecret(h) then return "" end
    local total = (h * 60 + m + math.ceil(secs / 60)) % (24 * 60)
    return (" Back at %02d:%02d server time."):format(math.floor(total / 60), total % 60)
end

local function OnBreakStart(secs, mine)
    secs = tonumber(secs)
    if not secs or secs <= 0 then brk.ends = 0 return end
    brk.total, brk.ends, brk.mine, brk.warned = secs, GetTime() + secs, mine and true or false, false
end

local function Break()
    if GetTime() < brk.ends then
        -- Running: cancel it
        brk.ends = 0
        if brk.mine then Announce("Break cancelled.") end
        Tell("BREAK:0")
        ns.RefreshRaidBar()
        return
    end
    local mins = tonumber(ns.db.breakMinutes) or 5
    local secs = mins * 60
    OnBreakStart(secs, true)
    Announce("Break: " .. mins .. (mins == 1 and " minute." or " minutes.") .. BackAt(secs))
    Tell("BREAK:" .. secs)
    ns.RefreshRaidBar()
end
ns.StartBreak = Break

-- The break's reminders, from whoever started it
local function BreakTick(left)
    if not brk.mine then return end
    if not brk.warned and brk.total > 90 and left <= 60 then
        brk.warned = true
        Announce("Break: 1 minute left.")
    end
end

local function BreakOver()
    local mine = brk.mine
    brk.ends, brk.mine = 0, false
    if mine then Announce("Break's over, back to it!") end
    if PlaySound and SOUNDKIT and SOUNDKIT.READY_CHECK then pcall(PlaySound, SOUNDKIT.READY_CHECK, "Master") end
end

------------------------------------------------------------------------
-- Ready check and pull state (yours or another leader's)
------------------------------------------------------------------------
local rc = { active = false, ends = 0, total = 30, showUntil = 0, pullHint = 0 }

local function GroupUnits()
    local units = {}
    if IsInRaid() then
        for i = 1, (GetNumGroupMembers() or 0) do units[#units + 1] = "raid" .. i end
    else
        units[1] = "player"
        for i = 1, 4 do units[#units + 1] = "party" .. i end
    end
    return units
end

-- Everyone's answer: counts, and who is not ready / hasn't answered
local function ReadCheck()
    local ready, total, notReady, waiting = 0, 0, {}, {}
    if not GetReadyCheckStatus then return ready, total, notReady, waiting end
    for _, u in ipairs(GroupUnits()) do
        if UnitExists(u) then
            local ok, status = pcall(GetReadyCheckStatus, u)
            if ok and type(status) == "string" and not ns.IsSecret(status) then
                total = total + 1
                local okN, name = pcall(UnitName, u)
                local okC, _, class = pcall(UnitClass, u)
                if not okN or ns.IsSecret(name) then name = "?" end
                if not okC or ns.IsSecret(class) then class = nil end
                if status == "ready" then ready = ready + 1
                elseif status == "notready" then notReady[#notReady + 1] = { name = name, class = class }
                else waiting[#waiting + 1] = { name = name, class = class } end
            end
        end
    end
    return ready, total, notReady, waiting
end

local function OnReadyCheckStart(timeLeft)
    rc.active = true
    rc.total = tonumber(timeLeft) or 30
    if ns.IsSecret(rc.total) then rc.total = 30 end
    rc.ends = GetTime() + rc.total
    rc.ready, rc.count, rc.notReady, rc.waiting = 0, 0, {}, {}
end

local function OnReadyCheckEnd()
    if not rc.active then return end
    rc.active = false
    -- Anyone still waiting when it ends counts as not ready
    for _, w in ipairs(rc.waiting or {}) do rc.notReady[#rc.notReady + 1] = w end
    rc.waiting = {}
    rc.showUntil = GetTime() + 10
    if #rc.notReady == 0 and (rc.count or 0) > 0 then rc.pullHint = GetTime() + 8 end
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

-- Master loot (you) from a threshold, or group loot. Only the leader can.
local function CanSetLoot()
    if IsInRaid() and not UnitIsGroupLeader("player") then
        print(ns.CHAT .. "only the raid leader can change the loot method.")
        return false
    end
    if not IsInGroup() then print(ns.CHAT .. "you're not in a group.") return false end
    return true
end

local function SetMaster(q)
    if not CanSetLoot() then return end
    q = q or tonumber(ns.db.mlThreshold) or 4
    ns.db.mlThreshold = q
    local me = UnitName("player")
    if LootMethod() == "master" then
        SetThreshold(q)
    else
        if SetLootMethod then pcall(SetLootMethod, "master", me)
        elseif C_PartyInfo and C_PartyInfo.SetLootMethod then pcall(C_PartyInfo.SetLootMethod, 2, me) end
        -- The threshold can only be set once the method has changed
        C_Timer.After(1, function() SetThreshold(q) end)
    end
end

local function SetGroup()
    if not CanSetLoot() then return end
    if SetLootMethod then pcall(SetLootMethod, "group")
    elseif C_PartyInfo and C_PartyInfo.SetLootMethod then pcall(C_PartyInfo.SetLootMethod, 3) end
end
ns.SetMasterLoot, ns.SetGroupLoot = SetMaster, SetGroup

local function LootText()
    if LootMethod() ~= "master" then return "group loot" end
    local q = tonumber(ns.db.mlThreshold) or 4
    return "master loot, " .. (q == 2 and "green" or QUALITY_NAME[q]:lower()) .. " and up"
end

-- Target markers are secure buttons too (type "raidtarget"). Setting a
-- raid icon from addon code is blocked in combat on Forever ("Baton has
-- been blocked from an action only available to the Blizzard UI"), so
-- the game's own secure code does it for us. Never call SetRaidTarget
-- from Baton's Lua.

------------------------------------------------------------------------
-- Building the bar
------------------------------------------------------------------------
local function TextButton(label, w, onClick, tipTitle, tipText)
    local b = Skin.Button(bar, label, w, BTN)
    b:SetScript("OnClick", onClick)
    if tipTitle then Skin.Tooltip(b, tipTitle, tipText) end
    return b
end

-- A thin fill inside a button: grows (ready check) or drains (pull)
local function AddFill(b)
    b.fill = b:CreateTexture(nil, "ARTWORK")
    b.fill:SetPoint("TOPLEFT", 1, -1)
    b.fill:SetPoint("BOTTOMLEFT", 1, 1)
    b.fill:SetWidth(1)
    b.fill:Hide()
end

local function SetFill(b, frac, r, g, bl, a)
    if not frac or frac <= 0 then b.fill:Hide() return end
    b.fill:SetColorTexture(r, g, bl, a or 0.28)
    b.fill:SetWidth(math.max(1, (b:GetWidth() - 2) * math.min(1, frac)))
    b.fill:Show()
end

local function NameList(list, max)
    local out = {}
    for i, p in ipairs(list) do
        if i > max then out[#out + 1] = "|cff9499a8+" .. (#list - max) .. " more|r" break end
        out[#out + 1] = ns.ColorName(ns.FirstName and ns.FirstName(p.name) or p.name, p.class)
    end
    return table.concat(out, ", ")
end

local function IconButton(parent, icon, size, secure)
    local b = CreateFrame("Button", nil, parent,
        secure and "SecureActionButtonTemplate,BackdropTemplate" or "BackdropTemplate")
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
    -- Right-click: loot method, and lock the bar
    handle:SetScript("OnClick", function(self)
        local isML = LootMethod() == "master"
        local q = tonumber(ns.db.mlThreshold) or 4
        local function Now(on) return on and "  |cff5bd68a(now)|r" or "" end
        Skin.Menu(self, {
            { text = "Group loot" .. Now(not isML), fn = SetGroup },
            { text = "Master loot: epic and up" .. Now(isML and q == 4), fn = function() SetMaster(4) end },
            { text = "Master loot: rare and up" .. Now(isML and q == 3), fn = function() SetMaster(3) end },
            { text = "Master loot: green and up" .. Now(isML and q == 2), fn = function() SetMaster(2) end },
            { text = (ns.db.keepLoot and "Keep loot for the end: on" or "Keep loot for the end: off") .. (ns.db.keepLoot and "  |cff5bd68a(now)|r" or ""), fn = function()
                ns.db.keepLoot = not ns.db.keepLoot
                print(ns.CHAT .. (ns.db.keepLoot and "keeping loot for the end of the raid: as master looter, everything at or above your threshold comes to you." or "no longer keeping loot."))
                ns.RefreshRaidBar()
            end },
            { text = "Held loot…", fn = function() ns.ToggleHeld() end },
            { text = ns.db.raidBarLocked and "Unlock the bar" or "Lock the bar in place", fn = function()
                ns.db.raidBarLocked = not ns.db.raidBarLocked
                ns.RefreshRaidBar()
            end },
        })
    end)
    handle:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Raid bar", 1, 1, 1)
        GameTooltip:AddLine("Loot: " .. LootText(), 0.8, 0.8, 0.8)
        GameTooltip:AddLine((ns.db.raidBarLocked and "Locked." or "Drag here to move it.") .. " Right-click: loot method, lock.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    handle:SetScript("OnLeave", GameTooltip_Hide)
    -- Held loot badge: how many items you're still holding (click: the list)
    -- (a small tab on top of the bar, at its left)
    local held = CreateFrame("Button", nil, bar, "BackdropTemplate")
    held:SetSize(64, 18)
    held:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, -1)
    Skin.Backdrop(held, Skin.C.surface, Skin.C.border)
    held.text = Skin.Text(held, Skin.FontSmall)
    held.text:SetPoint("CENTER")
    held:SetScript("OnClick", function() ns.ToggleHeld() end)
    held:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Held loot", 1, 1, 1)
        GameTooltip:AddLine((ns.HeldCount and ns.HeldCount() or 0) .. " items still to hand out. Click for the list.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    held:SetScript("OnLeave", GameTooltip_Hide)
    held:Hide()
    bar.held = held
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

    -- Row 1: Ready, Roles, Pull, Break
    local rowW = 9 * BTN + 8 * gap
    local readyW = math.floor((rowW - 3 * gap) / 4)
    local pullW = readyW
    local lastW = rowW - 3 * gap - 3 * readyW
    -- Click: ready check (or show it, if one is running). Right-click: the window.
    bar.ready = TextButton("Ready", readyW, function(_, button)
        if button == "RightButton" then ns.ToggleRaidCheck() else ns.StartReadyCheck() end
    end)
    bar.ready:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    AddFill(bar.ready)
    bar.ready:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Ready check", 1, 1, 1)
        local list = rc.active and rc or ((GetTime() < rc.showUntil) and rc or nil)
        if list then
            GameTooltip:AddLine((rc.active and "In progress: " or "Last check: ") .. (rc.ready or 0) .. " of " .. (rc.count or 0) .. " ready", 0.8, 0.8, 0.8)
            if rc.notReady and #rc.notReady > 0 then
                GameTooltip:AddLine("|cffe06c5cNot ready:|r " .. NameList(rc.notReady, 12), 1, 1, 1, true)
            end
            if rc.waiting and #rc.waiting > 0 then
                GameTooltip:AddLine("|cff9499a8No answer yet:|r " .. NameList(rc.waiting, 12), 1, 1, 1, true)
            end
        else
            GameTooltip:AddLine("Ask the group if everyone is ready. A window shows each player's answer and role.", 0.8, 0.8, 0.8, true)
        end
        GameTooltip:AddLine("Right-click: open the raid check window", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    bar.ready:HookScript("OnLeave", GameTooltip_Hide)
    bar.ready:SetPoint("TOPLEFT", left, -pad)
    -- Roles: a role check of its own
    bar.roles = TextButton("Roles", readyW, function(_, button)
        if button == "RightButton" then ns.ToggleRaidCheck() else ns.StartRoleCheck() end
    end)
    bar.roles:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    bar.roles:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Role check", 1, 1, 1)
        if ns.RoleCounts then
            local t, h, d, none = ns.RoleCounts()
            GameTooltip:AddLine(t .. " tanks · " .. h .. " healers · " .. d .. " damage" .. (none > 0 and (" · |cffe6a56e" .. none .. " no role|r") or ""), 0.8, 0.8, 0.8)
        end
        GameTooltip:AddLine("Asks everyone to pick tank, healer or damage. Right-click: open the raid check window.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    bar.roles:HookScript("OnLeave", GameTooltip_Hide)
    bar.roles:SetPoint("LEFT", bar.ready, "RIGHT", gap, 0)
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
    end)
    AddFill(bar.pull)
    bar.pull:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Pull countdown", 1, 1, 1)
        if GetTime() < pullEnds then
            GameTooltip:AddLine("Counting down. Click to cancel it for everyone.", 0.8, 0.8, 0.8, true)
        else
            GameTooltip:AddLine("Starts the game's countdown for everyone. Right-click to choose 5, 10 or 15 seconds.", 0.8, 0.8, 0.8, true)
        end
        GameTooltip:Show()
    end)
    bar.pull:HookScript("OnLeave", GameTooltip_Hide)
    bar.pull:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    bar.pull:SetPoint("LEFT", bar.roles, "RIGHT", gap, 0)

    -- Break: a break timer with raid warnings
    bar.brk = TextButton("Break", lastW, function(_, button)
        if button == "RightButton" then
            local items = {}
            for _, m in ipairs({ 5, 10, 15 }) do
                items[#items + 1] = { text = m .. " minutes" .. ((tonumber(ns.db.breakMinutes) or 5) == m and "  (current)" or ""),
                    fn = function() ns.db.breakMinutes = m ns.RefreshRaidBar() end }
            end
            Skin.Menu(bar.brk, items)
        else
            Break()
        end
    end)
    AddFill(bar.brk)
    bar.brk:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    bar.brk:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Break timer", 1, 1, 1)
        if GetTime() < brk.ends then
            GameTooltip:AddLine("On a break. Click to end it early.", 0.8, 0.8, 0.8, true)
        else
            GameTooltip:AddLine("Starts a " .. (tonumber(ns.db.breakMinutes) or 5) .. " minute break: a raid warning now, one a minute before the end, and one when it's over. Right-click to choose 5, 10 or 15 minutes.", 0.8, 0.8, 0.8, true)
        end
        GameTooltip:Show()
    end)
    bar.brk:HookScript("OnLeave", GameTooltip_Hide)
    bar.brk:SetPoint("LEFT", bar.pull, "RIGHT", gap, 0)


    -- Row 2: target markers
    bar.targets = {}
    for pos, i in ipairs(ICON_ORDER) do
        local b = IconButton(bar, IconPath(i), BTN, true)
        b:SetPoint("TOPLEFT", left + (pos - 1) * (BTN + gap), -(pad + BTN + gap))
        b.tipTitle = TARGET_NAME[i] .. " (target marker)"
        b.tipText = "Puts it on your target. Click again to remove it. Works in combat."
        b:SetAttribute("type", "raidtarget")
        b:SetAttribute("unit", "target")
        b:SetAttribute("marker", i)
        b:SetAttribute("action", "toggle")
        b:RegisterForClicks("AnyUp", "AnyDown")
        bar.targets[i] = b
    end
    local clearT = IconButton(bar, "Interface\\Buttons\\UI-GroupLoot-Pass-Up", BTN, true)
    clearT:SetPoint("TOPLEFT", left + 8 * (BTN + gap), -(pad + BTN + gap))
    clearT.tipTitle = "Clear all target markers"
    clearT:SetAttribute("type", "raidtarget")
    clearT:SetAttribute("action", "clear-all")
    clearT:RegisterForClicks("AnyUp", "AnyDown")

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
        base:SetColorTexture(Skin.C.accent[1], Skin.C.accent[2], Skin.C.accent[3], 1)
        base:SetAlpha(0.45)
        b.base = base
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
    local acc, mk = 0, 0
    bar:SetScript("OnUpdate", function(_, dt)
        acc, mk = acc + dt, mk + dt
        if mk >= 0.5 then mk = 0 pcall(UpdateMarkers) end -- the game has no event for ground markers
        if acc < 0.1 then return end
        acc = 0
        local now = GetTime()
        if rc.active or now < rc.showUntil + 0.2 or now < pullEnds + 0.2 or now < rc.pullHint + 0.2 or bar.pull.hinted
            or brk.ends > 0 then
            pcall(UpdateLive)
        end
    end)
    bar:Hide()
end

------------------------------------------------------------------------
-- Showing and refreshing
------------------------------------------------------------------------
-- Ready and Pull texts and fills, refreshed while something is running
UpdateLive = function()
    if not bar then return end
    local now = GetTime()
    -- Ready
    if rc.active then
        rc.ready, rc.count, rc.notReady, rc.waiting = ReadCheck()
        bar.ready:SetText((rc.ready or 0) .. "/" .. (rc.count or 0))
        local frac = (rc.count or 0) > 0 and (rc.ready / rc.count) or 0
        SetFill(bar.ready, frac, 0.36, 0.84, 0.54)
        if now > rc.ends + 1 then OnReadyCheckEnd() end
    elseif now < rc.showUntil then
        local n = #(rc.notReady or {})
        if n == 0 then
            bar.ready:SetText("|cff5bd68aReady|r")
            SetFill(bar.ready, 1, 0.36, 0.84, 0.54, 0.18)
        else
            bar.ready:SetText("|cffe06c5c" .. (rc.ready or 0) .. "/" .. (rc.count or 0) .. "|r")
            SetFill(bar.ready, 1, 0.88, 0.42, 0.36, 0.18)
        end
    else
        bar.ready:SetText("Ready")
        SetFill(bar.ready, 0)
    end
    -- Pull
    local secs = tonumber(ns.db.pullSeconds) or 10
    local left = pullEnds - now
    if left > 0 then
        local shown = math.ceil(left)
        bar.pull:SetText((left <= 3 and "|cffe06c5c" or "") .. "Pull " .. shown .. (left <= 3 and "|r" or ""))
        local frac = pullTotal > 0 and left / pullTotal or 0
        if left <= 3 then SetFill(bar.pull, frac, 0.88, 0.42, 0.36, 0.35)
        else SetFill(bar.pull, frac, Skin.C.accent[1], Skin.C.accent[2], Skin.C.accent[3], 0.3) end
    else
        bar.pull:SetText("Pull " .. secs)
        SetFill(bar.pull, 0)
    end
    -- Break
    local bl = brk.ends - now
    if brk.ends > 0 and bl <= 0 then
        BreakOver()
        bl = 0
    end
    if bl > 0 then
        BreakTick(bl)
        local m, sec = math.floor(math.ceil(bl) / 60), math.ceil(bl) % 60
        bar.brk:SetText((bl <= 30 and "|cffe06c5c" or "") .. ("%d:%02d"):format(m, sec) .. (bl <= 30 and "|r" or ""))
        SetFill(bar.brk, brk.total > 0 and bl / brk.total or 0, 0.36, 0.6, 0.9, 0.3)
    else
        bar.brk:SetText("Break " .. (tonumber(ns.db.breakMinutes) or 5))
        SetFill(bar.brk, 0)
    end
    -- Everyone ready: a gold edge on Pull for a few seconds
    if now < rc.pullHint and left <= 0 then
        bar.pull:SetBackdropBorderColor(Skin.C.accent[1], Skin.C.accent[2], Skin.C.accent[3], 1)
        bar.pull.hinted = true
    elseif bar.pull.hinted then
        bar.pull.hinted = false
        bar.pull:SetBackdropBorderColor(Skin.C.border[1], Skin.C.border[2], Skin.C.border[3], 1)
    end
end

-- Which markers are in use: the icon on your target gets a gold edge, and
-- ground markers already placed get a gold edge and a brighter base line.
-- (Only colours change, which is allowed on secure buttons in combat.)
local function SetEdge(b, on)
    local c = on and Skin.C.accent or Skin.C.border
    b:SetBackdropBorderColor(c[1], c[2], c[3], 1)
end

UpdateMarkers = function()
    if not bar then return end
    local cur = UnitExists("target") and ns.SafeCall(GetRaidTargetIndex, "target") or nil
    if ns.IsSecret(cur) then cur = nil end
    for i, b in pairs(bar.targets) do SetEdge(b, cur == i) end
    for i, b in pairs(bar.world) do
        local on = IsRaidMarkerActive and ns.SafeCall(IsRaidMarkerActive, i) or false
        if ns.IsSecret(on) then on = false end
        on = on and true or false
        if b.placed ~= on then
            b.placed = on
            SetEdge(b, on)
            b.base:SetHeight(on and 3 or 2)
            b.base:SetAlpha(on and 1 or 0.45)
        end
    end
end
ns.UpdateRaidMarkers = UpdateMarkers

function ns.RefreshRaidBar()
    if not bar then return end
    UpdateLive()
    UpdateMarkers()
    -- The grip shows the loot method: gold dots for master loot, grey for group loot
    local c = LootMethod() == "master" and Skin.C.accent or Skin.C.muted
    local a = ns.db.raidBarLocked and 0.45 or 0.95
    for _, d in ipairs(bar.grip) do d:SetColorTexture(c[1], c[2], c[3], a) end
    -- Held loot badge
    local n = ns.HeldCount and ns.HeldCount() or 0
    if bar.held then
        bar.held:SetShown(n > 0 or ns.db.keepLoot)
        bar.held.text:SetText((n > 0 and Skin.ACCENT or Skin.MUTED) .. n .. " held|r")
    end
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
for _, e in ipairs({ "PARTY_LOOT_METHOD_CHANGED", "READY_CHECK", "READY_CHECK_CONFIRM", "READY_CHECK_FINISHED",
    "START_PLAYER_COUNTDOWN", "CANCEL_PLAYER_COUNTDOWN", "START_TIMER", "CHAT_MSG_ADDON",
    "PLAYER_TARGET_CHANGED", "RAID_TARGET_UPDATE" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event, a1, a2, a3, a4)
    if event == "READY_CHECK" then
        OnReadyCheckStart(a2)
        ns.RefreshRaidBar()
    elseif event == "READY_CHECK_CONFIRM" then
        ns.RefreshRaidBar()
    elseif event == "READY_CHECK_FINISHED" then
        if rc.active then rc.ready, rc.count, rc.notReady, rc.waiting = ReadCheck() end
        OnReadyCheckEnd()
        ns.RefreshRaidBar()
    elseif event == "START_PLAYER_COUNTDOWN" then
        -- (initiatedBy, timeRemaining, totalTime)
        OnPullStart(a2)
        ns.RefreshRaidBar()
    elseif event == "START_TIMER" then
        -- (timerType, timeRemaining, totalTime): older clients' countdown
        if a1 == 3 or (Enum and Enum.StartTimerType and a1 == Enum.StartTimerType.PlayerCountdown) then
            OnPullStart(a2)
            ns.RefreshRaidBar()
        end
    elseif event == "CANCEL_PLAYER_COUNTDOWN" then
        pullEnds = 0
        ns.RefreshRaidBar()
    elseif event == "CHAT_MSG_ADDON" then
        if a1 == PREFIX and type(a2) == "string" and not ns.IsSecret(a2) then
            local secs = tonumber(a2:match("^BREAK:(%d+)$"))
            local me = UnitName("player")
            local from = type(a4) == "string" and not ns.IsSecret(a4) and a4:gsub("%-.*$", "") or nil
            if secs and from ~= me then
                if secs > 0 then OnBreakStart(secs, false) else brk.ends = 0 end
                ns.RefreshRaidBar()
            end
        end
    elseif event == "PLAYER_TARGET_CHANGED" or event == "RAID_TARGET_UPDATE" then
        pcall(UpdateMarkers)
    elseif event == "PARTY_LOOT_METHOD_CHANGED" then
        ns.RefreshRaidBar()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pending then ns.UpdateRaidBar() end
    else
        ns.UpdateRaidBar()
    end
end)
