-- Baton: group loot rolls (Need / Greed / Disenchant / Transmog / Pass).
--
-- WoW reports every roll in the loot chat (CHAT_MSG_LOOT). Messages come in
-- this order:
--   "Molly Mini has selected Need for: [Crown]"
--   "Need Roll - 87 for [Crown] by Molly Mini"
--   "Molly Mini won: [Crown]"            (or "Everyone passed on: [Crown]")
--   "Molly Mini receives loot: [Crown]."
-- Baton collects the choices and numbers per item, and when the roll ends it
-- attaches them to that item's loot entry: entry.rolls (everyone, best first)
-- and entry.winRoll ({ choice, roll }) for the winner.

local _, ns = ...

------------------------------------------------------------------------
-- Turn a Blizzard format string into a pattern, remembering which capture is
-- which (handles "%s", "%d" and positional "%1$s").
------------------------------------------------------------------------
local function Deformat(fmt)
    if type(fmt) ~= "string" then return nil end
    local order, pattern, i, n = {}, "", 1, #fmt
    local auto = 0
    while i <= n do
        local c = fmt:sub(i, i)
        if c == "%" then
            local pos, kind, len = fmt:match("^%%(%d)%$([sd])()", i)
            if pos then
                len = len - i
            else
                kind = fmt:match("^%%([sd])", i)
                if kind then len = 2 end
            end
            if kind then
                auto = auto + 1
                order[#order + 1] = { kind = kind, pos = tonumber(pos) or auto }
                pattern = pattern .. (kind == "d" and "(%d+)" or "(.+)")
                i = i + len
            else
                pattern = pattern .. "%%"
                i = i + 1
            end
        elseif c:match("[%(%)%.%+%-%*%?%[%]%^%$]") then
            pattern = pattern .. "%" .. c
            i = i + 1
        else
            pattern = pattern .. c
            i = i + 1
        end
    end
    return "^" .. pattern .. "$", order
end

-- Message kinds
local CHOICE, ROLLED, WON, ALLPASSED = 1, 2, 3, 4
local PATTERNS

local function Add(globalName, kind, choice, self)
    local pattern, order = Deformat(_G[globalName])
    if pattern then
        PATTERNS[#PATTERNS + 1] = { pattern = pattern, order = order, kind = kind, choice = choice, self = self }
    end
end

local function Build()
    PATTERNS = {}
    -- Results first: they're the most specific
    Add("LOOT_ROLL_ROLLED_NEED", ROLLED, "Need")
    Add("LOOT_ROLL_ROLLED_GREED", ROLLED, "Greed")
    Add("LOOT_ROLL_ROLLED_DE", ROLLED, "Disenchant")
    Add("LOOT_ROLL_ROLLED_TRANSMOG", ROLLED, "Transmog")
    Add("LOOT_ROLL_YOU_WON", WON, nil, true)
    Add("LOOT_ROLL_WON", WON)
    Add("LOOT_ROLL_ALL_PASSED", ALLPASSED)
    Add("LOOT_ROLL_NEED_SELF", CHOICE, "Need", true)
    Add("LOOT_ROLL_GREED_SELF", CHOICE, "Greed", true)
    Add("LOOT_ROLL_DISENCHANT_SELF", CHOICE, "Disenchant", true)
    Add("LOOT_ROLL_TRANSMOG_SELF", CHOICE, "Transmog", true)
    Add("LOOT_ROLL_PASSED_SELF_AUTO", CHOICE, "Pass", true)
    Add("LOOT_ROLL_PASSED_SELF", CHOICE, "Pass", true)
    Add("LOOT_ROLL_NEED", CHOICE, "Need")
    Add("LOOT_ROLL_GREED", CHOICE, "Greed")
    Add("LOOT_ROLL_DISENCHANT", CHOICE, "Disenchant")
    Add("LOOT_ROLL_TRANSMOG", CHOICE, "Transmog")
    Add("LOOT_ROLL_PASSED_AUTO_FEMALE", CHOICE, "Pass")
    Add("LOOT_ROLL_PASSED_AUTO", CHOICE, "Pass")
    Add("LOOT_ROLL_PASSED", CHOICE, "Pass")
    -- English fallbacks, in case a global is missing
    local function F(p, kind, choice, order)
        PATTERNS[#PATTERNS + 1] = { pattern = p, order = order, kind = kind, choice = choice }
    end
    F("^(%a+) Roll %- (%d+) for (.+) by (.+)$", ROLLED, nil, { { kind = "c" }, { kind = "d" }, { kind = "s" }, { kind = "s" } })
    F("^(.+) won: (.+)$", WON, nil, { { kind = "s" }, { kind = "s" } })
    F("^Everyone passed on: (.+)$", ALLPASSED, nil, { { kind = "s" } })
end

-- Parse one message: kind, choice, player, link, roll
local function Parse(msg)
    if not PATTERNS then Build() end
    for _, p in ipairs(PATTERNS) do
        local caps = { msg:match(p.pattern) }
        if #caps > 0 then
            local player, link, roll, choice = nil, nil, nil, p.choice
            for idx, o in ipairs(p.order) do
                local v = caps[idx]
                if o.kind == "d" then
                    roll = tonumber(v)
                elseif o.kind == "c" then
                    choice = v
                elseif v and v:find("|Hitem:", 1, true) then
                    link = v
                else
                    player = v
                end
            end
            if p.self then player = UnitName("player") end
            if link then return p.kind, choice, player, link, roll end
        end
    end
end

------------------------------------------------------------------------
-- Open rolls by item link, and finished rolls waiting for their loot entry
------------------------------------------------------------------------
local open = {}      -- [link] = { itemID, entries = { [nameKey] = { player, choice, roll } }, started }
ns.finishedRolls = {} -- list of { itemID, winner, rolls, winRoll, allPassed, time, link }

local CHOICE_RANK = { Need = 1, Greed = 2, Transmog = 3, Disenchant = 3, Pass = 9 }

local function SortedRolls(rec)
    local list = {}
    for _, e in pairs(rec.entries) do list[#list + 1] = e end
    table.sort(list, function(a, b)
        local ra, rb = CHOICE_RANK[a.choice] or 5, CHOICE_RANK[b.choice] or 5
        if ra ~= rb then return ra < rb end
        if (a.roll or -1) ~= (b.roll or -1) then return (a.roll or -1) > (b.roll or -1) end
        return a.player < b.player
    end)
    return list
end

local function Record(link)
    local rec = open[link]
    if not rec then
        rec = { itemID = tonumber(link:match("item:(%d+)")), entries = {}, started = time(), link = link }
        open[link] = rec
    end
    return rec
end

-- Attach a finished roll to a loot entry
local function Attach(entry, done)
    entry.rolls = done.rolls
    entry.winRoll = done.winRoll
end

local function SameName(a, b)
    if not a or not b then return false end
    local ka, kb = ns.NameKey(a), ns.NameKey(b)
    if ka == kb then return true end
    return ns.FirstName(a) == ns.FirstName(b)
end

-- Called by Attendance when a loot entry is created: attach a matching finished roll
function ns.AttachRollTo(entry)
    for i = #ns.finishedRolls, 1, -1 do
        local done = ns.finishedRolls[i]
        if done.itemID == entry.itemID and SameName(done.winner, entry.player) and math.abs((entry.time or 0) - done.time) <= 300 then
            Attach(entry, done)
            table.remove(ns.finishedRolls, i)
            return true
        end
    end
end

local function Finish(rec, winner, allPassed)
    local raid = ns.CurrentRaid and ns.CurrentRaid()
    local rolls = SortedRolls(rec)
    local winRoll
    for _, e in ipairs(rolls) do
        if winner and SameName(e.player, winner) then winRoll = { choice = e.choice, roll = e.roll } break end
    end
    local done = { itemID = rec.itemID, winner = winner, rolls = rolls, winRoll = winRoll, allPassed = allPassed, time = time(), link = rec.link }
    open[rec.link] = nil
    if not raid then return end

    if allPassed then
        -- Nobody took it: keep a line in the loot log for accountability
        local quality = ns.ItemQualityFromLink and ns.ItemQualityFromLink(rec.link, rec.itemID)
        if quality and quality >= (ns.db.lootMinQuality or 2) then
            local boss = raid.bosses[#raid.bosses]
            if boss and time() - (boss.time or 0) > 300 then boss = nil end
            raid.loot[#raid.loot + 1] = {
                player = "Everyone passed", allPassed = true, itemID = rec.itemID,
                itemName = rec.link:match("%[(.-)%]") or ("item " .. tostring(rec.itemID)),
                quality = quality, count = 1, boss = boss and boss.name or nil, time = time(), rolls = rolls,
            }
        end
        return
    end

    -- The "receives loot" line may already be there: attach now
    for i = #raid.loot, 1, -1 do
        local l = raid.loot[i]
        if l.itemID == rec.itemID and not l.rolls and SameName(l.player, winner) and math.abs(time() - (l.time or 0)) <= 300 then
            Attach(l, done)
            return
        end
    end
    -- Otherwise wait for it
    ns.finishedRolls[#ns.finishedRolls + 1] = done
    while #ns.finishedRolls > 40 do table.remove(ns.finishedRolls, 1) end
end

function ns.OnRollMessage(msg)
    if not msg or ns.IsSecret(msg) then return end
    local kind, choice, player, link, roll = Parse(msg)
    if not kind then return end
    local rec = Record(link)
    if kind == CHOICE and player then
        local key = ns.NameKey(player)
        local e = rec.entries[key] or { player = player }
        e.choice = e.choice or choice
        rec.entries[key] = e
    elseif kind == ROLLED and player then
        local key = ns.NameKey(player)
        local e = rec.entries[key] or { player = player }
        e.choice, e.roll = choice or e.choice, roll
        rec.entries[key] = e
    elseif kind == WON then
        Finish(rec, player, false)
    elseif kind == ALLPASSED then
        Finish(rec, nil, true)
    end
end

-- "Need 87" for display
function ns.WinRollText(l)
    if l.allPassed then return "everyone passed" end
    local w = l.winRoll
    if not w then return nil end
    if w.roll then return (w.choice or "Roll") .. " " .. w.roll end
    return w.choice
end
