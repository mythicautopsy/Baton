-- Baton: the loot log.
--
-- A raid night is recorded while you're in a raid group inside a raid
-- instance: one record per day and raid. It holds
--   * boss kills (ENCOUNTER_END with success), so loot can be grouped by boss
--   * the players seen (name and class, for colours and name matching)
--   * every drop from green up, from "X receives loot: [item]", plus how it
--     was won (roll-off, +1, given, disenchanted, group loot rolls)
-- and exports to Discord (grouped by boss, Wowhead links) or as data.

local _, ns = ...
local IsSecret, SafeCall = ns.IsSecret, ns.SafeCall

------------------------------------------------------------------------
-- Session
------------------------------------------------------------------------
local function Today()
    return date("%Y-%m-%d")
end

local function InRaidInstance()
    local inInstance, kind = IsInInstance()
    return inInstance and kind == "raid" and IsInRaid()
end

function ns.CurrentRaid()
    return ns.currentRaidId and ns.db.raids[ns.currentRaidId]
end

local function PlayerEntry(raid, name, class)
    local key = ns.NameKey(name)
    if not key then return nil end
    local pl = raid.players[key]
    if not pl then
        pl = { name = name, class = class }
        raid.players[key] = pl
    end
    if class and not pl.class then pl.class = class end
    return pl
end

-- Find a raid record's player by full or first name (loot messages and the
-- raid roster can use first names only on Forever)
function ns.RaidPlayerFor(raid, name)
    local key = ns.NameKey(name)
    if not key or not raid.players then return nil end
    if raid.players[key] then return raid.players[key] end
    local squashed = key:gsub("%s", "")
    local first = ns.FirstName(name)
    local match, count = nil, 0
    for k, pl in pairs(raid.players) do
        if k:gsub("%s", "") == squashed then return pl end
        if ns.FirstName(k) == first then match, count = pl, count + 1 end
    end
    if count == 1 then return match end
end

-- Remember everyone in the raid (name and class)
function ns.MarkSeen(raid)
    raid = raid or ns.CurrentRaid()
    if not raid then return end
    for _, m in ipairs(ns.ReadGroup()) do
        local pl = ns.RaidPlayerFor(raid, m.name) or PlayerEntry(raid, m.name, m.class)
        if pl then
            -- Seen with a first name only before: store the full character name
            if not pl.name:find("%s") and m.name:find("%s") then pl.name = m.name end
            pl.class = pl.class or m.class
        end
    end
end

function ns.StartRaid()
    if not InRaidInstance() or ns.db.trackLoot == false then return end
    local name, _, _, difficultyName, _, _, _, instanceID = GetInstanceInfo()
    if IsSecret(name) then name = "Raid" end
    local id = string.format("%s-%s", Today(), tostring(instanceID or 0))
    local raid = ns.db.raids[id]
    if not raid then
        -- Past midnight (or back after a disconnect): carry on with the same
        -- instance's night if it started in the last 8 hours, rather than a new one
        local now, best = time(), nil
        for _, r in pairs(ns.db.raids) do
            if not r.test and r.instanceID == instanceID and r.started and now - r.started < 8 * 3600
                and (not best or r.started > best.started) then best = r end
        end
        if best then id, raid = best.id, best end
    end
    if not raid then
        raid = {
            id = id, date = Today(), started = time(), instance = name or "Raid",
            instanceID = instanceID, difficulty = difficultyName,
            players = {}, bosses = {}, loot = {},
        }
        ns.db.raids[id] = raid
        print(string.format("%srecording loot for %s.", ns.CHAT, raid.instance))
    end
    if ns.db.enchanter and not raid.enchanter then raid.enchanter = ns.db.enchanter end
    ns.currentRaidId = id
    ns.MarkSeen(raid)
end

function ns.StopRaid()
    local raid = ns.CurrentRaid()
    if raid then raid.ended = time() end
    ns.currentRaidId = nil
end

------------------------------------------------------------------------
-- Boss kills (to group the loot)
------------------------------------------------------------------------
function ns.OnEncounterEnd(encounterID, encounterName, _, _, success)
    local raid = ns.CurrentRaid()
    if not raid then return end
    if IsSecret(success) or success ~= 1 then return end
    if IsSecret(encounterName) or not encounterName then encounterName = "Boss " .. (#raid.bosses + 1) end
    if IsSecret(encounterID) then encounterID = nil end
    for _, b in ipairs(raid.bosses) do
        if encounterID and b.encounterID == encounterID then return end
    end
    raid.bosses[#raid.bosses + 1] = { name = encounterName, encounterID = encounterID, time = time() }
    ns.MarkSeen(raid)
end

------------------------------------------------------------------------
-- Loot from chat
------------------------------------------------------------------------
local function ToPattern(fmt)
    if not fmt then return nil end
    local p = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("%%%%s", "(.+)"):gsub("%%%%d", "(%%d+)")
    return "^" .. p .. "$"
end

-- Only real loot ("receives loot"), not "receives item" (crafted, bought, quest rewards)
local OTHER_PATTERNS, SELF_PATTERNS
local function BuildLootPatterns()
    OTHER_PATTERNS = {}
    for _, g in ipairs({ "LOOT_ITEM_MULTIPLE", "LOOT_ITEM" }) do
        local p = ToPattern(_G[g])
        if p then OTHER_PATTERNS[#OTHER_PATTERNS + 1] = p end
    end
    OTHER_PATTERNS[#OTHER_PATTERNS + 1] = "^(.+) receives loot: (.+)x(%d+)%.$"
    OTHER_PATTERNS[#OTHER_PATTERNS + 1] = "^(.+) receives loot: (.+)%.$"
    SELF_PATTERNS = {}
    for _, g in ipairs({ "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_SELF" }) do
        local p = ToPattern(_G[g])
        if p then SELF_PATTERNS[#SELF_PATTERNS + 1] = p end
    end
    SELF_PATTERNS[#SELF_PATTERNS + 1] = "^You receive loot: (.+)x(%d+)%.$"
    SELF_PATTERNS[#SELF_PATTERNS + 1] = "^You receive loot: (.+)%.$"
end

local QUALITY_BY_COLOR = { a335ee = 4, ff8000 = 5, e6cc80 = 6, ["0070dd"] = 3, ["1eff00"] = 2 }

function ns.ItemQualityFromLink(link, itemID)
    local q = C_Item and C_Item.GetItemQualityByID and SafeCall(C_Item.GetItemQualityByID, itemID)
    if q and not IsSecret(q) then return q end
    local iq = link:match("|cnIQ(%d+):") -- newer clients: |cnIQ4:|Hitem...
    if iq then return tonumber(iq) end
    local color = link:match("|c%x%x(%x%x%x%x%x%x)")
    return color and QUALITY_BY_COLOR[color:lower()]
end

-- Loot within 5 minutes of a kill counts as that boss's loot; anything else is trash
local BOSS_WINDOW = 300

function ns.OnLootMessage(msg)
    local raid = ns.CurrentRaid()
    if not raid or not msg or IsSecret(msg) then return end
    if not OTHER_PATTERNS then BuildLootPatterns() end
    local who, link, count
    for _, p in ipairs(SELF_PATTERNS) do
        link, count = msg:match(p)
        if link then who = UnitName("player") break end
    end
    if not who then
        for _, p in ipairs(OTHER_PATTERNS) do
            who, link, count = msg:match(p)
            if who then break end
        end
    end
    if not who or not link then return end
    local itemID = tonumber(link:match("item:(%d+)"))
    if not itemID then return end
    -- Already awarded (roll-off, Give or DE) before it was looted: don't log it twice
    if ns.TakeAwardedDrop and ns.TakeAwardedDrop(raid, itemID, who) then
        if ns.RefreshUI then ns.RefreshUI() end
        return
    end
    local quality = ns.ItemQualityFromLink(link, itemID)
    if not quality or quality < (ns.db.lootMinQuality or 2) then return end
    local itemName = link:match("%[(.-)%]") or ("item " .. itemID)
    local pl = ns.RaidPlayerFor(raid, who)
    local now = time()
    local boss = raid.bosses[#raid.bosses]
    if boss and now - (boss.time or 0) > BOSS_WINDOW then boss = nil end
    local entry = {
        player = pl and pl.name or who, itemID = itemID, itemName = itemName, quality = quality,
        count = tonumber(count) or 1, boss = boss and boss.name or nil, time = now,
    }
    raid.loot[#raid.loot + 1] = entry
    if ns.AttachRollTo then ns.AttachRollTo(entry) end
    if ns.MarkDisenchantGive then ns.MarkDisenchantGive(raid, entry) end
    if ns.RefreshUI then ns.RefreshUI() end
end

------------------------------------------------------------------------
-- Lists
------------------------------------------------------------------------
-- Raid nights, newest first
function ns.RaidList()
    local list = {}
    for _, raid in pairs(ns.db.raids) do list[#list + 1] = raid end
    table.sort(list, function(a, b) return (a.started or 0) > (b.started or 0) end)
    return list
end

-- Items won per player across every raid (tests left out):
-- { name, class, epics, ms, os, de, nights }
function ns.PlayerSummary()
    local byKey = {}
    for _, raid in pairs(ns.db.raids) do
        if not raid.test then
            local seen = {}
            for _, l in ipairs(raid.loot) do
                local key = not l.allPassed and ns.NameKey(l.player)
                if key then
                    local pl = ns.RaidPlayerFor(raid, l.player)
                    local s = byKey[key] or { name = l.player, epics = 0, ms = 0, os = 0, de = 0, nights = 0 }
                    s.class = s.class or (pl and pl.class)
                    if l.rollType == "DE" or l.rollType == "BANK" then
                        if l.rollType == "DE" then s.de = s.de + 1 end
                    else
                        if (l.quality or 4) >= 4 then s.epics = s.epics + 1 end
                        if l.awarded and l.rollType == "MS" then s.ms = s.ms + 1 end
                        if l.awarded and l.rollType == "OS" then s.os = s.os + 1 end
                    end
                    if not seen[key] then seen[key] = true s.nights = s.nights + 1 end
                    byKey[key] = s
                end
            end
        end
    end
    local out = {}
    for _, s in pairs(byKey) do out[#out + 1] = s end
    table.sort(out, function(a, b)
        if a.epics ~= b.epics then return a.epics > b.epics end
        return a.name < b.name
    end)
    return out
end

------------------------------------------------------------------------
-- Players: attendance and loot across raid nights (tests left out).
-- instance: only nights in that raid (nil = all). Returns the list, and the
-- raids that were counted: { name, class, key, attended, items, epics, ms,
-- os, de, plus, since (raids attended since the last item; nil = never),
-- lastSeen, perInstance = { [instance] = attended } }
------------------------------------------------------------------------
local function Nights(instance)
    local list = {}
    for _, raid in pairs(ns.db.raids) do
        if not raid.test and (not instance or raid.instance == instance) then list[#list + 1] = raid end
    end
    table.sort(list, function(a, b) return (a.started or 0) < (b.started or 0) end)
    return list
end

-- The roster key for whoever is named in a loot line
local function KeyFor(raid, name)
    local pl = ns.RaidPlayerFor(raid, name)
    return ns.NameKey(pl and pl.name or name), pl
end

function ns.PlayerStats(instance)
    local nights = Nights(instance)
    local byKey = {}
    local function Get(key, name, class)
        local s = byKey[key]
        if not s then
            s = { key = key, name = name, attended = 0, items = 0, epics = 0, ms = 0, os = 0, de = 0, plus = 0,
                perInstance = {}, raids = {} }
            byKey[key] = s
        end
        if class and not s.class then s.class = class end
        return s
    end
    for n, raid in ipairs(nights) do
        for key, pl in pairs(raid.players or {}) do
            local s = Get(key, pl.name, pl.class)
            s.attended = s.attended + 1
            s.raids[#s.raids + 1] = n
            s.lastSeen = raid.started
            s.perInstance[raid.instance] = (s.perInstance[raid.instance] or 0) + 1
        end
        for _, l in ipairs(raid.loot or {}) do
            if not l.allPassed and l.player and l.held ~= "held" then
                local key, pl = KeyFor(raid, l.player)
                if key then
                    local s = Get(key, pl and pl.name or l.player, pl and pl.class)
                    if l.rollType == "DE" then
                        s.de = s.de + 1
                    elseif l.rollType == "BANK" then
                        s.bank = (s.bank or 0) + 1 -- the banker's, not theirs
                    else
                        s.items = s.items + 1
                        if (l.quality or 4) >= 4 then s.epics = s.epics + 1 end
                        if l.rollType == "MS" then s.ms = s.ms + 1 elseif l.rollType == "OS" then s.os = s.os + 1 end
                        if ns.CountsPlusOne and ns.CountsPlusOne(l) then s.plus = s.plus + 1 end
                        s.lastItemNight = n
                    end
                end
            end
        end
    end
    local out = {}
    for _, s in pairs(byKey) do
        if s.attended > 0 or s.items > 0 then
            if s.lastItemNight then
                s.since = 0
                for _, n in ipairs(s.raids) do if n > s.lastItemNight then s.since = s.since + 1 end end
            end
            out[#out + 1] = s
        end
    end
    return out, nights
end

-- The raids recorded, by name, with how many nights each
function ns.RaidInstances()
    local counts, order = {}, {}
    for _, raid in ipairs(Nights()) do
        if raid.instance then
            if not counts[raid.instance] then order[#order + 1] = raid.instance end
            counts[raid.instance] = (counts[raid.instance] or 0) + 1
        end
    end
    return order, counts
end

-- One player's loot and lost rolls, newest first
function ns.PlayerHistory(key, instance)
    local items, lost = {}, {}
    local nights = Nights(instance)
    for i = #nights, 1, -1 do
        local raid = nights[i]
        for _, l in ipairs(raid.loot or {}) do
            if not l.allPassed and l.player and l.held ~= "held" and KeyFor(raid, l.player) == key then
                items[#items + 1] = { entry = l, raid = raid }
            elseif l.rolls then
                for _, r in ipairs(l.rolls) do
                    if r.player and r.choice ~= "Pass" and r.roll and KeyFor(raid, r.player) == key then
                        lost[#lost + 1] = { entry = l, raid = raid, roll = r }
                        break
                    end
                end
            end
        end
    end
    return items, lost
end

------------------------------------------------------------------------
-- Data export (one raid). Semicolon-separated, because "|" has a special
-- meaning in WoW text boxes.
------------------------------------------------------------------------
local function Clean(s)
    return (tostring(s or ""):gsub("[;\n\r|]", " "))
end

function ns.ExportRaid(raid)
    local lines = {}
    local function add(...)
        local parts = { ... }
        for i, v in ipairs(parts) do parts[i] = Clean(v) end
        lines[#lines + 1] = table.concat(parts, ";")
    end
    add("BATON", 1, raid.id, raid.date, raid.instance, raid.started or 0, raid.ended or "")
    for i, b in ipairs(raid.bosses) do add("BOSS", i, b.name, b.time) end
    for _, l in ipairs(raid.loot) do
        add("L", l.allPassed and "" or l.player, l.itemID, l.itemName, l.boss or "", l.time,
            ns.LootTags and ns.LootTags(l) or "", l.quality or 4, l.count or 1,
            ns.WinRollText and ns.WinRollText(l) or "")
    end
    add("END", raid.id)
    return table.concat(lines, "\n")
end

------------------------------------------------------------------------
-- Loot log for Discord: grouped by boss (then trash), a coloured marker per
-- quality, clickable Wowhead links, who got it and how.
-- Returns a list of messages, each under Discord's 2,000-character limit.
------------------------------------------------------------------------
local QUALITY_MARK = { [2] = "🟢", [3] = "🔵", [4] = "🟣", [5] = "🟠", [6] = "🟡" }

-- The <> around the address stops Discord adding a preview card per item
local WOWHEAD = "https://www.wowhead.com/forever/item="
local function ItemLink(l)
    local name = (l.itemName or "item"):gsub("[%[%]]", "")
    if not l.itemID then return name end
    return string.format("[%s](<%s%d>)", name, WOWHEAD, l.itemID)
end

-- kind: "BANK" or "DE" to post just the guild bank deposits or disenchants
function ns.DiscordLootLog(raid, minQuality, kind)
    minQuality = minQuality or 2
    local header = string.format("## %s%s · %s", kind == "BANK" and "Guild bank deposits · " or (kind == "DE" and "Disenchanted · " or ""),
        raid.instance, date("%a %d %b %Y", raid.started or time()))

    local groups, order = {}, {}
    for _, b in ipairs(raid.bosses) do
        groups[b.name] = { title = b.name, time = b.time, items = {} }
        order[#order + 1] = b.name
    end
    local trash = { title = "Trash", items = {} }
    local de = { title = "Disenchanted", items = {} }
    local bank = { title = "Guild bank", items = {} }
    local counts = {}
    for _, l in ipairs(raid.loot) do
        if (l.quality or 4) >= minQuality and (not kind or l.rollType == kind) then
            local g = (l.rollType == "DE" and de) or (l.rollType == "BANK" and bank) or (l.boss and groups[l.boss]) or trash
            g.items[#g.items + 1] = l
            counts[l.quality or 4] = (counts[l.quality or 4] or 0) + 1
        end
    end
    order[#order + 1] = "__trash"
    groups.__trash = trash
    order[#order + 1] = "__bank"
    groups.__bank = bank
    order[#order + 1] = "__de"
    groups.__de = de

    local lines = { header }
    local summary = {}
    for q = 6, 2, -1 do
        if counts[q] then summary[#summary + 1] = QUALITY_MARK[q] .. " " .. counts[q] end
    end
    lines[#lines + 1] = (#summary > 0 and table.concat(summary, "   ") or "No loot recorded") ..
        string.format("   ·   %d boss%s killed", #raid.bosses, #raid.bosses == 1 and "" or "es")

    for _, key in ipairs(order) do
        local g = groups[key]
        if #g.items > 0 then
            lines[#lines + 1] = ""
            lines[#lines + 1] = "**" .. g.title .. "**" .. (g.time and (" · " .. date("%H:%M", g.time)) or "")
            table.sort(g.items, function(a, b)
                if (a.quality or 0) ~= (b.quality or 0) then return (a.quality or 0) > (b.quality or 0) end
                return (a.time or 0) < (b.time or 0)
            end)
            for _, l in ipairs(g.items) do
                local win = ns.WinRollText and ns.WinRollText(l)
                local tags = ns.LootTags and ns.LootTags(l, win ~= nil) or ""
                local mark = QUALITY_MARK[l.quality or 4] or "▫️"
                local item = ItemLink(l)
                if l.rollType == "DE" then
                    lines[#lines + 1] = string.format("%s %s → by **%s** · %s", mark, item, l.player or "?", l.boss or "Trash")
                elseif l.rollType == "BANK" then
                    lines[#lines + 1] = string.format("%s %s → to **%s** · %s", mark, item, l.player or "?", l.boss or "Trash")
                elseif l.allPassed then
                    lines[#lines + 1] = string.format("%s %s → *everyone passed*", mark, item)
                elseif l.held == "held" then
                    lines[#lines + 1] = string.format("%s %s → *held, not rolled yet*", mark, item)
                else
                    lines[#lines + 1] = string.format("%s %s%s → **%s**%s%s", mark, item,
                        (l.count or 1) > 1 and (" ×" .. l.count) or "",
                        l.player, win and (" (" .. win .. ")") or "", tags ~= "" and ("  `" .. tags .. "`") or "")
                end
            end
        end
    end

    -- Split into messages of at most 1,900 characters
    local messages, current = {}, ""
    for _, line in ipairs(lines) do
        if #current + #line + 1 > 1900 then
            messages[#messages + 1] = current
            current = ""
        end
        current = current == "" and line or (current .. "\n" .. line)
    end
    if current ~= "" then messages[#messages + 1] = current end
    return messages
end
