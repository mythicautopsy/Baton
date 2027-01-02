-- Baton: held loot. Keep the raid's loot (master loot to yourself) and hand
-- it out at the end: roll each item off, mark the rest for DE, then trade.
--
-- An item you hold is a normal loot entry with entry.held set:
--   "held"   waiting to be rolled (logged as yours, not counted as an item)
--   "won"    rolled off or given: entry.player is the winner, trade it to them
--   "de"     marked for disenchant: entry.player is the disenchanter
--   "bank"   for the guild bank (BoEs and the like): entry.player is the banker
--   "traded" handed over (the loot log shows the real winner from the start)
--
-- Opening a trade with a winner (or the disenchanter) puts their items in the
-- trade window; when the trade completes they're marked traded.

local _, ns = ...
local Skin = ns.Skin

local win
local W, H, ROW_H = 760, 440, 30
local STATUS_ORDER = { held = 1, won = 2, de = 3, bank = 3, traded = 4 }
local TO_TRADE = { won = true, de = true, bank = true }

local function Me() return UnitName("player") end
local function SameName(a, b)
    -- NameKey drops a "-Realm" the trade window may add, and lowercases
    a, b = a and ns.NameKey(a), b and ns.NameKey(b)
    if not a or not b then return false end
    if a == b then return true end
    return a:match("^(%S+)") == b:match("^(%S+)") and (not a:find(" ") or not b:find(" "))
end

------------------------------------------------------------------------
-- Which raid: tonight's, or the last one with loot still to hand out
------------------------------------------------------------------------
local function Pending(raid)
    local n = 0
    for _, l in ipairs(raid and raid.loot or {}) do
        if l.held and l.held ~= "traded" and not l.heldEnded then n = n + 1 end
    end
    return n
end

function ns.HeldRaid()
    local cur = ns.CurrentRaid and ns.CurrentRaid()
    if cur and Pending(cur) > 0 then return cur end
    -- The latest night that still has held loot: tonight's, even if Baton
    -- has moved on to another night (a new instance, past midnight)
    local best
    for _, raid in pairs(ns.db.raids or {}) do
        if not raid.test and Pending(raid) > 0 and (not best or (raid.started or 0) > (best.started or 0)) then best = raid end
    end
    if best and (not cur or time() - (best.started or 0) < 16 * 3600 or not ns.db.keepLoot) then return best end
    return cur or best
end

-- One message for turning Hold loot on or off (Settings, the raid bar, /ba held on)
function ns.SetHoldLoot(on)
    ns.db.keepLoot = on and true or false
    print(ns.CHAT .. (on and "Hold loot is on. As master looter, boss loot goes into your bags, ready to roll after the last boss (/ba held)."
        or "Hold loot is off. Hand out loot as it drops, as usual."))
    if ns.RefreshHeld then ns.RefreshHeld() end
    if ns.RefreshRaidBar then ns.RefreshRaidBar() end
    if ns.RefreshUI then ns.RefreshUI() end
end

function ns.HeldCount()
    return Pending(ns.HeldRaid())
end

local function HeldList(raid)
    local out = {}
    for _, l in ipairs(raid and raid.loot or {}) do
        if l.held and not l.heldEnded then out[#out + 1] = l end
    end
    table.sort(out, function(a, b)
        local x, y = STATUS_ORDER[a.held] or 9, STATUS_ORDER[b.held] or 9
        if (x == 4) ~= (y == 4) then return y == 4 end -- traded last
        return (a.time or 0) < (b.time or 0)
    end)
    return out
end

-- End the night: clear Held loot so it's ready for the next raid. Nothing is
-- deleted: the loot log keeps every item and who won it.
function ns.EndHeld()
    local raid = ns.HeldRaid()
    local n = 0
    for _, l in ipairs(HeldList(raid)) do l.heldEnded = true n = n + 1 end
    if n == 0 then print(ns.CHAT .. "Held loot is already empty.") return end
    if raid then raid.heldEndedAt = time() end
    print(ns.CHAT .. "ended " .. (raid and raid.instance or "the raid") .. ": Held loot is clear for the next raid. Everything is still in the loot log. Changed your mind? /ba held undo")
    if ns.RefreshHeld then ns.RefreshHeld() end
    if ns.RefreshRaidBar then ns.RefreshRaidBar() end
    if ns.RefreshUI then ns.RefreshUI() end
end

-- Bring back the last night you ended
function ns.ReopenHeld()
    local last
    for _, raid in pairs(ns.db.raids or {}) do
        if raid.heldEndedAt and (not last or raid.heldEndedAt > last.heldEndedAt) then last = raid end
    end
    if not last then print(ns.CHAT .. "no ended raid to bring back.") return end
    for _, l in ipairs(last.loot or {}) do l.heldEnded = nil end
    last.heldEndedAt = nil
    print(ns.CHAT .. (last.instance or "the raid") .. " is back in Held loot.")
    if ns.RefreshHeld then ns.RefreshHeld() end
    if ns.RefreshRaidBar then ns.RefreshRaidBar() end
    if ns.RefreshUI then ns.RefreshUI() end
end

StaticPopupDialogs["BATON_END_HELD"] = {
    text = "End %s?\n\nHeld loot is cleared for the next raid. Items not traded yet stay in the loot log, with their winners.",
    button1 = "End raid",
    button2 = CANCEL or "Cancel",
    OnAccept = function() ns.EndHeld() end,
    timeout = 0, whileDead = true, hideOnEscape = true,
}


local function LinkFor(l)
    if l.link then return l.link end
    local _, link = ns.SafeCall(GetItemInfo, l.itemID)
    if type(link) == "string" and not ns.IsSecret(link) then return link end
    return "[" .. (l.itemName or "item") .. "]"
end

------------------------------------------------------------------------
-- Recording
------------------------------------------------------------------------
-- A master-looted item you gave yourself. Returns the entry.
function ns.RecordHeld(link, itemID, quality)
    local raid = ns.CurrentRaid and ns.CurrentRaid()
    if not raid or not ns.RecordGive then return nil end
    local entry = ns.RecordGive(link, itemID, Me(), nil, nil, false)
    if not entry then return nil end
    entry.held, entry.link, entry.quality = "held", link, quality or entry.quality
    entry.rollType, entry.assigned, entry.plusOne = nil, nil, false
    entry.winRoll = { choice = "held" }
    entry.awaitingLoot = true -- the "You receive loot" line that follows is this item
    if ns.RefreshUI then ns.RefreshUI() end
    if ns.RefreshRaidBar then ns.RefreshRaidBar() end
    if C_Timer and C_Timer.After then C_Timer.After(8, function() ns.VerifyHeld(entry) end) end
    return entry
end

-- How many of an item are in your bags (nil if the game won't say)
local function BagCount(itemID)
    local f = (C_Item and C_Item.GetItemCount) or GetItemCount
    local n = f and ns.SafeCall(f, itemID)
    return type(n) == "number" and not ns.IsSecret(n) and n or nil
end

-- A few seconds after keeping an item: if it never reached your bags (the
-- loot window closed before the game handed it over), take it off the list
-- so it isn't listed twice when you loot the corpse again.
function ns.VerifyHeld(entry)
    if not entry or entry.held ~= "held" or not entry.awaitingLoot then return end
    local have = BagCount(entry.itemID)
    if not have then return end
    local owed = 0
    for _, raid in pairs(ns.db.raids or {}) do
        for _, l in ipairs(raid.loot or {}) do
            if l.itemID == entry.itemID and l.held and l.held ~= "traded" and not l.heldEnded then owed = owed + 1 end
        end
    end
    if have < owed then
        ns.UnrecordHeld(entry)
        print(ns.CHAT .. LinkFor(entry) .. " never reached your bags, so it's off the Held loot list. If it's still on the boss, loot it again.")
        if ns.RefreshUI then ns.RefreshUI() end
        if ns.RefreshRaidBar then ns.RefreshRaidBar() end
    end
end

-- The give didn't happen after all: forget it
function ns.UnrecordHeld(entry)
    for _, raid in pairs(ns.db.raids or {}) do
        for i = #raid.loot, 1, -1 do
            if raid.loot[i] == entry then table.remove(raid.loot, i) end
        end
    end
    ns.RefreshHeld()
end

local function SetWinner(l, raid, name, kind, plus)
    local pl = ns.RaidPlayerFor and ns.RaidPlayerFor(raid, name)
    l.player = pl and pl.name or name
    l.rollType = kind
    local special = kind == "DE" or kind == "BANK"
    l.assigned = not special or nil
    l.plusOne = not special and plus and true or false
    l.winRoll = (kind == "DE" and { choice = "disenchanted" }) or (kind == "BANK" and { choice = "guild bank" })
        or { choice = kind and (kind .. " (assigned)") or "assigned" }
    l.rolls = nil
end

function ns.MarkHeldDE(held, de)
    local l = held.entry
    SetWinner(l, held.raid, de, "DE")
    l.held = "de"
    ns.RefreshHeld()
end

function ns.MarkHeldBank(held, banker)
    local l = held.entry
    SetWinner(l, held.raid, banker, "BANK")
    l.held = "bank"
    ns.RefreshHeld()
end

-- DE / Bank buttons: mark it, asking who first if nobody is set
local function ToDE(l, raid)
    local held = { entry = l, raid = raid }
    local de = ns.Disenchanter and ns.Disenchanter()
    if de then ns.MarkHeldDE(held, de) else ns.PickDisenchanter(function() ns.MarkHeldDE(held, ns.Disenchanter()) end) end
end

local function ToBank(l, raid)
    local held = { entry = l, raid = raid }
    local b = ns.Banker and ns.Banker()
    if b then ns.MarkHeldBank(held, b) else ns.PickBanker(function() ns.MarkHeldBank(held, ns.Banker()) end) end
end

local function BackToWaiting(l)
    if l.rollType == "BANK" or l.rollType == "DE" then l.rollType = nil end
    l.held, l.player, l.rollType, l.assigned, l.plusOne, l.rolls = "held", Me(), nil, nil, false, nil
    l.winRoll = { choice = "held" }
    ns.RefreshHeld()
end

------------------------------------------------------------------------
-- Bags: where each held item is, and how long it can still be traded
------------------------------------------------------------------------
local function BagSlots(itemID)
    local B = C_Container
    local out = {}
    if not (B and B.GetContainerNumSlots) then return out end
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, (ns.SafeCall(B.GetContainerNumSlots, bag) or 0) do
            local id = ns.SafeCall(B.GetContainerItemID, bag, slot)
            if id == itemID then out[#out + 1] = { bag = bag, slot = slot } end
        end
    end
    return out
end

local TRADE_PATTERN
local function TradeSeconds(text)
    local h = tonumber(text:match("(%d+)%s*[Hh]our")) or tonumber(text:match("(%d+)%s*hr")) or 0
    local m = tonumber(text:match("(%d+)%s*[Mm]in")) or 0
    local sec = tonumber(text:match("(%d+)%s*[Ss]ec")) or 0
    return h * 3600 + m * 60 + sec
end

local scan
local function TooltipLines(bag, slot)
    local lines = {}
    if C_TooltipInfo and C_TooltipInfo.GetBagItem then
        local data = ns.SafeCall(C_TooltipInfo.GetBagItem, bag, slot)
        for _, line in ipairs(data and data.lines or {}) do
            local t = line.leftText
            if type(t) == "string" and not ns.IsSecret(t) then lines[#lines + 1] = t end
        end
        return lines
    end
    if not scan then
        scan = CreateFrame("GameTooltip", "BatonScanTip", nil, "GameTooltipTemplate")
        scan:SetOwner(WorldFrame, "ANCHOR_NONE")
    end
    scan:ClearLines()
    pcall(scan.SetBagItem, scan, bag, slot)
    for i = 1, (tonumber(scan:NumLines()) or 0) do
        local fs = _G["BatonScanTipTextLeft" .. i]
        local t = fs and fs:GetText()
        if type(t) == "string" and not ns.IsSecret(t) then lines[#lines + 1] = t end
    end
    return lines
end

-- One bag slot: seconds left to trade it, "expired" (soulbound, no timer:
-- can't be traded any more), or nil (no timer: not soulbound)
local function SlotTrade(bag, slot)
    if not TRADE_PATTERN then
        local g = type(BIND_TRADE_TIME_REMAINING) == "string" and BIND_TRADE_TIME_REMAINING
            or "You may trade this item with players that were also eligible to loot this item for the next %s."
        TRADE_PATTERN = g:gsub("([%(%)%.%[%]%*%+%-%?%^%$])", "%%%1"):gsub("%%%%s", "(.+)"):gsub("%%s", "(.+)")
    end
    local bound = type(ITEM_SOULBOUND) == "string" and ITEM_SOULBOUND or "Soulbound"
    local isBound
    for _, t in ipairs(TooltipLines(bag, slot)) do
        local d = t:match(TRADE_PATTERN)
        if d then return TradeSeconds(d) end
        if t == bound then isBound = true end
    end
    return isBound and "expired" or nil
end

-- Seconds left to trade this item: the copy with the least time left (so
-- the warning comes early), nil if no copy has a timer, "expired" if every
-- copy is soulbound for good, false if it's not in your bags.
local tradeCache = {} -- [itemID] = { at, value }
local function TradeLeftNow(itemID)
    local slots = BagSlots(itemID)
    if #slots == 0 then return false end
    local least, anyExpired, anyFree = nil, false, false
    for _, s in ipairs(slots) do
        local v = SlotTrade(s.bag, s.slot)
        if type(v) == "number" then
            if not least or v < least then least = v end
        elseif v == "expired" then
            anyExpired = true
        else
            anyFree = true
        end
    end
    if least then return least end
    if anyExpired and not anyFree then return "expired" end
    return nil
end

local function TradeLeft(itemID)
    local c = tradeCache[itemID]
    if c and GetTime() - c.at < 30 then
        if type(c.value) == "number" then return math.max(0, c.value - (GetTime() - c.at)) end
        return c.value
    end
    local v = TradeLeftNow(itemID)
    tradeCache[itemID] = { at = GetTime(), value = v }
    return v
end
ns.HeldTradeLeft = TradeLeft

local function TradeText(l)
    if l.held == "traded" then return Skin.DIM .. "–|r" end
    local left = TradeLeft(l.itemID)
    if left == false then return Skin.DIM .. "not in bags|r" end
    if left == "expired" then return Skin.BAD .. "expired|r" end
    if not left then return Skin.DIM .. "–|r" end
    local h, m = math.floor(left / 3600), math.floor(left % 3600 / 60)
    local text = h > 0 and (h .. "h " .. m .. "m") or (m .. "m")
    return (left < 20 * 60 and Skin.WARN or Skin.MUTED) .. text .. "|r", left
end

------------------------------------------------------------------------
-- Roll next, post the list
------------------------------------------------------------------------
local function StartHeldRoll(l, raid)
    if ns.CurrentRoll and ns.CurrentRoll() and not ns.CurrentRoll().closed then
        print(ns.CHAT .. "finish the roll-off that's open first: award it or cancel it.")
        if ns.ShowRollWindow then ns.ShowRollWindow() end
        return
    end
    ns.StartRoll(LinkFor(l), nil, nil, { entry = l, raid = raid })
    ns.RefreshHeld()
end

function ns.RollNextHeld()
    local raid = ns.HeldRaid()
    for _, l in ipairs(HeldList(raid)) do
        if l.held == "held" then StartHeldRoll(l, raid) return end
    end
    print(ns.CHAT .. "everything's been rolled. Open a trade with each winner and Baton puts their items in.")
end

local function Post(msg)
    local channel = IsInRaid() and "RAID" or (IsInGroup() and "PARTY") or nil
    if channel then pcall(SendChatMessage, msg, channel) else print(ns.CHAT .. msg) end
end

function ns.PostHeldList()
    local raid = ns.HeldRaid()
    local links = {}
    for _, l in ipairs(HeldList(raid)) do if l.held == "held" then links[#links + 1] = LinkFor(l) end end
    if #links == 0 then print(ns.CHAT .. "nothing left to roll.") return end
    local line, n = "Loot to roll (" .. #links .. "): ", 0
    for _, link in ipairs(links) do
        -- chat lines are capped at 255 characters; links count in full
        if #line + #link + 2 > 250 and n > 0 then
            Post(line)
            line, n = "", 0
        end
        line = line .. (n > 0 and ", " or "") .. link
        n = n + 1
    end
    if n > 0 then Post(line) end
end

------------------------------------------------------------------------
-- The window
------------------------------------------------------------------------
local rows = {}

local function StatusText(l)
    local roll = ns.CurrentRoll and ns.CurrentRoll()
    if l.held == "held" and roll and roll.held and roll.held.entry == l then
        local n = 0
        for _ in pairs(roll.rolls or {}) do n = n + 1 end
        if roll.closed then return Skin.WARN .. "Rolls closed · pick the winner|r" end
        local left = math.max(0, math.ceil((roll.ends or 0) - GetTime()))
        return Skin.WARN .. "Rolling · " .. left .. "s · " .. n .. (n == 1 and " roll" or " rolls") .. "|r"
    end
    local who = l.player and (l.player:match("^(%S+)") or l.player) or "?"
    if l.held == "held" then return Skin.MUTED .. "To roll|r" end
    if l.held == "won" then return Skin.ACCENT .. "Won by " .. who .. "|r" .. Skin.DIM .. " · to trade|r" end
    if l.held == "de" then return Skin.MUTED .. "For DE · " .. who .. "|r" .. Skin.DIM .. " · to trade|r" end
    if l.held == "bank" then return Skin.INFO .. "For the bank · " .. who .. "|r" .. Skin.DIM .. " · to trade|r" end
    if l.rollType == "DE" then return Skin.GOOD .. "Disenchanted by " .. who .. "|r" end
    if l.rollType == "BANK" then return Skin.GOOD .. "Guild bank · " .. who .. "|r" end
    return Skin.GOOD .. "Traded to " .. who .. "|r"
end

local function RowMenu(row)
    local l, raid = row.entry, row.raid
    if not l then return end
    local items = {}
    if l.held ~= "traded" then
        items[#items + 1] = { text = "Give to…", fn = function()
            ns.PickPlayer("Give " .. (l.itemName or "item") .. " to", function(p)
                local plus = (l.quality or 4) >= 4
                SetWinner(l, raid, p.name, (l.quality or 4) >= 4 and "MS" or nil, plus)
                l.held = "won"
                Post(LinkFor(l) .. " was awarded to " .. p.name .. ". Congrats! Open a trade with " .. Me() .. " to get it.")
                ns.RefreshHeld()
            end)
        end }
        if l.held ~= "de" then items[#items + 1] = { text = "Mark for disenchant", fn = function() ToDE(l, raid) end } end
        if l.held ~= "bank" then items[#items + 1] = { text = "Mark for the guild bank", fn = function() ToBank(l, raid) end } end
        if TO_TRADE[l.held] then
            -- the trade happened but Baton didn't see it (traded by hand, mailed, ...)
            items[#items + 1] = { text = "Mark as traded", fn = function()
                l.held, l.tradedAt, l.awaitingLoot = "traded", time(), nil
                ns.RefreshHeld()
                if ns.RefreshUI then ns.RefreshUI() end
            end }
        end
        if l.held ~= "held" then items[#items + 1] = { text = "Back on the roll list", fn = function() BackToWaiting(l) end } end
        if l.held == "held" and TradeLeft(l.itemID) == false then
            -- never arrived (bags full, loot window closed too soon) or already gone
            items[#items + 1] = { text = "Remove: it's not in my bags", fn = function() ns.UnrecordHeld(l) end }
        end
        items[#items + 1] = { text = "Keep it myself", fn = function()
            SetWinner(l, raid, Me(), nil, false)
            l.held = nil
            ns.RefreshHeld()
            if ns.RefreshUI then ns.RefreshUI() end
        end }
    else
        items[#items + 1] = { text = "Not traded yet", fn = function() l.held = "won" ns.RefreshHeld() end }
    end
    Skin.Menu(row, items)
end

local function Row(i)
    if rows[i] then return rows[i] end
    local r = CreateFrame("Button", nil, win.list)
    r:SetHeight(ROW_H)
    r:RegisterForClicks("RightButtonUp")
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    r.bg:SetColorTexture(1, 1, 1, 0.035)
    r.icon = Skin.ItemIcon(r, 20)
    r.icon:SetPoint("LEFT", 8, 0)
    r.name = Skin.Text(r, Skin.FontNormal)
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
    r.name:SetWidth(228)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.boss = Skin.Text(r, Skin.FontSmall)
    r.boss:SetPoint("LEFT", 270, 0)
    r.boss:SetWidth(112)
    r.boss:SetJustifyH("LEFT")
    r.boss:SetWordWrap(false)
    r.trade = Skin.Text(r, Skin.FontSmall)
    r.trade:SetPoint("LEFT", 388, 0)
    r.trade:SetWidth(70)
    r.trade:SetJustifyH("LEFT")
    r.status = Skin.Text(r, Skin.FontSmall)
    r.status:SetPoint("LEFT", 462, 0)
    r.status:SetWidth(180)
    r.status:SetJustifyH("LEFT")
    r.status:SetWordWrap(false)
    r.bank = Skin.Button(r, "Bank", 46, 22, "ghost")
    r.bank:SetPoint("RIGHT", -6, 0)
    r.de = Skin.Button(r, "DE", 36, 22, "ghost")
    r.de:SetPoint("RIGHT", r.bank, "LEFT", -4, 0)
    r.roll = Skin.Button(r, "Roll", 44, 22)
    r.roll:SetPoint("RIGHT", r.de, "LEFT", -4, 0)
    r.undo = Skin.Button(r, "Undo", 50, 22, "ghost")
    r.undo:SetPoint("RIGHT", -6, 0)
    r.roll:SetScript("OnClick", function() if r.entry then StartHeldRoll(r.entry, r.raid) end end)
    r.de:SetScript("OnClick", function() if r.entry then ToDE(r.entry, r.raid) end end)
    Skin.Tooltip(r.de, "Disenchant", "For your disenchanter. Open a trade with them and Baton puts it in. Logged as disenchanted.")
    r.bank:SetScript("OnClick", function() if r.entry then ToBank(r.entry, r.raid) end end)
    Skin.Tooltip(r.bank, "Guild bank", "For your guild banker (BoEs and the like). Open a trade with them and Baton puts it in. Logged as guild bank.")
    r.undo:SetScript("OnClick", function() if r.entry then BackToWaiting(r.entry) end end)
    Skin.Tooltip(r.undo, "Undo", "Put it back on the roll list to roll it again.")
    r:SetScript("OnClick", function(self) RowMenu(self) end)
    r:SetScript("OnEnter", function(self)
        if not self.entry then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        pcall(GameTooltip.SetItemByID, GameTooltip, self.entry.itemID)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Right-click for more: give it to someone, the guild bank, or keep it.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", GameTooltip_Hide)
    rows[i] = r
    return r
end

function ns.RefreshHeld()
    if ns.RefreshRaidBar then ns.RefreshRaidBar() end
    if not win or not win:IsShown() then return end
    local raid = ns.HeldRaid()
    local list = HeldList(raid)
    local counts = { held = 0, won = 0, de = 0, bank = 0, traded = 0 }
    for _, l in ipairs(list) do counts[l.held] = (counts[l.held] or 0) + 1 end
    win.sub:SetText(Skin.MUTED .. (raid and raid.instance or "No raid") .. "  ·  " .. #list .. (#list == 1 and " item" or " items")
        .. (#list > 0 and ("  ·  " .. counts.held .. " to roll, " .. (counts.won + counts.de + counts.bank) .. " to trade, " .. counts.traded .. " done") or "")
        .. "  ·  DE: " .. (ns.Disenchanter and ns.Disenchanter() or "not set") .. "  ·  Bank: " .. (ns.Banker and ns.Banker() or "not set") .. "|r")
    local roll = ns.CurrentRoll and ns.CurrentRoll()
    for i, l in ipairs(list) do
        local r = Row(i)
        r.entry, r.raid = l, raid
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", win.list, "TOPLEFT", 0, -(i - 1) * (ROW_H + 2))
        r:SetPoint("RIGHT", win.list, "RIGHT", 0, 0)
        r.icon:SetItem(l.itemID, l.quality)
        local q = Skin.QUALITY_RGB[l.quality or 4] or { 1, 1, 1 }
        r.name:SetText(("|cff%02x%02x%02x%s|r"):format(math.floor(q[1] * 255), math.floor(q[2] * 255), math.floor(q[3] * 255), l.itemName or "?")
            .. ((l.count or 1) > 1 and (Skin.MUTED .. " ×" .. l.count .. "|r") or ""))
        r.boss:SetText(Skin.MUTED .. (l.boss or "Trash") .. "|r")
        r.trade:SetText((TradeText(l)))
        r.status:SetText(StatusText(l))
        local rolling = l.held == "held" and roll and roll.held and roll.held.entry == l
        r.roll:SetShown(l.held == "held" and not rolling)
        r.de:SetShown(l.held == "held" and not rolling)
        r.bank:SetShown(l.held == "held" and not rolling)
        r.undo:SetShown(TO_TRADE[l.held] or false)
        r:SetAlpha(l.held == "traded" and 0.55 or 1)
        r:Show()
    end
    for i = #list + 1, #rows do rows[i]:Hide() end
    win.list:SetHeight(math.max(1, #list * (ROW_H + 2)))
    win.empty:SetShown(#list == 0)
    win.keep:SetChecked(ns.db.keepLoot and true or false)
    win.next:SetEnabled(counts.held > 0)
    if win.finish then win.finish:SetEnabled(#list > 0) end
end

local function Create()
    win = Skin.Window("BatonHeld", W, H, "Held loot")
    -- Escape closes it (Skin.Window puts it on the Escape list)
    win:Hide()
    win:SetFrameStrata("HIGH")
    local p = ns.db.heldPos
    win:ClearAllPoints()
    if p and p[1] then win:SetPoint(p[1], UIParent, p[1], p[2], p[3]) else win:SetPoint("CENTER", 0, 60) end
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, _, x, y = self:GetPoint()
        ns.db.heldPos = { point, x, y }
    end)
    win.sub = Skin.Text(win, Skin.FontSmall)
    win.sub:SetPoint("LEFT", win.title, "RIGHT", 12, -1)
    -- column heads
    local function Head(text, x)
        local h = Skin.Label(win, text)
        h:SetPoint("TOPLEFT", 16 + x, -58)
        return h
    end
    Head("Item", 8) Head("Boss", 270) Head("Trade", 388) Head("Status", 462)
    local scroll = Skin.Scroll(win)
    scroll:SetPoint("TOPLEFT", 16, -76)
    scroll:SetPoint("BOTTOMRIGHT", -36, 60)
    win.list = CreateFrame("Frame", nil, scroll)
    win.list:SetSize(W - 52, 1)
    scroll:SetScrollChild(win.list)
    win.empty = Skin.Text(win, Skin.FontSmall)
    win.empty:SetPoint("TOPLEFT", scroll, "TOPLEFT", 8, -8)
    win.empty:SetWidth(W - 80)
    win.empty:SetJustifyH("LEFT")
    win.empty:SetText(Skin.MUTED .. "Nothing held yet. Turn on Hold loot below: as master looter, boss loot then goes into your bags and is listed here, ready to roll after the last boss.|r")
    -- footer
    win.keep = Skin.Toggle(win, function(on)
        ns.SetHoldLoot(on)
    end)
    win.keep:SetPoint("BOTTOMLEFT", 16, 20)
    local kl = Skin.Text(win, Skin.FontSmall)
    kl:SetPoint("LEFT", win.keep, "RIGHT", 8, 0)
    kl:SetText("Hold loot")
    win.next = Skin.Button(win, "Roll next", 100, 28, "primary")
    win.next:SetPoint("BOTTOMRIGHT", -16, 16)
    win.next:SetScript("OnClick", ns.RollNextHeld)
    Skin.Tooltip(win.next, "Roll next", "Starts the roll-off for the next item on the list, oldest first.")
    win.post = Skin.Button(win, "Post list to raid", 124, 28)
    win.post:SetPoint("RIGHT", win.next, "LEFT", -8, 0)
    win.post:SetScript("OnClick", ns.PostHeldList)
    Skin.Tooltip(win.post, "Post list to raid", "Posts every item still to roll in raid chat, so people know what's coming.")
    win.finish = Skin.Button(win, "End raid", 86, 28, "ghost")
    win.finish:SetPoint("RIGHT", win.post, "LEFT", -8, 0)
    win.finish:SetScript("OnClick", function()
        local raid = ns.HeldRaid()
        StaticPopup_Show("BATON_END_HELD", raid and raid.instance or "this raid")
    end)
    Skin.Tooltip(win.finish, "End raid", "Done handing out? Clears Held loot for the next raid. Everything stays in the loot log.")
    local hint = Skin.Text(win, Skin.FontLabel)
    hint:SetPoint("BOTTOMRIGHT", -16, 48)
    hint:SetText("Open a trade with a winner and Baton puts their items in.")
    win:SetScript("OnShow", ns.RefreshHeld)
    local t = 0
    win:SetScript("OnUpdate", function(_, dt)
        t = t + dt
        if t < 1 then return end
        t = 0
        ns.RefreshHeld()
    end)
end

function ns.ToggleHeld()
    if not win then Create() end
    if win:IsShown() then win:Hide() else win:Show() end
end

function ns.ShowHeld()
    if not win then Create() end
    win:Show()
    ns.RefreshHeld()
end

------------------------------------------------------------------------
-- Trading: fill the trade window, mark what was handed over
------------------------------------------------------------------------
local partner, lastTrade

local function ToTrade(name)
    local out = {}
    for _, raid in pairs(ns.db.raids or {}) do
        for _, l in ipairs(raid.loot or {}) do
            if TO_TRADE[l.held] and SameName(l.player, name) then out[#out + 1] = l end
        end
    end
    table.sort(out, function(a, b) return (a.time or 0) < (b.time or 0) end)
    return out
end

-- The first trade slot that's empty and that Baton hasn't just filled (the
-- trade window can take a moment to show an item that went in)
local filled = {}
local function EmptyTradeSlot()
    for i = 1, 6 do
        local link = GetTradePlayerItemLink and ns.SafeCall(GetTradePlayerItemLink, i)
        if not link and not filled[i] then return i end
    end
end

local function FillTrade()
    local B = C_Container
    if not partner or InCombatLockdown() or not B then return end
    local list = ToTrade(partner)
    if #list == 0 then return end
    local used, placed = {}, {}
    local blocked = false
    local function Next(k)
        local l = list[k]
        if not l or #placed >= 6 or blocked then
            if blocked and #placed == 0 then
                local names = {}
                for n = 1, math.min(6, #list) do names[#names + 1] = LinkFor(list[n]) end
                print(ns.CHAT .. "for " .. partner .. ": " .. table.concat(names, ", ") .. ". The game didn't let Baton put them in, so add them yourself.")
                return
            end
            if #placed > 0 then
                print(ns.CHAT .. "put " .. #placed .. (#placed == 1 and " item" or " items") .. " in the trade for "
                    .. partner .. ": " .. table.concat(placed, ", ") .. ". Check it and click Trade.")
            end
            if #list > 6 then print(ns.CHAT .. (#list - 6) .. " more for " .. partner .. " after this trade (6 per trade).") end
            return
        end
        local slot = EmptyTradeSlot()
        if not slot then return Next(#list + 1) end
        -- copies that can still be traded first; never one that's soulbound for good
        local slots = {}
        for _, s in ipairs(BagSlots(l.itemID)) do
            local v = SlotTrade(s.bag, s.slot)
            if v ~= "expired" then
                s.order = type(v) == "number" and v or 1e9
                slots[#slots + 1] = s
            end
        end
        table.sort(slots, function(a, b) return a.order < b.order end)
        for _, s in ipairs(slots) do
            local key = s.bag .. ":" .. s.slot
            local info = B.GetContainerItemInfo and ns.SafeCall(B.GetContainerItemInfo, s.bag, s.slot)
            if not used[key] and not (type(info) == "table" and info.isLocked) then
                used[key] = true
                ClearCursor()
                pcall(B.PickupContainerItem, s.bag, s.slot)
                pcall(ClickTradeButton, slot)
                -- went in: the cursor is empty again. Still holding it: the game said no.
                local stuck = CursorHasItem and CursorHasItem()
                ClearCursor()
                if stuck then blocked = true else placed[#placed + 1] = LinkFor(l) filled[slot] = true end
                break
            end
        end
        C_Timer.After(0.25, function() if partner then Next(k + 1) end end)
    end
    Next(1)
end

local function SnapshotTrade()
    local ids = {}
    for i = 1, 6 do
        local link = GetTradePlayerItemLink and ns.SafeCall(GetTradePlayerItemLink, i)
        local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
        if id then ids[#ids + 1] = id end
    end
    -- How many of each you have now (items in the trade are still in your bags)
    local before = {}
    for _, id in ipairs(ids) do before[id] = before[id] or BagCount(id) end
    lastTrade = { partner = partner, ids = ids, before = before }
end

-- The trade went through: mark what we gave. onlyGone: we didn't see the
-- "Trade complete" message, so count only items that left your bags.
local function TradeDone(onlyGone)
    if not lastTrade or not lastTrade.partner then return end
    local name = lastTrade.partner
    local done = {}
    local gone = {}
    if onlyGone then
        for id, n in pairs(lastTrade.before or {}) do
            local now = BagCount(id)
            if n and now and now < n then gone[id] = n - now end
        end
        if not next(gone) then lastTrade = nil return end -- cancelled, or the game won't say
    end
    for _, id in ipairs(lastTrade.ids) do
      if not onlyGone or (gone[id] or 0) > 0 then
        if onlyGone then gone[id] = gone[id] - 1 end
        local found
        -- Only items meant for this player: an ordinary trade of the same item
        -- (your own copy, say) never touches the held list.
        for _, raid in pairs(ns.db.raids or {}) do
            for _, l in ipairs(raid.loot or {}) do
                if not found and l.itemID == id and TO_TRADE[l.held] and SameName(l.player, name) then found = { l, raid } end
            end
        end
        if found then
            local l = found[1]
            l.held, l.tradedAt, l.awaitingLoot = "traded", time(), nil
            done[#done + 1] = LinkFor(l)
        end
      end
    end
    lastTrade = nil
    if #done > 0 then
        print(ns.CHAT .. "traded to " .. name .. ": " .. table.concat(done, ", ") .. ".")
        if ns.RefreshUI then ns.RefreshUI() end
    end
    ns.RefreshHeld()
end
ns._HeldTradeDone = TradeDone

-- Twenty minutes left on anything: say so once
local warned = {}
local function CheckTimers()
    local raid = ns.HeldRaid()
    for _, l in ipairs(HeldList(raid)) do
        if l.held ~= "traded" and not warned[l] then
            local left = TradeLeft(l.itemID)
            if type(left) == "number" and left < 20 * 60 then
                warned[l] = true
                print(ns.CHAT .. Skin.WARN .. LinkFor(l) .. " can only be traded for " .. math.floor(left / 60) .. " more minutes.|r")
            elseif left == "expired" then
                warned[l] = true
                print(ns.CHAT .. Skin.BAD .. LinkFor(l) .. " can't be traded any more: its trade time ran out.|r")
            end
        end
    end
end

if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(60, function() if ns.db and ns.HeldCount and ns.HeldCount() > 0 then pcall(CheckTimers) end end)
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "TRADE_SHOW", "TRADE_CLOSED", "TRADE_ACCEPT_UPDATE", "TRADE_PLAYER_ITEM_CHANGED", "UI_INFO_MESSAGE", "BAG_UPDATE_DELAYED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
local timerAt = 0
local function OnHeldEvent(_, event, a1, a2)
    if event == "TRADE_SHOW" then
        local n = ns.SafeCall(UnitName, "NPC")
        if (type(n) ~= "string" or ns.IsSecret(n)) and TradeFrameRecipientNameText then n = TradeFrameRecipientNameText:GetText() end
        partner = type(n) == "string" and not ns.IsSecret(n) and n ~= "" and n or nil
        lastTrade = nil
        for k in pairs(filled) do filled[k] = nil end
        if partner then C_Timer.After(0.3, FillTrade) end
    elseif event == "TRADE_PLAYER_ITEM_CHANGED" or event == "TRADE_ACCEPT_UPDATE" then
        if partner then SnapshotTrade() end
    elseif event == "TRADE_CLOSED" then
        partner = nil
        -- If "Trade complete" never shows (it can be hidden in instances),
        -- check the bags a moment later: what left them was traded
        local snap = lastTrade
        if snap then C_Timer.After(1.5, function() if lastTrade == snap then TradeDone(true) end end) end
        for k in pairs(filled) do filled[k] = nil end
    elseif event == "UI_INFO_MESSAGE" then
        local msg = type(a2) == "string" and a2 or a1
        if type(msg) == "string" and not ns.IsSecret(msg) and (msg == ERR_TRADE_COMPLETE or msg == "Trade complete.") then
            TradeDone()
        end
    elseif event == "BAG_UPDATE_DELAYED" then
        for k in pairs(tradeCache) do tradeCache[k] = nil end
        if GetTime() - timerAt > 60 then
            timerAt = GetTime()
            pcall(CheckTimers)
        end
        if win and win:IsShown() then ns.RefreshHeld() end
    end
end
ev:SetScript("OnEvent", OnHeldEvent)
function ns.TestHeldEvent(event, ...) OnHeldEvent(nil, event, ...) end
