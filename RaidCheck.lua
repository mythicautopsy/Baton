-- Baton: raid check. One window with everyone in the group: their role and
-- their answer to the ready check, by raid group.
--
--   Ready check 14/20   12s                      [x]
--   Group 1           Group 2           ...
--   [T] Moose   ok    [H] Lumi    ?
--   ...
--   2 tanks · 4 healers · 14 damage · 0 no role
--                               [Role check] [Ready check]
--
-- Opens when a ready check starts and you can lead (or you clicked Ready on
-- the raid bar). Closes by itself 3 seconds after everyone is ready, and if
-- you started the check with "Pull when everyone's ready" on, starts the pull.
-- Escape doesn't close it (it would, every time you close a whisper).

local _, ns = ...
local Skin = ns.Skin

local ROW_H, COL_W, PAD, HEAD, FOOT = 18, 148, 16, 58, 60
local PER_ROW = 4 -- raid groups side by side

local win
local check = { active = false, ends = 0, doneAt = 0, status = {} } -- status[name] = "ready" / "notready" / "waiting" / "noanswer"

local ROLE_TEX = "Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES"
local ROLE_COORDS = {
    TANK = { 0, 19 / 64, 22 / 64, 41 / 64 },
    HEALER = { 20 / 64, 39 / 64, 1 / 64, 20 / 64 },
    DAMAGER = { 20 / 64, 39 / 64, 22 / 64, 41 / 64 },
}
local STATUS_TEX = {
    ready = "Interface\\RaidFrame\\ReadyCheck-Ready",
    notready = "Interface\\RaidFrame\\ReadyCheck-NotReady",
    noanswer = "Interface\\RaidFrame\\ReadyCheck-NotReady",
    waiting = "Interface\\RaidFrame\\ReadyCheck-Waiting",
}

local function Safe(fn, ...)
    if not fn then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if not ok or ns.IsSecret(a) then return nil end
    return a, b, c
end

local function CanLead()
    if not IsInGroup() then return false end
    if not IsInRaid() then return true end
    return UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")
end
ns.RaidCheckCanLead = CanLead

-- Everyone in the group: { name, class, role, group, online, unit }
local function Members()
    local out = {}
    if IsInRaid() then
        for i = 1, (GetNumGroupMembers() or 0) do
            -- name, rank, subgroup, level, class, classFile, zone, online
            local ok, name, _, group, _, _, class, _, online = pcall(GetRaidRosterInfo, i)
            if ok and name then
                out[#out + 1] = { unit = "raid" .. i, name = name, class = class, online = online and true or false,
                    group = (not ns.IsSecret(group) and tonumber(group)) or 1 }
            end
        end
    elseif IsInGroup() then
        for _, u in ipairs({ "player", "party1", "party2", "party3", "party4" }) do
            if UnitExists(u) then
                local name = Safe(UnitName, u)
                local _, class = Safe(UnitClass, u)
                out[#out + 1] = { unit = u, name = name or "?", group = 1, class = class,
                    online = Safe(UnitIsConnected, u) ~= false }
            end
        end
    end
    for _, m in ipairs(out) do
        if ns.IsSecret(m.name) or type(m.name) ~= "string" then m.name = "?" end
        if ns.IsSecret(m.class) then m.class = nil end
        local role = UnitGroupRolesAssigned and Safe(UnitGroupRolesAssigned, m.unit)
        m.role = (role == "TANK" or role == "HEALER" or role == "DAMAGER") and role or nil
    end
    return out
end

-- Read everyone's answer while the check runs (the game forgets them after)
local function ReadStatus()
    if not GetReadyCheckStatus then return end
    for _, m in ipairs(Members()) do
        local s = Safe(GetReadyCheckStatus, m.unit)
        if s == "ready" or s == "notready" or s == "waiting" then check.status[m.name] = s end
    end
end

local function Counts(list)
    local ready, total = 0, 0
    for _, m in ipairs(list) do
        if m.online then
            total = total + 1
            if check.status[m.name] == "ready" then ready = ready + 1 end
        end
    end
    return ready, total
end

------------------------------------------------------------------------
-- The window
------------------------------------------------------------------------
local rows = {}

local function Row(i)
    if rows[i] then return rows[i] end
    local r = CreateFrame("Frame", nil, win.body)
    r:SetSize(COL_W - 8, ROW_H)
    r.role = r:CreateTexture(nil, "ARTWORK")
    r.role:SetSize(14, 14)
    r.role:SetPoint("LEFT", 0, 0)
    r.role:SetTexture(ROLE_TEX)
    r.noRole = Skin.Text(r, Skin.FontLabel)
    r.noRole:SetPoint("CENTER", r.role, "CENTER", 0, 0)
    r.noRole:SetText("–")
    r.name = Skin.Text(r, Skin.FontNormal)
    r.name:SetPoint("LEFT", r.role, "RIGHT", 5, 0)
    r.name:SetPoint("RIGHT", -22, 0)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.status = r:CreateTexture(nil, "ARTWORK")
    r.status:SetSize(14, 14)
    r.status:SetPoint("RIGHT", -2, 0)
    r.off = Skin.Text(r, Skin.FontLabel)
    r.off:SetPoint("RIGHT", -2, 0)
    rows[i] = r
    return r
end

local heads = {}
local function Head(g)
    if heads[g] then return heads[g] end
    local h = Skin.Text(win.body, Skin.FontLabel)
    h:SetText("GROUP " .. g)
    heads[g] = h
    return h
end

local function Refresh()
    if not win or not win:IsShown() then return end
    if check.active then ReadStatus() end
    local list = Members()
    table.sort(list, function(a, b)
        if a.group ~= b.group then return a.group < b.group end
        return a.name < b.name
    end)
    -- the groups that have someone in them, in order
    local groups, byGroup = {}, {}
    for _, m in ipairs(list) do
        if not byGroup[m.group] then byGroup[m.group] = {} groups[#groups + 1] = m.group end
        table.insert(byGroup[m.group], m)
    end
    for _, h in pairs(heads) do h:Hide() end
    for _, r in ipairs(rows) do r:Hide() end
    local cols = math.max(1, math.min(PER_ROW, #groups))
    local blockH = 16 + 5 * ROW_H + 8
    local n = 0
    local tanks, heals, dps, none = 0, 0, 0, 0
    for gi, g in ipairs(groups) do
        local cx = ((gi - 1) % cols) * COL_W
        local cy = -math.floor((gi - 1) / cols) * blockH
        local h = Head(g)
        h:ClearAllPoints()
        h:SetPoint("TOPLEFT", cx, cy)
        h:SetShown(IsInRaid())
        local top = IsInRaid() and cy - 16 or cy
        for j, m in ipairs(byGroup[g]) do
            n = n + 1
            local r = Row(n)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", cx, top - (j - 1) * ROW_H)
            local c = m.role and ROLE_COORDS[m.role]
            r.role:SetShown(c ~= nil)
            if c then r.role:SetTexCoord(c[1], c[2], c[3], c[4]) end
            r.noRole:SetShown(c == nil)
            if m.role == "TANK" then tanks = tanks + 1 elseif m.role == "HEALER" then heals = heals + 1
            elseif m.role == "DAMAGER" then dps = dps + 1 else none = none + 1 end
            local short = ns.FirstName and ns.FirstName(m.name) or m.name
            r.name:SetText(m.online and ns.ColorName(short, m.class) or (Skin.MUTED .. short .. "|r"))
            local s = check.status[m.name]
            if not m.online then
                r.status:Hide()
                r.off:SetText(Skin.MUTED .. "offline|r")
                r.off:Show()
            elseif s and STATUS_TEX[s] then
                r.off:Hide()
                r.status:SetTexture(STATUS_TEX[s])
                r.status:SetDesaturated(s == "noanswer")
                r.status:Show()
            else
                r.off:Hide()
                r.status:Hide()
            end
            r:Show()
        end
    end
    local blocks = math.max(1, math.ceil(#groups / cols))
    local bodyH = IsInRaid() and blocks * blockH or math.max(1, #list) * ROW_H + 4
    win:SetSize(math.max(300, cols * COL_W + PAD * 2), HEAD + bodyH + FOOT)

    -- title line: the check's progress or result
    local ready, total = Counts(list)
    if check.active then
        local left = math.max(0, math.ceil(check.ends - GetTime()))
        win.state:SetText("|cffe6a56e" .. ready .. "/" .. total .. " ready|r" .. Skin.MUTED .. "  ·  " .. left .. "s|r")
    elseif check.doneAt > 0 then
        local missing = total - ready
        win.state:SetText(missing == 0 and "|cff5bd68aEveryone is ready|r"
            or ("|cffe06c5c" .. missing .. " not ready|r" .. Skin.MUTED .. "  ·  " .. ready .. "/" .. total .. "|r"))
    else
        win.state:SetText(Skin.MUTED .. "No ready check yet|r")
    end
    local parts = {}
    parts[#parts + 1] = tanks .. (tanks == 1 and " tank" or " tanks")
    parts[#parts + 1] = heals .. (heals == 1 and " healer" or " healers")
    parts[#parts + 1] = dps .. " damage"
    if none > 0 then parts[#parts + 1] = "|cffe6a56e" .. none .. " no role|r" end
    win.roles:SetText(table.concat(parts, Skin.MUTED .. "  ·  |r"))
    local lead = CanLead()
    win.readyBtn:SetEnabled(lead and not check.active)
    win.roleBtn:SetEnabled(lead and InitiateRolePoll ~= nil)
end
ns.RefreshRaidCheck = Refresh

-- Tanks, healers, damage and no role, for the raid bar's tooltip
function ns.RoleCounts()
    local t, h, d, none = 0, 0, 0, 0
    for _, m in ipairs(Members()) do
        if m.role == "TANK" then t = t + 1 elseif m.role == "HEALER" then h = h + 1
        elseif m.role == "DAMAGER" then d = d + 1 else none = none + 1 end
    end
    return t, h, d, none
end

local function Create()
    win = Skin.Window("BatonRaidCheck", 340, 220, "Raid check")
    for i = #UISpecialFrames, 1, -1 do -- not on the Escape list
        if UISpecialFrames[i] == "BatonRaidCheck" then table.remove(UISpecialFrames, i) end
    end
    win:Hide()
    win:SetFrameStrata("HIGH")
    local p = ns.db and ns.db.raidCheckPos
    win:ClearAllPoints()
    if p and p[1] then win:SetPoint(p[1], UIParent, p[1], p[2], p[3]) else win:SetPoint("TOP", UIParent, "TOP", 0, -120) end
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, _, x, y = self:GetPoint()
        if ns.db then ns.db.raidCheckPos = { point, x, y } end
    end)
    win.state = Skin.Text(win, Skin.FontNormal)
    win.state:SetPoint("LEFT", win.title, "RIGHT", 12, 0)
    win.body = CreateFrame("Frame", nil, win)
    win.body:SetPoint("TOPLEFT", PAD, -HEAD + 8)
    win.body:SetPoint("BOTTOMRIGHT", -PAD, FOOT)
    win.roles = Skin.Text(win, Skin.FontSmall)
    win.roles:SetPoint("BOTTOMLEFT", PAD, 40)
    win.readyBtn = Skin.Button(win, "Ready check", 104, 24, "primary")
    win.readyBtn:SetPoint("BOTTOMRIGHT", -PAD, 12)
    win.readyBtn:SetScript("OnClick", function() ns.StartReadyCheck() end)
    win.roleBtn = Skin.Button(win, "Role check", 96, 24)
    win.roleBtn:SetPoint("RIGHT", win.readyBtn, "LEFT", -6, 0)
    win.roleBtn:SetScript("OnClick", function() ns.StartRoleCheck() end)
    Skin.Tooltip(win.roleBtn, "Role check", "Asks everyone to pick tank, healer or damage. Their icons update here as they answer.")
    win.hint = Skin.Text(win, Skin.FontLabel)
    win.hint:SetPoint("BOTTOMLEFT", PAD, 18)
    win.hint:SetText("Drag to move")
    win:SetScript("OnShow", Refresh)
    local t = 0
    win:SetScript("OnUpdate", function(self, dt)
        t = t + dt
        if t < 0.25 then return end
        t = 0
        if check.closeAt and GetTime() > check.closeAt then
            check.closeAt = nil
            self:Hide()
        elseif check.active then
            Refresh()
            if GetTime() > check.ends + 1 then ns._RaidCheckEnd() end
        end
    end)
end

function ns.ShowRaidCheck()
    if not win then Create() end
    win:Show()
    Refresh()
end

function ns.ToggleRaidCheck()
    if not win then Create() end
    if win:IsShown() then win:Hide() else ns.ShowRaidCheck() end
end

------------------------------------------------------------------------
-- Starting a check
------------------------------------------------------------------------
function ns.StartReadyCheck()
    if not IsInGroup() then print(ns.CHAT .. "you're not in a group.") return end
    if check.active then ns.ShowRaidCheck() return end
    if not CanLead() then print(ns.CHAT .. "only the leader or an assist can start a ready check.") ns.ShowRaidCheck() return end
    check.mineUntil = GetTime() + 5 -- this check is yours (for the auto pull)
    if DoReadyCheck then DoReadyCheck() end
    ns.ShowRaidCheck()
end

function ns.StartRoleCheck()
    if not IsInGroup() then print(ns.CHAT .. "you're not in a group.") return end
    if not CanLead() then print(ns.CHAT .. "only the leader or an assist can start a role check.") return end
    if not InitiateRolePoll then print(ns.CHAT .. "this version of the game has no role check.") return end
    local ok = pcall(InitiateRolePoll)
    if not ok then print(ns.CHAT .. "the game didn't start the role check.") end
    ns.ShowRaidCheck()
end

local function OnStart(timeLeft, starter)
    check.active = true
    check.status = {}
    check.closeAt = nil
    check.allReady = nil
    local me = UnitName("player")
    check.mine = (check.mineUntil and GetTime() < check.mineUntil)
        or (type(starter) == "string" and not ns.IsSecret(starter) and me and ns.NameKey(starter) == ns.NameKey(me)) or false
    check.mineUntil = nil
    local secs = tonumber(timeLeft)
    if not secs or ns.IsSecret(secs) then secs = 30 end
    check.ends = GetTime() + secs
    if CanLead() then ns.ShowRaidCheck() end
end

-- Everyone who's online has clicked ready
local function EveryoneReady()
    local any = false
    for _, m in ipairs(Members()) do
        if m.online then
            if check.status[m.name] ~= "ready" then return false end
            any = true
        end
    end
    return any
end

-- Once per check: close the window in 3 seconds and, if you started the check
-- and asked for it, start the pull countdown
local function OnEveryoneReady()
    if check.allReady then return end
    check.allReady = true
    check.closeAt = GetTime() + 3
    if ns.db.autoPull and check.mine and not InCombatLockdown() and ns.StartPull then
        ns.StartPull()
    end
end

function ns._RaidCheckEnd()
    if not check.active then return end
    ReadStatus()
    check.active = false
    check.doneAt = GetTime()
    -- no answer by the end counts as not ready
    local all = true
    for _, m in ipairs(Members()) do
        local s = check.status[m.name]
        if m.online and s ~= "ready" then
            all = false
            if s == nil or s == "waiting" then check.status[m.name] = "noanswer" end
        end
    end
    if all then OnEveryoneReady() end
    Refresh()
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "READY_CHECK", "READY_CHECK_CONFIRM", "READY_CHECK_FINISHED", "GROUP_ROSTER_UPDATE",
    "ROLE_CHANGED_INFORM", "PLAYER_ROLES_ASSIGNED", "ROLE_POLL_BEGIN" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event, a1, a2)
    if event == "READY_CHECK" then
        OnStart(a2, a1)
    elseif event == "READY_CHECK_CONFIRM" then
        if check.active then
            ReadStatus()
            if EveryoneReady() then OnEveryoneReady() end
        end
        Refresh()
    elseif event == "READY_CHECK_FINISHED" then
        ns._RaidCheckEnd()
    elseif event == "ROLE_POLL_BEGIN" then
        if CanLead() then ns.ShowRaidCheck() end
    else
        if event == "GROUP_ROSTER_UPDATE" and not IsInGroup() and win then win:Hide() end
        Refresh()
    end
end)

ns._raidCheck = check
