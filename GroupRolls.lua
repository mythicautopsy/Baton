-- Baton: group loot rolls (Need / Greed / Pass), made for dungeons.
--
-- Two parts, so what needs you and what's just information stay apart:
--
--   Roll bar      only the drops you still have to pick on. Each row shows
--                 the item (icon, name, type, bind), Need / Greed / Pass
--                 buttons (greyed when the game won't allow one, with the
--                 reason) and a thin timer line in the item's colour. Pick,
--                 and the row goes for good.
--   Loot rolls    a small window with every roll of this run: the item,
--                 your pick, and the result ("Rolling · 12s", "Won by X ·
--                 Greed 88"). Click an item for everyone's picks and rolls.
--                 Opened from the "Rolls" button under the bar, or /baton rolls.
--                 It keeps this run only and clears when you leave the group.
--
-- When you win, a short "You won" note shows for a few seconds.
--
-- Picks, rolls and winners come from the game's loot roll history
-- (C_LootHistory: the newer per-drop API or the older per-item one), with the
-- loot chat messages as a backup. Rows keep their own clock, since the game's
-- time left can be hidden from addons in instances.
--
-- The game's big roll popups are switched off the way EllesmereUI does it
-- (GameEvent.UnregisterInternalEvent("START_LOOT_ROLL")); turning the rows
-- off needs a /reload to bring them back. Forever has no Disenchant or
-- Transmog rolls.

local _, ns = ...
local Skin = ns.Skin

local LABEL_OF = { [0] = "Pass", [1] = "Need", [2] = "Greed" }
local COLOR_OF = { [0] = Skin.DIM, [1] = Skin.GOOD, [2] = Skin.INFO }
local RGB_OF = { [0] = { 0.45, 0.47, 0.53 }, [1] = { 0.36, 0.84, 0.54 }, [2] = { 0.56, 0.66, 1 } }
local ROW_W, ROW_H, GAP = 460, 54, 4
local SLIM_H = 26 -- a row after you've picked: one thin line
local MAX_RECORDS, QUIET = 60, 60

local records = {} -- every roll this run, oldest first
ns._rollRecords = records
local rows = {}    -- roll bar rows, top to bottom
ns._groupRows = rows
local pool = {}
local anchor, pill, toast, win
local seq = 0
local Refresh -- updates the Rolls button and the window

-- Why a choice isn't allowed (LOOT_ROLL_INELIGIBLE_REASON1..5 in the game)
local function ReasonText(reason)
    if not reason or reason == 0 then return nil end
    return _G["LOOT_ROLL_INELIGIBLE_REASON" .. reason] or "You can't pick this for this item."
end

local function Me() return UnitName("player") end

-- Pin a frame by its top-left corner, so it grows downward and never shifts
-- when rows are added. Returns the saved position.
local function PinTopLeft(f)
    local l, t = f:GetLeft(), f:GetTop()
    if type(l) ~= "number" or type(t) ~= "number" then return end
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
    return { "TOPLEFT", "BOTTOMLEFT", l, t }
end
-- First name as written ("Airr Teressa" -> "Airr"); ns.FirstName is for matching
local function Short(name) return name and (name:match("^(%S+)") or name) or "?" end
local function IsMe(name) return name and ns.FirstName(name) == ns.FirstName(Me()) end

------------------------------------------------------------------------
-- Records: one per roll
------------------------------------------------------------------------
local function NewRecord(t)
    seq = seq + 1
    t.id = seq
    t.picks = t.picks or {}
    t.started = GetTime()
    t.ends = t.ends or (GetTime() + (t.total or 60))
    records[#records + 1] = t
    while #records > MAX_RECORDS do table.remove(records, 1) end
    return t
end

local function RecordOf(rollID)
    if not rollID or ns.IsSecret(rollID) then return end
    for i = #records, 1, -1 do
        if records[i].rollID == rollID then return records[i] end
    end
end

-- The oldest unfinished real roll for this item that fits
local function FindRecord(itemID, fits)
    for _, rec in ipairs(records) do
        if not rec.test and not rec.finished and rec.itemID == itemID and (not fits or fits(rec)) then return rec end
    end
end

local function AddPick(rec, name, choice)
    local key = name and ns.NameKey(name)
    if not rec or not key or not LABEL_OF[choice] then return end
    local p = rec.picks[key]
    if p then p.choice = choice else rec.picks[key] = { name = name, choice = choice } end
    rec.activity = GetTime()
end

local function AddRollValue(rec, name, choice, roll)
    local key = name and ns.NameKey(name)
    if not rec or not key then return end
    local p = rec.picks[key] or { name = name }
    p.choice, p.roll = choice or p.choice or 1, roll
    rec.picks[key] = p
    rec.activity = GetTime()
end

-- Need first, then Greed, then Pass; highest roll first
local function SortedPicks(rec)
    local list = {}
    for _, p in pairs(rec.picks or {}) do list[#list + 1] = p end
    local rank = { [1] = 1, [2] = 2, [0] = 3 }
    table.sort(list, function(a, b)
        if a.choice ~= b.choice then return (rank[a.choice] or 4) < (rank[b.choice] or 4) end
        if (a.roll or 0) ~= (b.roll or 0) then return (a.roll or 0) > (b.roll or 0) end
        return a.name < b.name
    end)
    return list
end

local function Counts(rec)
    local n = { [0] = 0, [1] = 0, [2] = 0 }
    for _, p in pairs(rec.picks or {}) do n[p.choice] = (n[p.choice] or 0) + 1 end
    return n
end

------------------------------------------------------------------------
-- Roll bar rows
------------------------------------------------------------------------
local function Layout()
    if not anchor then return end
    local y = 0
    for _, r in ipairs(rows) do
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, -y)
        y = y + (r.slim and SLIM_H or ROW_H) + GAP
    end
    anchor:SetHeight(math.max(1, y))
    if pill then
        pill:ClearAllPoints()
        pill:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, -y)
    end
end

-- Full row (icon 40, name, timer bar, pills) or, once you've picked, a thin
-- line: small icon, name, then the timer bar with your pick / the winner.
local function SetSlim(r, slim)
    if r.slim == slim then return end
    r.slim = slim
    r:SetHeight(slim and SLIM_H or ROW_H)
    r.icon:SetSize(slim and 20 or 40, slim and 20 or 40)
    r.icon:ClearAllPoints()
    r.icon:SetPoint("LEFT", slim and 4 or 7, 0)
    r.ilvl:SetShown(not slim)
    for _, b in ipairs(r.buttons) do b:SetShown(not slim) end
    r.name:ClearAllPoints()
    r.barBg:ClearAllPoints()
    if slim then
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
        r.name:SetWidth(170)
        r.barBg:SetPoint("LEFT", r.name, "RIGHT", 8, 0)
        r.barBg:SetPoint("RIGHT", r, "RIGHT", -6, 0)
        r.barBg:SetHeight(16)
    else
        r.name:SetWidth(0)
        r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 10, -1)
        r.name:SetPoint("RIGHT", r.lastPill, "LEFT", -10, 0)
        r.barBg:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 10, 0)
        r.barBg:SetPoint("RIGHT", r.lastPill, "LEFT", -10, 0)
        r.barBg:SetHeight(16)
    end
    Layout()
end

local function Release(r)
    for i, x in ipairs(rows) do
        if x == r then table.remove(rows, i) break end
    end
    r:Hide()
    r.rec = nil
    pool[#pool + 1] = r
    Layout()
end

local function RowOf(rec)
    if not rec then return end
    for _, r in ipairs(rows) do if r.rec == rec then return r end end
end

local function DropRow(rec)
    local r = RowOf(rec)
    if r then Release(r) end
end

-- "Mail · Legs · Binds on pickup", or why you can't Need
local function SubText(rec)
    if rec.canNeed == false and not rec.sample then
        local why = ReasonText(rec.reasonNeed)
        return Skin.WARN .. (why and ("Can't Need: " .. why:gsub("%.$", "")) or "You can't Need this") .. "|r"
    end
    local parts = {}
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if getInfo and (rec.link or rec.itemID) then
        local _, _, _, _, _, _, subType, _, equipLoc = ns.SafeCall(getInfo, rec.link or rec.itemID)
        if type(subType) == "string" and subType ~= "" and not ns.IsSecret(subType) then parts[#parts + 1] = subType end
        local slot = type(equipLoc) == "string" and equipLoc ~= "" and _G[equipLoc]
        if type(slot) == "string" and slot ~= subType then parts[#parts + 1] = slot end
    end
    if rec.bop then parts[#parts + 1] = "Binds on pickup" end
    if (rec.count or 1) > 1 then parts[#parts + 1] = "×" .. rec.count end
    return table.concat(parts, " · ")
end

local Picked
local LINGER = 3 -- seconds a finished row stays before it fades away
local LINGER_SLIM = 2 -- the same for a row you already picked on

-- Item level for the icon corner (nil until the game has the item info)
local function ItemLevel(rec)
    if rec.ilvl then return rec.ilvl end
    local src = rec.link or rec.itemID
    if not src then return end
    local lvl
    local detailed = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
    if detailed then lvl = ns.SafeCall(detailed, src) end
    if type(lvl) ~= "number" or ns.IsSecret(lvl) then
        local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
        if getInfo then
            local _, _, _, l = ns.SafeCall(getInfo, src)
            lvl = l
        end
    end
    if type(lvl) == "number" and not ns.IsSecret(lvl) and lvl > 1 then rec.ilvl = lvl end
    return rec.ilvl
end

-- Class-coloured name for a group member, as written
local function ClassName(name)
    local _, class = UnitClass(name)
    if not class then
        local short = Short(name)
        _, class = UnitClass(short)
    end
    return ns.ColorName(Short(name), class)
end

-- Pill buttons: "Need 2", "Greed 3", "Pass 1", tinted by choice
local function PaintPill(b, state)
    local c = RGB_OF[b.choiceValue]
    if state == "chosen" then
        b:SetBackdropColor(c[1], c[2], c[3], 0.28)
        b:SetBackdropBorderColor(c[1], c[2], c[3], 1)
        b:SetAlpha(1)
    elseif state == "hover" then
        b:SetBackdropColor(c[1], c[2], c[3], 0.24)
        b:SetBackdropBorderColor(c[1], c[2], c[3], 0.9)
    else
        b:SetBackdropColor(c[1], c[2], c[3], 0.10)
        b:SetBackdropBorderColor(c[1], c[2], c[3], 0.45)
        b:SetAlpha(state == "dim" and 0.35 or 1)
    end
end

local function MakeChoiceButton(r, choice)
    local b = CreateFrame("Button", nil, r, "BackdropTemplate")
    b:SetSize(choice == 2 and 62 or 56, 22)
    Skin.Backdrop(b, Skin.C.surface2, Skin.C.border)
    b.text = b:CreateFontString(nil, "OVERLAY")
    b.text:SetFontObject(Skin.FontSmall)
    b.text:SetPoint("CENTER")
    local c = RGB_OF[choice]
    b.text:SetTextColor(c[1], c[2], c[3])
    b.choiceValue = choice
    PaintPill(b, "normal")
    b:SetScript("OnEnter", function(self)
        if self.clickable then PaintPill(self, "hover") end
        if self.reason then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine("Can't " .. LABEL_OF[choice], 1, 1, 1)
            GameTooltip:AddLine(self.reason, 0.94, 0.39, 0.43, true)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self)
        PaintPill(self, self.state or "normal")
        GameTooltip:Hide()
    end)
    b:SetScript("OnClick", function(self)
        local rec = r.rec
        if not rec or not self.clickable then return end
        if rec.sample then Release(r) return end
        if rec.test then Picked(rec, choice) return end
        if RollOnLoot then pcall(RollOnLoot, rec.rollID, choice) end
        -- Bind-on-pickup Need/Greed waits for the game's confirm (ConfirmLootRoll hook)
        if choice == 0 or not rec.bop then Picked(rec, choice) end
    end)
    return b
end

-- Everyone's picks for the hover: winner first, then highest roll, passes last
local function AddPicksToTooltip(rec, noSpacer)
    local list = SortedPicks(rec)
    if rec.winner then
        for i, p in ipairs(list) do
            if ns.FirstName(p.name) == ns.FirstName(rec.winner) then table.remove(list, i) table.insert(list, 1, p) break end
        end
    end
    if not noSpacer then GameTooltip:AddLine(" ") end
    if #list == 0 then
        GameTooltip:AddLine("No picks yet.", 0.58, 0.6, 0.66)
        return
    end
    for _, p in ipairs(list) do
        local c = RGB_OF[p.choice] or RGB_OF[0]
        local left = ClassName(p.name) .. (IsMe(p.name) and "|cff9499a8 (me)|r" or "")
            .. ((rec.winner and ns.FirstName(p.name) == ns.FirstName(rec.winner)) and "  |TInterface\\TargetingFrame\\UI-RaidTargetingIcon_1:12:12|t" or "")
        local right = LABEL_OF[p.choice] .. ((p.choice ~= 0 and p.roll) and ("  " .. p.roll) or "")
        GameTooltip:AddDoubleLine(left, right, 1, 1, 1, c[1], c[2], c[3])
    end
end

-- Row layout:
--   [icon with item level]  Item name                    [Need 2][Greed 3][Pass 1]
--                           [ timer bar: info ...  12s ]
local function NewRow()
    local r = table.remove(pool)
    if r then return r end
    r = CreateFrame("Frame", nil, anchor, "BackdropTemplate")
    r:SetSize(ROW_W, ROW_H)
    Skin.FadeIn(r)
    Skin.Backdrop(r, Skin.C.bg, Skin.C.border)
    r:EnableMouse(true)
    r:RegisterForDrag("LeftButton")
    local function DragStop()
        anchor:StopMovingOrSizing()
        ns.db.groupRollPos = PinTopLeft(anchor) or ns.db.groupRollPos
    end
    r:SetScript("OnDragStart", function() if not ns.db.rollsLocked then anchor:StartMoving() end end)
    r:SetScript("OnDragStop", DragStop)
    r.icon = Skin.ItemIcon(r, 40)
    r.icon:SetPoint("LEFT", 7, 0)
    r.ilvl = r.icon:CreateFontString(nil, "OVERLAY")
    r.ilvl:SetFontObject(Skin.FontSmall)
    r.ilvl:SetPoint("BOTTOMRIGHT", -2, 2)
    r.ilvl:SetTextColor(1, 1, 1)
    r.ilvl:SetShadowColor(0, 0, 0, 1)
    r.ilvl:SetShadowOffset(1, -1)
    -- Pills, right to left: Pass, Greed, Need
    r.buttons = {}
    local prev
    for _, c in ipairs({ 0, 2, 1 }) do
        local b = MakeChoiceButton(r, c)
        if prev then b:SetPoint("RIGHT", prev, "LEFT", -4, 0) else b:SetPoint("RIGHT", -8, 0) end
        r.buttons[#r.buttons + 1] = b
        prev = b
    end
    r.lastPill = prev
    r.name = Skin.Text(r)
    r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 10, -1)
    r.name:SetPoint("RIGHT", prev, "LEFT", -10, 0)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    -- Timer bar with text on it
    r.barBg = r:CreateTexture(nil, "BACKGROUND", nil, 1)
    r.barBg:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 10, 0)
    r.barBg:SetPoint("RIGHT", prev, "LEFT", -10, 0)
    r.barBg:SetHeight(16)
    r.barBg:SetColorTexture(0.047, 0.051, 0.067, 1)
    r.bar = CreateFrame("StatusBar", nil, r)
    r.bar:SetPoint("TOPLEFT", r.barBg, "TOPLEFT", 1, -1)
    r.bar:SetPoint("BOTTOMRIGHT", r.barBg, "BOTTOMRIGHT", -1, 1)
    r.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    r.barLeft = r.bar:CreateFontString(nil, "OVERLAY")
    r.barLeft:SetFontObject(Skin.FontSmall)
    r.barLeft:SetPoint("LEFT", 5, 0)
    r.barLeft:SetJustifyH("LEFT")
    r.barLeft:SetWordWrap(false)
    r.barLeft:SetShadowColor(0, 0, 0, 1)
    r.barLeft:SetShadowOffset(1, -1)
    r.barRight = r.bar:CreateFontString(nil, "OVERLAY")
    r.barRight:SetFontObject(Skin.FontSmall)
    r.barRight:SetPoint("RIGHT", -5, 0)
    r.barRight:SetShadowColor(0, 0, 0, 1)
    r.barRight:SetShadowOffset(1, -1)
    r.barLeft:SetPoint("RIGHT", r.barRight, "LEFT", -6, 0)
    -- Hover: the item, then everyone's picks and rolls
    local hover = CreateFrame("Button", nil, r)
    hover:SetPoint("TOPLEFT", 4, -4)
    hover:SetPoint("BOTTOMRIGHT", prev, "BOTTOMLEFT", -6, -6)
    hover:RegisterForDrag("LeftButton")
    hover:SetScript("OnDragStart", function() if not ns.db.rollsLocked then anchor:StartMoving() end end)
    hover:SetScript("OnDragStop", DragStop)
    hover:SetScript("OnEnter", function(self)
        local rec = r.rec
        if not rec then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if rec.sample then
            GameTooltip:AddLine("Sample row", 1, 1, 1)
            GameTooltip:AddLine(ns.db.rollsLocked and "The roll bar is locked. Unlock it in Settings to move it." or "Drag to move the roll bar. Type /baton rolls test again to hide.", 0.8, 0.8, 0.8, true)
        else
            local ok = rec.rollID and not rec.finished and pcall(GameTooltip.SetLootRollItem, GameTooltip, rec.rollID)
            if (not ok or GameTooltip:NumLines() == 0) and rec.link then pcall(GameTooltip.SetHyperlink, GameTooltip, rec.link) end
            if GameTooltip:NumLines() == 0 then GameTooltip:AddLine(rec.name or "?", 1, 1, 1) end
            AddPicksToTooltip(rec)
        end
        GameTooltip:Show()
    end)
    hover:SetScript("OnLeave", GameTooltip_Hide)
    return r
end

-- Seconds left on a roll (the game's count if it gives it, else our clock)
local function TimeLeft(rec)
    if rec.rollID and GetLootRollTimeLeft and not rec.ended then
        local ms = ns.SafeCall(GetLootRollTimeLeft, rec.rollID)
        if type(ms) == "number" and not ns.IsSecret(ms) and ms > 0 then return ms / 1000 end
    end
    return math.max(0, (rec.ends or GetTime()) - GetTime())
end

-- Everything on a row that changes: counts, pills, bar text and colour
local function UpdateRow(r)
    local rec = r.rec
    if not rec then return end
    SetSlim(r, (rec.picked ~= nil or rec.finished or rec.ended or rec.settled) and not rec.sample)
    local q = Skin.QUALITY_RGB[rec.quality or 1] or Skin.QUALITY_RGB[1]
    local n = Counts(rec)
    local over = rec.finished or rec.ended
    for _, b in ipairs(r.buttons) do
        local c = b.choiceValue
        b.text:SetText(LABEL_OF[c] .. ((rec.sample or n[c] == 0) and "" or (" " .. n[c])))
        local allowed = c == 0 or (c == 1 and rec.canNeed ~= false) or (c == 2 and rec.canGreed ~= false)
        b.reason = (not allowed) and ReasonText(c == 1 and rec.reasonNeed or rec.reasonGreed) or nil
        b.clickable = allowed and rec.picked == nil and not over
        if rec.picked ~= nil then
            b.state = (rec.picked == c) and "chosen" or "dim"
        elseif over or not allowed then
            b.state = "dim"
        else
            b.state = "normal"
        end
        PaintPill(b, b.state)
    end
    local left = TimeLeft(rec)
    r.bar:SetMinMaxValues(0, rec.total or 60)
    if rec.finished or rec.settled then
        r.bar:SetValue(rec.total or 60)
        r.bar:SetStatusBarColor(0.10, 0.11, 0.14, 1)
        if rec.finished and rec.winner then
            local how = rec.winChoice and ((COLOR_OF[rec.winChoice] or "") .. LABEL_OF[rec.winChoice] .. (rec.winRoll and (" " .. rec.winRoll) or "") .. "|r") or ""
            r.barLeft:SetText((IsMe(rec.winner) and (Skin.GOOD .. "You won|r") or ("Won: " .. ClassName(rec.winner))) .. "  " .. how)
        else
            r.barLeft:SetText(Skin.MUTED .. (rec.finished and "Everyone passed" or "Roll ended") .. "|r")
        end
        r.barRight:SetText(rec.picked ~= nil and (Skin.DIM .. "you: " .. LABEL_OF[rec.picked] .. "|r") or "")
    else
        r.bar:SetValue(rec.ended and 0 or left)
        if left <= 5 and not rec.ended then
            r.bar:SetStatusBarColor(0.72, 0.26, 0.25, 1)
        else
            r.bar:SetStatusBarColor(q[1] * 0.62, q[2] * 0.62, q[3] * 0.62, 1)
        end
        if rec.ended then
            r.barLeft:SetText(Skin.MUTED .. "Waiting for the result...|r")
            r.barRight:SetText("")
        else
            if rec.picked ~= nil then
                local mine = rec.picks[ns.NameKey(Me())]
                r.barLeft:SetText("|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12|t |cffffffff" .. LABEL_OF[rec.picked] .. ((mine and mine.roll) and (" · " .. mine.roll) or "") .. "|r")
            else
                r.barLeft:SetText("|cffe6e6e6" .. SubText(rec) .. "|r")
            end
            r.barRight:SetText("|cffffffff" .. math.ceil(left) .. "s|r")
        end
    end
    local lvl = ItemLevel(rec)
    r.ilvl:SetText((rec.count or 1) > 1 and ("×" .. rec.count) or (lvl and tostring(lvl) or ""))
end

local function Fill(r, rec)
    r.rec = rec
    r:SetAlpha(1)
    r.icon:SetItem(rec.itemID, rec.quality, rec.texture)
    local q = Skin.QUALITY_RGB[rec.quality or 1] or Skin.QUALITY_RGB[1]
    r.name:SetText(rec.name or "?")
    r.name:SetTextColor(q[1], q[2], q[3])
    UpdateRow(r)
end

local CreateAnchor

local function ShowRow(rec)
    CreateAnchor()
    local r = NewRow()
    Fill(r, rec)
    rows[#rows + 1] = r
    r:Show()
    Layout()
    -- Item info (type, item level) may arrive a moment later
    C_Timer.After(0.5, function() if r.rec == rec then UpdateRow(r) end end)
end

------------------------------------------------------------------------
-- Picking and results
------------------------------------------------------------------------
function Picked(rec, choice)
    if not rec or rec.finished or not LABEL_OF[choice] then return end
    rec.picked = choice
    AddPick(rec, Me(), choice)
    Refresh()
end

local function ShowToast(rec)
    if not toast then
        toast = CreateFrame("Frame", "BatonWonNote", UIParent, "BackdropTemplate")
        toast:SetSize(ROW_W, 40)
        Skin.Backdrop(toast, Skin.C.bg, Skin.C.accent)
        Skin.LootLayer(toast)
        toast.icon = Skin.ItemIcon(toast, 28)
        toast.icon:SetPoint("LEFT", 6, 0)
        toast.head = Skin.Text(toast, Skin.FontSmall)
        toast.head:SetPoint("TOPLEFT", toast.icon, "TOPRIGHT", 10, 0)
        toast.item = Skin.Text(toast)
        toast.item:SetPoint("BOTTOMLEFT", toast.icon, "BOTTOMRIGHT", 10, 0)
        toast.item:SetPoint("RIGHT", -10, 0)
        toast.item:SetJustifyH("LEFT")
        toast.item:SetWordWrap(false)
    end
    CreateAnchor()
    toast:ClearAllPoints()
    toast:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, 6)
    toast.icon:SetItem(rec.itemID, rec.quality, rec.texture)
    local how = rec.winChoice and (" · " .. LABEL_OF[rec.winChoice] .. (rec.winRoll and (" " .. rec.winRoll) or "")) or ""
    toast.head:SetText(Skin.GOOD .. "You won|r" .. Skin.MUTED .. how .. "|r")
    local q = Skin.QUALITY_RGB[rec.quality or 1] or Skin.QUALITY_RGB[1]
    toast.item:SetText(rec.name or "?")
    toast.item:SetTextColor(q[1], q[2], q[3])
    toast:SetAlpha(1)
    toast:Show()
    toast.shownAt = GetTime()
    Skin.Sound("win")
    local mine = toast.shownAt
    C_Timer.After(5, function() if toast.shownAt == mine then toast:Hide() end end)
end

-- Loot rolls only opens when you ask for it (/loot, the Rolls button or
-- Settings), never by itself
local function MaybeAutoOpen() end

local function Finish(rec, winner, choice, roll)
    if not rec or rec.finished then return end
    if winner and (choice or roll) then AddRollValue(rec, winner, choice, roll) end
    local p = winner and rec.picks[ns.NameKey(winner)]
    if winner and not p then
        for _, x in ipairs(SortedPicks(rec)) do if ns.FirstName(x.name) == ns.FirstName(winner) then p = x break end end
    end
    rec.finished = true
    rec.winner = winner
    rec.allPassed = not winner
    rec.winChoice = p and p.choice or choice
    rec.winRoll = p and p.roll or roll
    if winner then
        local ok, _, class = pcall(UnitClass, winner)
        if not (ok and class) then ok, _, class = pcall(UnitClass, Short(winner)) end
        if ok and type(class) == "string" and not ns.IsSecret(class) then rec.winClass = class end
    end
    rec.activity = GetTime()
    rec.doneAt = GetTime()
    if winner and IsMe(winner) and not rec.sample then ShowToast(rec) end
    Refresh()
    MaybeAutoOpen()
end

-- The roll ended; the result may still be on its way
local function End(rec)
    if not rec or rec.finished or rec.ended then return end
    rec.ended = true
    rec.endedAt = GetTime()
    rec.activity = GetTime()
    Refresh()
end

-- No result came: use the best roll we know of, or leave it as "Roll ended"
local function Settle(rec)
    for _, p in ipairs(SortedPicks(rec)) do
        if p.choice ~= 0 and p.roll then return Finish(rec, p.name) end
    end
    rec.settled = true
    rec.doneAt = GetTime()
    Refresh()
    MaybeAutoOpen()
end

------------------------------------------------------------------------
-- The Rolls button and the Loot rolls window
------------------------------------------------------------------------
local function StatusText(rec)
    if rec.finished then
        if not rec.winner then return Skin.DIM .. "Everyone passed|r" end
        local how = rec.winChoice and ((COLOR_OF[rec.winChoice] or "") .. LABEL_OF[rec.winChoice] .. (rec.winRoll and (" " .. rec.winRoll) or "") .. "|r") or ""
        if IsMe(rec.winner) then return Skin.GOOD .. "You won|r  " .. how end
        return Skin.MUTED .. "Won by|r " .. rec.winner .. "  " .. how
    end
    if rec.ended then
        return Skin.MUTED .. (rec.settled and "Roll ended" or "Waiting for the result...") .. "|r"
    end
    local n = Counts(rec)
    local left = math.max(0, math.ceil((rec.ends or 0) - GetTime()))
    return Skin.ACCENT .. "Rolling · " .. left .. "s|r   " .. Skin.GOOD .. n[1] .. "|r " .. Skin.INFO .. n[2] .. "|r " .. Skin.DIM .. n[0] .. "|r"
end

local function OpenCount()
    local open, last = 0, 0
    for _, rec in ipairs(records) do
        if not rec.finished and not rec.ended then open = open + 1 end
        last = math.max(last, rec.activity or rec.started or 0)
    end
    return open, last
end

local function UpdatePill()
    if not pill then return end
    local open, last = OpenCount()
    -- Only while you still have something to pick on; once you've picked,
    -- the window opens by itself when the rolls finish (or /baton rolls)
    local waiting = 0
    for _, r in ipairs(rows) do
        local rec = r.rec
        if rec and not rec.sample and rec.picked == nil and not rec.finished and not rec.ended then waiting = waiting + 1 end
    end
    local show = waiting > 0 and not (win and win:IsShown())
    if show then
        pill.text:SetText("Rolls · " .. #records .. (open > 0 and (" · " .. open .. " rolling") or ""))
        pill:SetWidth(math.max(90, math.ceil(pill.text:GetStringWidth() or 80) + 24))
    end
    pill:SetShown(show and true or false)
end

local expanded = {}
local lines = {}
ns._rollLines = lines
local CreateWindow

local function PickSummary(rec)
    local out = {}
    for _, c in ipairs({ 1, 2, 0 }) do
        local names = {}
        for _, p in ipairs(SortedPicks(rec)) do
            if p.choice == c then
                local who = IsMe(p.name) and "you" or Short(p.name)
                names[#names + 1] = who .. ((c ~= 0) and (p.roll and (" " .. p.roll) or (rec.finished and "" or " ...")) or "")
            end
        end
        if #names > 0 then out[#out + 1] = COLOR_OF[c] .. LABEL_OF[c] .. "|r  " .. table.concat(names, ", ") end
    end
    if #out == 0 then out[1] = Skin.DIM .. "No picks yet.|r" end
    return out
end

-- Compact table: 18px rows, small text, a 14px icon per item
local WIN_W, LINE_H, MAX_LINES = 320, 18, 10
local COL_WIN = 200 -- ITEM | WINNER; picks and rolls are in the hover

local function Line(i)
    local l = lines[i]
    if l then return l end
    l = CreateFrame("Button", nil, win.content)
    l:SetHeight(LINE_H)
    l.hl = l:CreateTexture(nil, "HIGHLIGHT")
    l.hl:SetAllPoints()
    l.hl:SetColorTexture(1, 1, 1, 0.05)
    l.mine = l:CreateTexture(nil, "BACKGROUND")
    l.mine:SetPoint("TOPLEFT", -4, 0)
    l.mine:SetPoint("BOTTOMRIGHT", 4, 0)
    l.mine:SetColorTexture(Skin.C.accent[1], Skin.C.accent[2], Skin.C.accent[3], 0.12)
    l.mine:Hide()
    l.icon = l:CreateTexture(nil, "ARTWORK")
    l.icon:SetSize(14, 14)
    l.icon:SetPoint("LEFT", 0, 0)
    l.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    l.item = Skin.Text(l, Skin.FontSmall)
    l.item:SetPoint("LEFT", l.icon, "RIGHT", 5, 0)
    l.item:SetWidth(COL_WIN - 24)
    l.item:SetJustifyH("LEFT")
    l.item:SetWordWrap(false)
    l.status = Skin.Text(l, Skin.FontSmall)
    l.status:SetPoint("LEFT", COL_WIN, 0)
    l.status:SetPoint("RIGHT", 0, 0)
    l.status:SetJustifyH("LEFT")
    l.status:SetWordWrap(false)
    l.detail = Skin.Text(win.content, Skin.FontSmall)
    l.detail:SetJustifyH("LEFT")
    l.detail:SetJustifyV("TOP")
    -- Shift-click links the item in chat
    l:SetScript("OnClick", function(self)
        if self.rec and self.rec.link and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
            ChatEdit_InsertLink(self.rec.link)
        end
    end)
    -- Hover the item: its tooltip
    l:SetScript("OnEnter", function(self)
        if not self.rec then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.rec.link then pcall(GameTooltip.SetHyperlink, GameTooltip, self.rec.link)
        else GameTooltip:AddLine(self.rec.name or "?", 1, 1, 1) end
        GameTooltip:Show()
    end)
    -- Hover the winner: only everyone's picks and rolls (winner first)
    l.winHit = CreateFrame("Button", nil, l)
    l.winHit:SetPoint("TOPLEFT", l, "TOPLEFT", COL_WIN, 0)
    l.winHit:SetPoint("BOTTOMRIGHT", l, "BOTTOMRIGHT", 0, 0)
    l.winHit:SetScript("OnEnter", function(self)
        local rec = l.rec
        if not rec then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Rolls", 1, 0.82, 0)
        AddPicksToTooltip(rec, true)
        GameTooltip:Show()
    end)
    l.winHit:SetScript("OnLeave", GameTooltip_Hide)
    l.winHit:SetScript("OnClick", function() l:Click() end)
    l:SetScript("OnLeave", GameTooltip_Hide)
    lines[i] = l
    return l
end

-- Short result for the table: "Molly Mini 80" with the roll in its colour
-- The winner in their class colour (gold "You" for you); how they won
-- and everyone's rolls are in the hover
local function ShortResult(rec)
    if rec.finished then
        if not rec.winner then return Skin.DIM .. "All passed|r" end
        local who
        if IsMe(rec.winner) then
            who = Skin.ACCENT .. "You|r"
        else
            local class = rec.winClass
            if not class then
                local ok, _, c = pcall(UnitClass, rec.winner)
                if ok and type(c) == "string" and not ns.IsSecret(c) then class = c end
            end
            who = ns.ColorName(Short(rec.winner), class)
        end
        return who
    end
    if rec.ended then return Skin.DIM .. (rec.settled and "Ended" or "...") .. "|r" end
    return Skin.ACCENT .. math.max(0, math.ceil((rec.ends or 0) - GetTime())) .. "s|r"
end

local function RefreshWindow()
    if not win or not win:IsShown() then return end
    win.title:SetText("Loot rolls" .. Skin.DIM .. "  " .. #records .. "|r")
    local width = WIN_W - 24
    win.content:SetWidth(width)
    local y, n = 0, 0
    for i = #records, 1, -1 do -- newest first
        local rec = records[i]
        n = n + 1
        local l = Line(n)
        l.rec = rec
        l:ClearAllPoints()
        l:SetPoint("TOPLEFT", 0, -y)
        l:SetPoint("RIGHT", win.content, "RIGHT", 0, 0)
        local tex = rec.texture
        if not tex and rec.itemID and C_Item and C_Item.GetItemIconByID then tex = ns.SafeCall(C_Item.GetItemIconByID, rec.itemID) end
        l.icon:SetTexture(tex or 134400)
        local q = Skin.QUALITY_RGB[rec.quality or 1] or Skin.QUALITY_RGB[1]
        l.item:SetText((rec.name or "?") .. ((rec.count or 1) > 1 and (" ×" .. rec.count) or ""))
        l.item:SetTextColor(q[1], q[2], q[3])
        l.mine:SetShown(rec.finished and rec.winner ~= nil and IsMe(rec.winner) or false)
        l.status:SetText(ShortResult(rec))
        l:Show()
        y = y + LINE_H
        l.detail:Hide()
    end
    for i = n + 1, #lines do lines[i]:Hide() lines[i].detail:Hide() lines[i].rec = nil end
    win.content:SetHeight(math.max(1, y))
    win.empty:SetShown(#records == 0)
    -- Fit the list; past ten rows it scrolls with the mouse wheel
    local listH = math.min(y, MAX_LINES * LINE_H)
    if #records == 0 then listH = LINE_H end
    win:SetHeight(44 + listH + 8)
end

function Refresh()
    for _, r in ipairs(rows) do
        if r.rec and not r.rec.sample then UpdateRow(r) end
    end
    UpdatePill()
    RefreshWindow()
end
ns.RefreshRolls = function() Refresh() end

function CreateWindow()
    if win then return end
    win = CreateFrame("Frame", "BatonRollsWindow", UIParent, "BackdropTemplate")
    win:SetSize(WIN_W, 80)
    Skin.Backdrop(win, Skin.C.bg, Skin.C.border)
    Skin.LootLayer(win, "rollsWinPos")
    win:SetMovable(true)
    win:EnableMouse(true)
    win:SetClampedToScreen(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", function(self) if not ns.db.rollsLocked then self:StartMoving() end end)
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        ns.db.rollsWinPos = PinTopLeft(self) or ns.db.rollsWinPos
    end)
    local p = ns.db.rollsWinPos
    if p then win:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else win:SetPoint("TOPLEFT", UIParent, "CENTER", 150, 120) end
    -- Older saves were by the centre: switch them to the top-left corner
    if p and p[1] ~= "TOPLEFT" then ns.db.rollsWinPos = PinTopLeft(win) or p end
    win:Hide()
    win:HookScript("OnHide", function() UpdatePill() end)
    -- Gold top line; it shrinks as the auto-close runs out
    local line = win:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", 1, -1)
    line:SetHeight(1)
    line:SetWidth(WIN_W - 2)
    line:SetColorTexture(Skin.C.accent[1], Skin.C.accent[2], Skin.C.accent[3], 1)
    win.topLine = line
    win.title = Skin.Text(win)
    win.title:SetPoint("TOPLEFT", 12, -9)
    local close = Skin.Button(win, "×", 18, 18, "ghost")
    close:SetPoint("TOPRIGHT", -5, -5)
    close:SetScript("OnClick", function() win:Hide() end)
    local clear = Skin.Button(win, "Clear", 44, 18, "ghost")
    clear:SetPoint("RIGHT", close, "LEFT", -4, 0)
    clear:GetFontString():SetFontObject(Skin.FontSmall)
    clear:SetScript("OnClick", function() ns.ClearRolls() end)
    clear:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Clear finished rolls", 1, 1, 1)
        GameTooltip:AddLine("Rolls still going stay in the list.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    clear:SetScript("OnLeave", GameTooltip_Hide)
    local heads = { { "ITEM", 0 }, { "WINNER", COL_WIN } }
    for _, h in ipairs(heads) do
        local t = Skin.Text(win, Skin.FontLabel)
        t:SetText(h[1])
        t:SetPoint("TOPLEFT", 12 + h[2], -30)
    end
    local sep = win:CreateTexture(nil, "ARTWORK")
    sep:SetPoint("TOPLEFT", 12, -42)
    sep:SetPoint("TOPRIGHT", -12, -42)
    sep:SetHeight(1)
    sep:SetColorTexture(Skin.C.border[1], Skin.C.border[2], Skin.C.border[3], 1)
    -- A plain scroll area (no bar): the mouse wheel scrolls past ten rows
    local scroll = CreateFrame("ScrollFrame", nil, win)
    scroll:SetPoint("TOPLEFT", 12, -46)
    scroll:SetPoint("BOTTOMRIGHT", -12, 6)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local max = math.max(0, (win.content:GetHeight() or 0) - (self:GetHeight() or 0))
        self:SetVerticalScroll(math.min(max, math.max(0, (self:GetVerticalScroll() or 0) - delta * LINE_H * 2)))
    end)
    win.content = CreateFrame("Frame", nil, scroll)
    win.content:SetSize(WIN_W - 24, 1)
    scroll:SetScrollChild(win.content)
    win.empty = Skin.Text(win, Skin.FontSmall)
    win.empty:SetPoint("TOPLEFT", 12, -50)
    win.empty:SetText(Skin.MUTED .. "No loot rolls yet this run.|r")
    local acc = 0
    win:SetScript("OnUpdate", function(self, dt)
        acc = acc + dt
        if acc >= 0.5 then acc = 0 RefreshWindow() end
    end)
end

function ns.ToggleRollsWindow(show)
    CreateWindow()
    if show == nil then show = not win:IsShown() end
    win:SetShown(show)
    Refresh()
end

------------------------------------------------------------------------
-- Anchor: the roll bar, the Rolls button and the clock
------------------------------------------------------------------------
function CreateAnchor()
    if anchor then return end
    anchor = CreateFrame("Frame", "BatonGroupRolls", UIParent)
    anchor:SetSize(ROW_W, 1)
    Skin.LootLayer(anchor, "groupRollPos")
    anchor:SetMovable(true)
    anchor:SetClampedToScreen(true)
    local p = ns.db.groupRollPos
    if p then anchor:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else anchor:SetPoint("TOP", UIParent, "TOP", 0, -260) end
    if p and p[1] ~= "TOPLEFT" then ns.db.groupRollPos = PinTopLeft(anchor) or p end
    pill = CreateFrame("Button", nil, anchor, "BackdropTemplate")
    pill:SetHeight(22)
    Skin.Backdrop(pill, { 0.851, 0.663, 0.294, 0.12 }, Skin.C.accent)
    pill.text = pill:CreateFontString(nil, "OVERLAY")
    pill.text:SetFontObject(Skin.FontSmall)
    pill.text:SetPoint("CENTER")
    pill.text:SetTextColor(Skin.C.accentHi[1], Skin.C.accentHi[2], Skin.C.accentHi[3])
    pill:SetScript("OnClick", function() ns.ToggleRollsWindow(true) end)
    pill:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Loot rolls", 1, 1, 1)
        GameTooltip:AddLine("Every roll this run: your pick, who won and everyone's rolls.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    pill:SetScript("OnLeave", GameTooltip_Hide)
    pill:Hide()
    Layout()
    local elapsed = 0
    anchor:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.1 then return end
        elapsed = 0
        pcall(ns._TickGroupRolls)
    end)
end

local pillAcc = 0
function ns._TickGroupRolls()
    local now = GetTime()
    local gone = {}
    for _, r in ipairs(rows) do
        local rec = r.rec
        if rec and not rec.sample then
            UpdateRow(r)
            -- Finished rows stay a while, then fade out
            if rec.doneAt then
                local t = now - rec.doneAt - (r.slim and LINGER_SLIM or LINGER)
                if t >= 0.6 then gone[#gone + 1] = r elseif t > 0 then r:SetAlpha(1 - t / 0.6) end
            end
        end
    end
    for _, r in ipairs(gone) do Release(r) end
    local todo = {}
    for _, rec in ipairs(records) do
        if not rec.finished then
            if rec.test then
                if now >= (rec.ends or 0) then todo[#todo + 1] = { "test", rec } end
            elseif not rec.ended then
                if now > (rec.ends or 0) + 3 then todo[#todo + 1] = { "end", rec } end
            elseif not rec.settled and now - (rec.endedAt or now) > 2 then
                todo[#todo + 1] = { "settle", rec }
            end
        end
    end
    for _, t in ipairs(todo) do
        if t[1] == "test" then ns.ResolveTestRoll(t[2])
        elseif t[1] == "end" then End(t[2])
        else Settle(t[2]) end
    end
    pillAcc = pillAcc + 1
    if pillAcc >= 5 then pillAcc = 0 UpdatePill() end
end

------------------------------------------------------------------------
-- Rolls from the game
------------------------------------------------------------------------
function ns.GroupRollsActive()
    return ns.db and ns.db.groupRolls ~= false
end

local function AddRoll(rollID, rollTime)
    if not ns.GroupRollsActive() or not rollID or ns.IsSecret(rollID) or RecordOf(rollID) then return end
    if rollTime and ns.IsSecret(rollTime) then rollTime = nil end
    if not rollTime and GetLootRollTimeLeft then
        local ms = ns.SafeCall(GetLootRollTimeLeft, rollID)
        if type(ms) == "number" and not ns.IsSecret(ms) and ms > 0 then rollTime = ms end
    end
    local texture, name, count, quality, bop, canNeed, canGreed, _, reasonNeed, reasonGreed = ns.SafeCall(GetLootRollItemInfo, rollID)
    if not name or ns.IsSecret(name) then return end
    local link = ns.SafeCall(GetLootRollItemLink, rollID)
    if link and ns.IsSecret(link) then link = nil end
    local total = math.max(1, (rollTime or 60000) / 1000)
    local rec = NewRecord({
        rollID = rollID, texture = texture, name = name, count = count, quality = quality, bop = bop,
        canNeed = canNeed and true or false, canGreed = canGreed ~= false, reasonNeed = reasonNeed, reasonGreed = reasonGreed,
        link = link, itemID = link and tonumber(link:match("item:(%d+)")), total = total, ends = GetTime() + total,
    })
    ShowRow(rec)
    Skin.Sound("start")
    Refresh()
end

function ns.OnStartLootRoll(rollID, rollTime)
    AddRoll(rollID, rollTime)
end

function ns.OnCancelLootRoll(rollID)
    local rec = RecordOf(rollID)
    if rec then End(rec) end
end

function ns.OnCancelAllLootRolls()
    for _, rec in ipairs(records) do
        if not rec.test and not rec.finished then End(rec) end
    end
end

-- Clear finished rolls from the table; open ones stay
function ns.ClearRolls()
    for i = #records, 1, -1 do
        local rec = records[i]
        if rec.finished or rec.ended then
            expanded[rec.id] = nil
            table.remove(records, i)
        end
    end
    Refresh()
end

-- Leaving the group starts a new run
function ns.OnRollsGroupChanged()
    if IsInGroup and IsInGroup() then return end
    for i = #records, 1, -1 do
        if not records[i].test then
            DropRow(records[i])
            table.remove(records, i)
        end
    end
    for k in pairs(expanded) do expanded[k] = nil end
    Refresh()
end

------------------------------------------------------------------------
-- The game's loot roll history
------------------------------------------------------------------------
local function RecordFor(rollID, link)
    local rec = RecordOf(rollID)
    if rec and not rec.finished then return rec end
    local id = tonumber((link or ""):match("item:(%d+)"))
    return id and FindRecord(id)
end

-- Newer API (per drop): a state per player, and a winner
local STATE_CHOICE = { [0] = 1, [1] = 1, [2] = 2, [3] = 2, [5] = 0 } -- NeedMS, NeedOS, Transmog, Greed, Pass
do -- read the numbers by name from the game when it has them: they aren't the same in every client
    local E = Enum and Enum.EncounterLootDropRollState
    if type(E) == "table" and E.Greed ~= nil then
        local by = { NeedMainSpec = 1, NeedOffSpec = 1, Need = 1, Transmog = 2, Greed = 2, Disenchant = 2, Pass = 0 }
        STATE_CHOICE = {}
        for k, v in pairs(E) do if by[k] and type(v) == "number" then STATE_CHOICE[v] = by[k] end end
    end
end
-- The chat's own words ("Need Roll - 45 for X by You") win over the history's state
local function SaidChoice(rec, name, choice)
    local said = rec.said and rec.said[ns.NameKey(name)]
    if said ~= nil and choice ~= 0 and said ~= 0 then return said end
    return choice
end
-- Each drop in the history belongs to one record for good: the first time
-- we see a drop, it takes the oldest record of that item that no drop has
-- claimed yet (drops come in the same order as the rolls started). Two of
-- the same item never share a result this way.
local function RecordForDrop(key, link, drop)
    for _, rec in ipairs(records) do
        if rec.dropKey == key then return rec end
    end
    local id = tonumber((link or ""):match("item:(%d+)"))
    if not id then return end
    local winner = drop and drop.winner and drop.winner.playerName
    if winner and ns.IsSecret(winner) then winner = nil end
    local finishedMatch, open, any
    for _, rec in ipairs(records) do
        if not rec.test and not rec.dropKey and rec.itemID == id then
            if winner and rec.finished and rec.winner and ns.FirstName(rec.winner) == ns.FirstName(winner) then
                finishedMatch = finishedMatch or rec
            end
            if not rec.finished then open = open or rec end
            any = any or rec
        end
    end
    -- Already settled from chat with this winner, else the copy still rolling
    local rec = finishedMatch or open or any
    if rec then rec.dropKey = key end
    return rec
end

local function FromDrop(drop, key)
    if type(drop) ~= "table" then return end
    local link = drop.itemHyperlink
    if ns.IsSecret(link) then return end
    local rec = RecordForDrop(key, link, drop)
    if not rec or rec.finished and not drop.winner and not drop.allPassed then return end
    for _, info in ipairs(drop.rollInfos or {}) do
        local name = info.playerName
        local choice = STATE_CHOICE[info.state]
        if name and not ns.IsSecret(name) and choice then
            choice = SaidChoice(rec, name, choice)
            if info.roll and not ns.IsSecret(info.roll) and choice ~= 0 then AddRollValue(rec, name, choice, info.roll) else AddPick(rec, name, choice) end
        end
    end
    local w = drop.winner
    if w and w.playerName and not ns.IsSecret(w.playerName) then
        local wc = STATE_CHOICE[w.state]
        if wc then wc = SaidChoice(rec, w.playerName, wc) end
        Finish(rec, w.playerName, wc, (not ns.IsSecret(w.roll)) and w.roll or nil)
    elseif drop.allPassed then
        Finish(rec, nil)
    else
        Refresh()
    end
end

function ns.OnLootHistoryDrop(encounterID, lootListID)
    local LH = C_LootHistory
    if #records == 0 or not (LH and LH.GetSortedInfoForDrop and encounterID and lootListID) then return end
    if ns.IsSecret(encounterID) or ns.IsSecret(lootListID) then return end
    FromDrop(ns.SafeCall(LH.GetSortedInfoForDrop, encounterID, lootListID), encounterID .. ":" .. lootListID)
end

-- Older API (per item): rollID, players with rollType (1 Need, 2 Greed,
-- 3 Disenchant, 0 Pass) and roll, and a winner once done
local function FromItem(itemIdx)
    local LH = C_LootHistory
    if not (LH and LH.GetItem and LH.GetPlayerInfo) then return end
    local rollID, link, numPlayers, isDone, winnerIdx = ns.SafeCall(LH.GetItem, itemIdx)
    local rec = RecordFor(rollID, link)
    if not rec then return end
    for p = 1, numPlayers or 0 do
        local name, _, rollType, roll = ns.SafeCall(LH.GetPlayerInfo, itemIdx, p)
        if name and not ns.IsSecret(name) and rollType then
            local choice = rollType == 3 and 2 or rollType
            if roll and choice ~= 0 then AddRollValue(rec, name, choice, roll) else AddPick(rec, name, choice) end
        end
    end
    if isDone then
        if winnerIdx then
            local name, _, rollType, roll = ns.SafeCall(LH.GetPlayerInfo, itemIdx, winnerIdx)
            if name then return Finish(rec, name, rollType == 3 and 2 or rollType, roll) end
        else
            return Finish(rec, nil)
        end
    end
    Refresh()
end

function ns.OnLootHistoryItem(itemIdx)
    if #records == 0 then return end
    if itemIdx then return FromItem(itemIdx) end
    local LH = C_LootHistory
    local n = LH and LH.GetNumItems and ns.SafeCall(LH.GetNumItems) or 0
    for i = 1, n do FromItem(i) end
end

------------------------------------------------------------------------
-- The game's loot messages (backup): who picked what, rolls and winner.
-- Patterns come from the game's own strings, so they follow its language.
------------------------------------------------------------------------
local MESSAGES = {
    -- order matters: the specific ones before the general "%s ... %s" ones
    { "LOOT_ROLL_ALL_PASSED", "allpassed", nil, "Everyone passed on: %s" },
    { "LOOT_ROLL_YOU_WON", "wonself", nil, "You won: %s" },
    { "LOOT_ROLL_NEED_SELF", "pickself", 1, "You have selected Need for: %s" },
    { "LOOT_ROLL_GREED_SELF", "pickself", 2, "You have selected Greed for: %s" },
    { "LOOT_ROLL_PASSED_SELF", "pickself", 0, "You passed on: %s" },
    { "LOOT_ROLL_PASSED_SELF_AUTO", "pickself", 0, "You automatically passed on: %s because you cannot loot that item." },
    { "LOOT_ROLL_ROLLED_NEED_ROLE_BONUS", "roll", 1 },
    { "LOOT_ROLL_ROLLED_NEED", "roll", 1, "Need Roll - %d for %s by %s" },
    { "LOOT_ROLL_ROLLED_GREED", "roll", 2, "Greed Roll - %d for %s by %s" },
    { "LOOT_ROLL_NEED", "pick", 1, "%s has selected Need for: %s" },
    { "LOOT_ROLL_GREED", "pick", 2, "%s has selected Greed for: %s" },
    { "LOOT_ROLL_PASSED_AUTO", "pick", 0, "%s automatically passed on: %s because he cannot loot that item." },
    { "LOOT_ROLL_PASSED_AUTO_FEMALE", "pick", 0, "%s automatically passed on: %s because she cannot loot that item." },
    { "LOOT_ROLL_PASSED", "pick", 0, "%s passed on: %s" },
    { "LOOT_ROLL_WON", "won", nil, "%s won: %s" },
}

-- "%s rolls %d" -> a pattern, and which argument each capture is
local function ToPattern(fmt)
    if type(fmt) ~= "string" or fmt == "" then return end
    local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    local args, n = {}, 0
    p = p:gsub("%%(%d)%%%$([sd])", function(i, t) args[#args + 1] = tonumber(i) return t == "d" and "\1" or "\2" end)
    p = p:gsub("%%([sd])", function(t) n = n + 1 args[#args + 1] = n return t == "d" and "\1" or "\2" end)
    p = p:gsub("\1", "(%%d+)"):gsub("\2", "(.-)")
    return "^" .. p .. "$", args
end

local compiled
local function Compile()
    compiled = {}
    for _, m in ipairs(MESSAGES) do
        local pat, args = ToPattern(_G[m[1]] or m[4])
        if pat then compiled[#compiled + 1] = { pat = pat, args = args, kind = m[2], choice = m[3] } end
    end
end

local function Parse(msg)
    if not compiled then Compile() end
    for _, c in ipairs(compiled) do
        local caps = { msg:match(c.pat) }
        if caps[1] then
            local a = {}
            for i, v in ipairs(caps) do a[c.args[i] or i] = v end
            return c, a
        end
    end
end
ns._ParseRollMessage = Parse -- for tests

local function ItemOf(text) return tonumber((text or ""):match("item:(%d+)")) end

function ns.OnRollChat(msg)
    if ns.rollDebug and type(msg) == "string" and not ns.IsSecret(msg) then
        print(ns.CHAT .. "|cff9499a8loot line:|r " .. msg:gsub("|", "||") .. (Parse(msg) and "  |cff5bd68a(read)|r" or "  |cfff0646e(not read)|r"))
    end
    if type(msg) ~= "string" or ns.IsSecret(msg) or #records == 0 then return end
    local c, a = Parse(msg)
    if not c then return end
    local me = Me()
    local kind = c.kind
    if kind == "pick" or kind == "pickself" then
        local name = kind == "pick" and a[1] or me
        local item = ItemOf(kind == "pick" and a[2] or a[1])
        local key = ns.NameKey(name)
        local rec = FindRecord(item, function(r) return not r.picks[key] end) or FindRecord(item)
        if rec and key then rec.said = rec.said or {} rec.said[key] = c.choice end
        AddPick(rec, name, c.choice)
    elseif kind == "roll" then
        local roll, item, name = tonumber(a[1]), ItemOf(a[2]), a[3]
        if name == YOU or name == "you" then name = me end
        local key = ns.NameKey(name)
        local rec = FindRecord(item, function(r) local p = r.picks[key] return not (p and p.roll) end) or FindRecord(item)
        if rec and key then rec.said = rec.said or {} rec.said[key] = c.choice end
        AddRollValue(rec, name, c.choice, roll)
        if rec and rec.finished and rec.winner and ns.FirstName(rec.winner) == ns.FirstName(name) and c.choice then
            rec.winChoice = c.choice
        end
        if rec then Refresh() end
    elseif kind == "won" or kind == "wonself" then
        local name = kind == "won" and a[1] or me
        local item = ItemOf(kind == "won" and a[2] or a[1])
        -- Already shown (from the loot history)? Then this message is that win
        for _, r in ipairs(records) do
            if not r.test and r.itemID == item and r.finished and not r.chatWin
                and r.winner and ns.FirstName(r.winner) == ns.FirstName(name) then
                r.chatWin = true
                return
            end
        end
        -- Otherwise: the open copy where this player has the best roll,
        -- then one they picked on, then the oldest
        local key = ns.NameKey(name)
        local best
        for _, r in ipairs(records) do
            if not r.test and not r.finished and r.itemID == item then
                local p = r.picks[key]
                local top = SortedPicks(r)[1]
                if p and p.roll and top and top.name == p.name then best = r break end
                if not best and p and p.choice ~= 0 then best = r end
            end
        end
        best = best or FindRecord(item)
        if best then best.chatWin = true end
        return Finish(best, name)
    elseif kind == "allpassed" then
        local item = ItemOf(a[1])
        for _, r in ipairs(records) do -- already shown from the loot history
            if not r.test and r.itemID == item and r.finished and not r.winner and not r.chatWin then r.chatWin = true return end
        end
        local rec = FindRecord(item)
        if rec then rec.chatWin = true return Finish(rec, nil) end
    end
    Refresh()
end

------------------------------------------------------------------------
-- Turning the rows on
------------------------------------------------------------------------
-- Close the game's big roll popups (only while our rows are on)
local suppressed = false
function ns.SetupGroupRolls()
    if not ns.GroupRollsActive() then return end
    if not suppressed then
        local ge = _G.GameEvent
        if ge and type(ge.UnregisterInternalEvent) == "function" then
            pcall(ge.UnregisterInternalEvent, "START_LOOT_ROLL")
            suppressed = true
        end
    end
    -- Rolls made elsewhere (an addon, or the game's confirm) mark the row
    if not ns.rollHooked then
        ns.rollHooked = true
        if type(RollOnLoot) == "function" then
            hooksecurefunc("RollOnLoot", function(rollID, rollType)
                local rec = RecordOf(rollID)
                if rec and (rollType == 0 or not rec.bop) then Picked(rec, rollType) end
            end)
        end
        if type(ConfirmLootRoll) == "function" then
            hooksecurefunc("ConfirmLootRoll", function(rollID, rollType) Picked(RecordOf(rollID), rollType) end)
        end
    end
    -- Rolls already up when we load (after a /reload mid-roll)
    if GetActiveLootRollIDs then
        for _, id in ipairs(ns.SafeCall(GetActiveLootRollIDs) or {}) do AddRoll(id) end
    end
    -- EllesmereUI's own loot roll list would show the same rolls twice
    -- (checked a little later, once its settings have loaded)
    C_Timer.After(5, function()
        local lr = _G.EllesmereUI and _G.EllesmereUI._LootRolls
        if lr and type(lr.Get) == "function" and ns.SafeCall(lr.Get, "enabled") then
            print(ns.CHAT .. "EllesmereUI's Loot Roll Frame is also on, so rolls would show twice. Turn it off in EllesmereUI's Quality of Life settings (Loot), or turn Baton's rows off in its Settings.")
        end
    end)
end

------------------------------------------------------------------------
-- Sample rows, to see and move the roll bar
------------------------------------------------------------------------
local SAMPLES = {
    { name = "Bow of the Queen", quality = 4, itemID = 50002, canNeed = true, canGreed = true, bop = true },
    { name = "Plague Boots", quality = 3, itemID = 60003, canNeed = false, canGreed = true, reasonNeed = 1 },
    { name = "Ghoul Fang", quality = 2, itemID = 2001, canNeed = true, canGreed = true, count = 3 },
}

function ns.ToggleSampleRolls()
    CreateAnchor()
    local had = false
    for i = #rows, 1, -1 do
        if rows[i].rec and rows[i].rec.sample then had = true Release(rows[i]) end
    end
    if had then return end
    for _, s in ipairs(SAMPLES) do
        local rec = { sample = true, name = s.name, quality = s.quality, itemID = s.itemID, count = s.count, bop = s.bop,
            canNeed = s.canNeed, canGreed = s.canGreed, reasonNeed = s.reasonNeed, total = 60, ends = GetTime() + 40, picks = {} }
        local r = NewRow()
        Fill(r, rec)
        rows[#rows + 1] = r
        r:Show()
    end
    Layout()
    print(ns.CHAT .. "sample rows shown. Drag one to move the roll bar; click a button to clear it. /baton rolls test hides them.")
end

------------------------------------------------------------------------
-- Test mode: three drops; the test party picks while the timer runs
------------------------------------------------------------------------
local LABEL = LABEL_OF

function ns.ResolveTestRoll(rec)
    if not rec or rec.finished then return end
    for _, p in ipairs(rec.plan or {}) do
        if not rec.picks[ns.NameKey(p.name)] then AddPick(rec, p.name, p.choice) end
    end
    for _, p in pairs(rec.picks) do
        if p.choice ~= 0 then p.roll = math.random(1, 100) end
    end
    local list = SortedPicks(rec)
    local win1 = list[1] and list[1].choice ~= 0 and list[1] or nil
    local raid = ns.TestRaid()
    local entry = {
        itemID = rec.itemID, itemName = rec.name, quality = rec.quality, count = rec.count or 1, time = time(),
        player = win1 and win1.name or nil, allPassed = (win1 == nil) or nil, rolls = {},
    }
    for _, x in ipairs(list) do
        if x.choice ~= 0 then entry.rolls[#entry.rolls + 1] = { player = x.name, choice = LABEL[x.choice], roll = x.roll } end
    end
    if win1 then entry.winRoll = { choice = LABEL[win1.choice], roll = win1.roll } end
    raid.loot[#raid.loot + 1] = entry
    Finish(rec, win1 and win1.name or nil)
    -- Test raiders aren't in your group, so take their class from the test list
    if win1 and not rec.winClass then
        for _, t in ipairs(ns.TEST_ROLLERS or {}) do
            if ns.FirstName(t[1]) == ns.FirstName(win1.name) then rec.winClass = t[2] break end
        end
        Refresh()
    end
    if ns.RefreshUI then ns.RefreshUI() end
end

function ns.TestGroupLoot()
    CreateAnchor()
    local defs = {
        { ns.TEST_ITEMS[1], true, nil, nil, true }, { ns.TEST_ITEMS[3], false, 1 }, { ns.TEST_ITEMS[4], true, nil, 3 },
    }
    for _, def in ipairs(defs) do
        local it = def[1]
        local rec = NewRecord({ test = true, name = it.name, quality = it.quality, itemID = it.itemID, link = it.link,
            count = def[4], bop = def[5], canNeed = def[2], canGreed = true, reasonNeed = def[3], total = 20,
            ends = GetTime() + 20, plan = {} })
        ShowRow(rec)
        for _, p in ipairs(ns.TEST_ROLLERS) do
            local choice = ({ 1, 2, 0 })[math.random(1, 3)]
            if choice == 1 and not rec.canNeed then choice = 2 end
            rec.plan[#rec.plan + 1] = { name = p[1], choice = choice }
            C_Timer.After(1 + math.random() * 14, function()
                if not rec.finished then AddPick(rec, p[1], choice) Refresh() end
            end)
        end
    end
    Skin.Sound("start")
    Refresh()
    print(ns.CHAT .. "|cff9499a8[test]|r group loot: three drops to pick on. After you pick, open the Rolls button under the bar to watch the picks come in and see who wins (20s).")
end

-- Test rolls still running, and the most time left on one
function ns.TestGroupState()
    local n, left = 0, 0
    for _, rec in ipairs(records) do
        if rec.test and not rec.finished then
            n = n + 1
            left = math.max(left, (rec.ends or 0) - GetTime())
        end
    end
    return n, left
end

function ns.StopTestGroupLoot()
    for i = #records, 1, -1 do
        if records[i].test then
            DropRow(records[i])
            table.remove(records, i)
        end
    end
    Refresh()
end
