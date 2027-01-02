-- Baton: loot card. One raid night drawn as a clean picture made for a
-- screenshot: title, date, a short summary, then each boss with its drops
-- (icon, item in its quality colour, the winner in their class colour and
-- how they won it). Long nights flow into up to three columns, and very
-- long ones get pages.
--
-- The controls (quality filter, pages, close and the screenshot hint) sit
-- in a strip above the card, so the card itself captures cleanly.
-- On a Mac: Cmd+Ctrl+Shift+4, drag over the card, paste into Discord.

local _, ns = ...
local Skin = ns.Skin

local COL_W = 270      -- one column
local COL_GAP = 18
local PAD = 18
local HEAD_H = 24      -- boss heading
local ROW_H = 34       -- one item
local MAX_COL_H = 430  -- column height before flowing into the next one
local MAX_COLS = 3

local card, strip
local state = { raidId = nil, minQ = 3, page = 1 }
local rows, heads = {}, {}

local QUALITY_WORD = { [2] = "uncommon", [3] = "rare", [4] = "epic", [5] = "legendary" }

local function Short(name)
    return (name or "?"):match("^[^%-]+") or name or "?"
end

-- "MS 94  +1", "OS 61", "Disenchanted", "Everyone passed", "Assigned"
local function HowLine(raid, l)
    if l.allPassed then return Skin.DIM .. "Everyone passed|r" end
    if l.held == "held" then return Skin.WARN .. "Held · not rolled yet|r" end
    local pl = ns.RaidPlayerFor and ns.RaidPlayerFor(raid, l.player)
    local who = ns.ColorName(Short(l.player), pl and pl.class)
    if l.rollType == "DE" or l.rollType == "BANK" then
        return Skin.MUTED .. (l.rollType == "BANK" and "to |r" or "by |r") .. who .. Skin.MUTED .. "  ·  " .. (l.boss or "Trash") .. "|r"
    end
    local w = ns.WinRollText(l)
    if w then
        w = w:gsub(" %(assigned%)", ""):gsub("^assigned$", "assigned")
    end
    local col = (l.rollType == "MS" and Skin.GOOD) or (l.rollType == "OS" and Skin.INFO) or Skin.MUTED
    local plus = ns.CountsPlusOne and ns.CountsPlusOne(l) and (Skin.ACCENT .. "  +1|r") or ""
    return who .. ((w and w ~= "") and (Skin.MUTED .. "  ·  |r" .. col .. w .. "|r") or "") .. plus
end

-- Boss groups (in kill order, trash last), items best first
local function Groups(raid, minQ)
    local groups, order = {}, {}
    for _, b in ipairs(raid.bosses or {}) do
        groups[b.name] = { title = b.name, time = b.time, items = {} }
        order[#order + 1] = groups[b.name]
    end
    local trash = { title = "Trash", items = {} }
    local de = { title = "Disenchanted", items = {}, de = true }
    local bank = { title = "Guild bank", items = {}, de = true }
    local counts, total = {}, 0
    for _, l in ipairs(raid.loot or {}) do
        local q = l.quality or 4
        if q >= minQ then
            local g = (l.rollType == "DE" and de) or (l.rollType == "BANK" and bank) or (l.boss and groups[l.boss]) or trash
            g.items[#g.items + 1] = l
            counts[q] = (counts[q] or 0) + 1
            total = total + 1
        end
    end
    order[#order + 1] = trash
    order[#order + 1] = bank
    order[#order + 1] = de
    local out = {}
    for _, g in ipairs(order) do
        if #g.items > 0 then
            table.sort(g.items, function(a, b)
                if (a.quality or 0) ~= (b.quality or 0) then return (a.quality or 0) > (b.quality or 0) end
                return (a.time or 0) < (b.time or 0)
            end)
            out[#out + 1] = g
        end
    end
    return out, counts, total, #de.items
end

-- Lay the groups out into columns, then pages of up to MAX_COLS columns.
-- A heading never sits alone at the bottom of a column.
local function Paginate(groups)
    local cols, col, h = {}, {}, 0
    local function newCol()
        cols[#cols + 1] = col
        col, h = {}, 0
    end
    for _, g in ipairs(groups) do
        if h > 0 and h + HEAD_H + ROW_H > MAX_COL_H then newCol() end
        col[#col + 1] = { kind = "head", g = g }
        h = h + HEAD_H
        for _, l in ipairs(g.items) do
            if h + ROW_H > MAX_COL_H then
                newCol()
                col[#col + 1] = { kind = "head", g = g, cont = true }
                h = HEAD_H
            end
            col[#col + 1] = { kind = "item", l = l }
            h = h + ROW_H
        end
        h = h + 6
    end
    if #col > 0 then cols[#cols + 1] = col end
    local pages = {}
    for i, c in ipairs(cols) do
        local p = math.floor((i - 1) / MAX_COLS) + 1
        pages[p] = pages[p] or {}
        table.insert(pages[p], c)
    end
    return pages
end

local function Row(i)
    if rows[i] then return rows[i] end
    local r = CreateFrame("Frame", nil, card)
    r:SetSize(COL_W, ROW_H)
    r.icon = Skin.ItemIcon(r, 26)
    r.icon:SetPoint("LEFT", 0, 0)
    r.name = Skin.Text(r, Skin.FontNormal)
    r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, 1)
    r.name:SetWidth(COL_W - 36)
    r.name:SetWordWrap(false)
    r.sub = Skin.Text(r, Skin.FontSmall)
    r.sub:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, -1)
    r.sub:SetWidth(COL_W - 36)
    r.sub:SetWordWrap(false)
    rows[i] = r
    return r
end

local function Head(i)
    if heads[i] then return heads[i] end
    local h = CreateFrame("Frame", nil, card)
    h:SetSize(COL_W, HEAD_H)
    h.text = Skin.Text(h, Skin.FontLabel)
    h.text:SetPoint("BOTTOMLEFT", 0, 6)
    h.line = h:CreateTexture(nil, "ARTWORK")
    h.line:SetHeight(1)
    h.line:SetPoint("BOTTOMLEFT", 0, 2)
    h.line:SetPoint("BOTTOMRIGHT", 0, 2)
    h.line:SetColorTexture(Skin.C.accent[1], Skin.C.accent[2], Skin.C.accent[3], 0.35)
    heads[i] = h
    return h
end

local function Create()
    card = CreateFrame("Frame", "BatonLootCard", UIParent, "BackdropTemplate")
    Skin.Backdrop(card, { 0.067, 0.071, 0.090, 1 }, Skin.C.border)
    -- Above every other window, Baton's loot windows included
    card:SetFrameStrata("FULLSCREEN_DIALOG")
    card:SetToplevel(true)
    card:SetFrameLevel(100)
    card:SetClampedToScreen(true)
    card:SetMovable(true)
    card:EnableMouse(true)
    card:RegisterForDrag("LeftButton")
    card:SetScript("OnDragStart", card.StartMoving)
    card:SetScript("OnDragStop", card.StopMovingOrSizing)
    card:SetPoint("CENTER", 0, -20)
    tinsert(UISpecialFrames, "BatonLootCard")

    -- Gold bar along the top
    card.bar = card:CreateTexture(nil, "ARTWORK")
    card.bar:SetHeight(3)
    card.bar:SetPoint("TOPLEFT", 1, -1)
    card.bar:SetPoint("TOPRIGHT", -1, -1)
    card.bar:SetColorTexture(Skin.C.accent[1], Skin.C.accent[2], Skin.C.accent[3], 1)

    card.title = Skin.Text(card, Skin.FontTitle)
    card.title:SetPoint("TOPLEFT", PAD, -PAD)
    card.date = Skin.Text(card, Skin.FontSmall)
    card.date:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -4)
    card.summary = Skin.Text(card, Skin.FontSmall)
    card.summary:SetPoint("TOPRIGHT", -PAD, -PAD - 2)
    card.summary:SetJustifyH("RIGHT")
    card.pageNote = Skin.Text(card, Skin.FontSmall)
    card.pageNote:SetPoint("TOPRIGHT", card.summary, "BOTTOMRIGHT", 0, -4)
    card.pageNote:SetJustifyH("RIGHT")

    card.empty = Skin.Text(card, Skin.FontNormal)
    card.empty:SetPoint("TOPLEFT", PAD, -70)

    card.footer = Skin.Text(card, Skin.FontLabel)
    card.footer:SetPoint("BOTTOMRIGHT", -PAD, 10)
    card.footer:SetJustifyH("RIGHT")
    card.footer:SetText("BATON  ·  LOOT LOG")

    -- Controls above the card (not part of the picture)
    strip = CreateFrame("Frame", nil, card, "BackdropTemplate")
    Skin.Backdrop(strip, Skin.C.surface, Skin.C.border)
    strip:SetHeight(30)
    strip:SetPoint("BOTTOMLEFT", card, "TOPLEFT", 0, 6)
    strip:SetPoint("BOTTOMRIGHT", card, "TOPRIGHT", 0, 6)
    strip.chips = {}
    local prev
    for _, q in ipairs({ 4, 3, 2 }) do
        local chip = Skin.Chip(strip, q == 4 and "Epic+" or (q == 3 and "Rare+" or "All"))
        chip:SetWidth(54)
        if prev then chip:SetPoint("LEFT", prev, "RIGHT", 4, 0) else chip:SetPoint("LEFT", 6, 0) end
        chip:SetScript("OnClick", function() state.minQ = q state.page = 1 ns.RefreshLootCard() end)
        strip.chips[q] = chip
        prev = chip
    end
    strip.prev = Skin.Button(strip, "<", 24, 22)
    strip.prev:SetPoint("LEFT", prev, "RIGHT", 10, 0)
    strip.prev:SetScript("OnClick", function() state.page = state.page - 1 ns.RefreshLootCard() end)
    strip.next = Skin.Button(strip, ">", 24, 22)
    strip.next:SetPoint("LEFT", strip.prev, "RIGHT", 4, 0)
    strip.next:SetScript("OnClick", function() state.page = state.page + 1 ns.RefreshLootCard() end)
    strip.close = Skin.Button(strip, "Close", 56, 22)
    strip.close:SetPoint("RIGHT", -4, 0)
    strip.close:SetScript("OnClick", function() card:Hide() end)
    strip.hint = Skin.Text(strip, Skin.FontSmall)
    strip.hint:SetPoint("LEFT", strip.next, "RIGHT", 10, 0)
    strip.hint:SetPoint("RIGHT", strip.close, "LEFT", -8, 0)
    strip.hint:SetWordWrap(false)
    strip.hint:SetText(IsMacClient and IsMacClient()
        and "Cmd+Ctrl+Shift+4, drag over the card, then paste in Discord"
        or "Win+Shift+S, drag over the card, then paste in Discord")
    card:Hide()
end

function ns.RefreshLootCard()
    if not card or not card:IsShown() then return end
    local raid = state.raidId and ns.db.raids[state.raidId]
    for _, r in ipairs(rows) do r:Hide() end
    for _, h in ipairs(heads) do h:Hide() end
    for q, chip in pairs(strip.chips) do chip:SetSelected(q == state.minQ) end
    if not raid then card:Hide() return end
    ns.db.cardQuality = state.minQ

    card.title:SetText(raid.instance or "Raid")
    card.date:SetText(date("%A %d %B %Y", raid.started or time()))

    local groups, counts, total, deCount = Groups(raid, state.minQ)
    local parts = {}
    for q = 5, 2, -1 do
        if counts[q] then
            local c = Skin.QUALITY_RGB[q]
            parts[#parts + 1] = string.format("|cff%02x%02x%02x%d %s%s|r", math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255),
                counts[q], QUALITY_WORD[q], counts[q] == 1 and "" or "s")
        end
    end
    local bosses = #(raid.bosses or {})
    if deCount > 0 then parts[#parts + 1] = Skin.MUTED .. deCount .. " disenchanted|r" end
    parts[#parts + 1] = Skin.MUTED .. bosses .. " boss" .. (bosses == 1 and "" or "es") .. "|r"
    card.summary:SetText(table.concat(parts, Skin.MUTED .. "  ·  |r"))

    local pages = Paginate(groups)
    state.page = math.max(1, math.min(state.page, #pages))
    strip.prev:SetEnabled(state.page > 1)
    strip.next:SetEnabled(state.page < #pages)
    strip.prev:SetShown(#pages > 1)
    strip.next:SetShown(#pages > 1)
    card.pageNote:SetText(#pages > 1 and (Skin.MUTED .. "Page " .. state.page .. " of " .. #pages .. "|r") or "")

    local top = -PAD - 48
    if total == 0 then
        card.empty:SetText(Skin.MUTED .. "No loot of this quality was recorded this night.|r")
        card.empty:Show()
        card:SetSize(math.max(COL_W + PAD * 2, card.summary:GetStringWidth() + card.title:GetStringWidth() + PAD * 3), 130)
        return
    end
    card.empty:Hide()

    local page = pages[state.page] or {}
    local ri, hi, tallest = 0, 0, 0
    for c, col in ipairs(page) do
        local x = PAD + (c - 1) * (COL_W + COL_GAP)
        local y = top
        for _, e in ipairs(col) do
            if e.kind == "head" then
                hi = hi + 1
                local h = Head(hi)
                h:ClearAllPoints()
                h:SetPoint("TOPLEFT", card, "TOPLEFT", x, y)
                local t = string.upper(e.g.title) .. (e.cont and "  (cont.)" or "")
                if e.g.time and not e.cont then t = t .. Skin.MUTED .. "   " .. date("%H:%M", e.g.time) .. "|r" end
                h.text:SetText(Skin.ACCENT .. t .. "|r")
                h:Show()
                y = y - HEAD_H
            else
                ri = ri + 1
                local r = Row(ri)
                local l = e.l
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", card, "TOPLEFT", x, y)
                r.icon:SetItem(l.itemID, l.quality)
                local c3 = Skin.QUALITY_RGB[l.quality or 4] or Skin.QUALITY_RGB[4]
                r.name:SetText((l.itemName or "item"):gsub("[%[%]]", "") .. (((l.count or 1) > 1) and (Skin.MUTED .. "  ×" .. l.count .. "|r") or ""))
                r.name:SetTextColor(c3[1], c3[2], c3[3])
                r.sub:SetText(HowLine(raid, l))
                r:Show()
                y = y - ROW_H
            end
        end
        tallest = math.max(tallest, top - y)
    end
    local cols = math.max(1, #page)
    local w = PAD * 2 + cols * COL_W + (cols - 1) * COL_GAP
    -- Leave room for the title and summary side by side
    w = math.max(w, card.title:GetStringWidth() + card.summary:GetStringWidth() + PAD * 3)
    card:SetSize(w, -top + tallest + PAD + 16)
end

function ns.ShowLootCard(raidId)
    if not card then Create() end
    if not raidId or not ns.db.raids[raidId] then
        print(ns.CHAT .. "pick a raid night first.")
        return
    end
    state.raidId, state.page = raidId, 1
    state.minQ = tonumber(ns.db.cardQuality) or state.minQ
    card:Show()
    card:Raise()
    ns.RefreshLootCard()
end

function ns.LootCardState()
    return card and card:IsShown(), card and card:GetWidth(), card and card:GetHeight(), state
end
