-- Baton: shared helpers (secret values, names, classes, the group).

local _, ns = ...

ns.CHAT = "|cffd9a94bBaton|r: "

function ns.IsSecret(v)
    return issecretvalue and issecretvalue(v) or false
end

-- pcall that passes back every value (GetRaidRosterInfo returns 12)
local function Pass(ok, ...)
    if ok then return ... end
end

function ns.SafeCall(fn, ...)
    if not fn then return nil end
    return Pass(pcall(fn, ...))
end

local IsSecret, SafeCall = ns.IsSecret, ns.SafeCall

------------------------------------------------------------------------
-- Names. Forever characters have a two-part name ("First Surname") and no
-- realm. Unit APIs often give only the first name, so matching works on the
-- full name when we have it, and on the first name otherwise.
------------------------------------------------------------------------
function ns.Trim(s)
    local out = (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
    return out
end

function ns.NameKey(name)
    if not name or IsSecret(name) then return nil end
    name = name:gsub("%-[^%s]+$", "") -- strip a "-Realm" suffix if one is there
    local key = ns.Trim(name):lower():gsub("%s+", " ")
    return key
end

function ns.FirstName(name)
    local key = ns.NameKey(name)
    return key and key:match("^(%S+)")
end

------------------------------------------------------------------------
-- Classes
------------------------------------------------------------------------
ns.CLASSES = {
    WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue",
    PRIEST = "Priest", SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid",
}

function ns.ClassHex(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    return c and c:GenerateHexColor() or "ffcccccc"
end

function ns.ColorName(name, class)
    return string.format("|c%s%s|r", ns.ClassHex(class), name)
end

------------------------------------------------------------------------
-- The group: list of { name, first, key, class, online, unit }
------------------------------------------------------------------------
function ns.ReadGroup()
    local members = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            local name, _, _, _, _, class, _, online = SafeCall(GetRaidRosterInfo, i)
            if name and not IsSecret(name) then
                members[#members + 1] = {
                    name = name:gsub("%-[^%s]+$", ""), key = ns.NameKey(name), first = ns.FirstName(name),
                    class = (not IsSecret(class)) and class or nil, online = online, unit = "raid" .. i,
                }
            end
        end
    elseif IsInGroup() then
        for _, unit in ipairs({ "player", "party1", "party2", "party3", "party4" }) do
            if UnitExists(unit) then
                local name = GetUnitName(unit, true)
                local _, class = UnitClass(unit)
                if name and not IsSecret(name) then
                    members[#members + 1] = {
                        name = name, key = ns.NameKey(name), first = ns.FirstName(name),
                        class = (not IsSecret(class)) and class or nil, online = true, unit = unit,
                    }
                end
            end
        end
    end
    return members
end
