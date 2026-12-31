-- Baton: the main window.
--
--   Left    raid nights (bold date and raid, kills and epics, a green dot while
--           recording), and the All players switch
--   Right   the night: filter chips (Epic+ / Rare+ / All), who's on +1, then the
--           loot grouped under each boss (item icon and name first, then who got
--           it and how), with Trash collapsed at the bottom
--   Bottom  Loot for Discord, and a "..." menu for Export data and Delete
--   Top     tabs: Loot log, Players, Settings and Test mode. Players,
--           Settings and Test mode use the full width.
-- The window can be resized from its bottom-right corner; its size is kept.

local _, ns = ...
local Skin = ns.Skin

local win
local hp = { raidRows = {}, rows = {} }
ns._logPanel = hp -- for tests
local selectedId
local view = "raids" -- "raids", "players", "settings" or "test"
local Refresh, RefreshSettings, RefreshTests

local ROW_H = 30
local DEFAULT_W, DEFAULT_H = 980, 620

local function FormatTime(t) return t and date("%H:%M", t) or "" end

local QCOLOR = { [0] = "9d9d9d", [1] = "ffffff", [2] = "1eff00", [3] = "0070dd", [4] = "a335ee", [5] = "ff8000", [6] = "e6cc80" }

------------------------------------------------------------------------
-- Export window: a box with the text selected, ready for Ctrl+C
------------------------------------------------------------------------
local exportWin
-- text: a string, or a list of strings (pages, e.g. Discord messages)
function ns.ShowExport(text, title, hintText)
    if not exportWin then
        exportWin = Skin.Window("BatonExportFrame", 660, 460, "Export")
        exportWin:SetPoint("CENTER")
        exportWin:SetFrameStrata("FULLSCREEN_DIALOG")
        exportWin.hint = Skin.Text(exportWin, Skin.FontSmall)
        exportWin.hint:SetPoint("TOPLEFT", exportWin.title, "BOTTOMLEFT", 0, -6)
        exportWin.hint:SetPoint("RIGHT", exportWin, "RIGHT", -18, 0)
        local area = Skin.TextArea(exportWin)
        area:SetPoint("TOPLEFT", 18, -66)
        area:SetPoint("BOTTOMRIGHT", -18, 58)
        local edit = area.edit
        edit:SetScript("OnEscapePressed", function() exportWin:Hide() end)
        exportWin.edit = edit
        exportWin.prev = Skin.Button(exportWin, "Previous", 110, 30)
        exportWin.prev:SetPoint("BOTTOMLEFT", 18, 16)
        exportWin.next = Skin.Button(exportWin, "Next part", 120, 30, "primary")
        exportWin.next:SetPoint("BOTTOMRIGHT", -18, 16)
        exportWin.pageText = Skin.Text(exportWin)
        exportWin.pageText:SetPoint("BOTTOM", 0, 24)
        local function Show(i)
            exportWin.page = i
            local pages = exportWin.pages
            exportWin.edit:SetText(pages[i])
            exportWin.edit:SetFocus()
            exportWin.edit:HighlightText()
            local many = #pages > 1
            exportWin.pageText:SetText(many and string.format("Part %d of %d", i, #pages) or "")
            exportWin.prev:SetShown(many)
            exportWin.next:SetShown(many)
            exportWin.prev:SetEnabled(i > 1)
            exportWin.next:SetEnabled(i < #pages)
        end
        exportWin.Show_ = Show
        exportWin.prev:SetScript("OnClick", function() Show(exportWin.page - 1) end)
        exportWin.next:SetScript("OnClick", function() Show(exportWin.page + 1) end)
    end
    exportWin.pages = type(text) == "table" and text or { text }
    exportWin.title:SetText(title or "Export")
    exportWin.hint:SetText(hintText or "Press Ctrl+C (Cmd+C on Mac) to copy.")
    exportWin:Show()
    exportWin.Show_(1)
end

------------------------------------------------------------------------
-- Popups: edit a loot entry, delete a raid night
------------------------------------------------------------------------
StaticPopupDialogs["BATON_EDIT_LOOT"] = {
    text = "Who got %s?\n(Change the name, or press Delete to remove this entry.)",
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    button3 = DELETE or "Delete",
    hasEditBox = true,
    maxLetters = 40,
    OnAccept = function(self, data)
        local eb = self.editBox or self.EditBox
        local name = eb and ns.Trim(eb:GetText()) or ""
        if name ~= "" and data and data.entry then data.entry.player = name data.entry.allPassed = nil end
        ns.RefreshUI()
    end,
    OnAlt = function(_, data)
        if data and data.raid and data.entry then
            for i, l in ipairs(data.raid.loot) do
                if l == data.entry then table.remove(data.raid.loot, i) break end
            end
        end
        ns.RefreshUI()
    end,
    timeout = 0, whileDead = true, hideOnEscape = true,
}

StaticPopupDialogs["BATON_DELETE_RAID"] = {
    text = "Delete the loot log for %s?\nThis can't be undone.",
    button1 = DELETE or "Delete",
    button2 = CANCEL or "Cancel",
    OnAccept = function(_, data)
        if data and data.id then
            ns.db.raids[data.id] = nil
            if ns.currentRaidId == data.id then ns.currentRaidId = nil end
            selectedId = nil
        end
        ns.RefreshUI()
    end,
    timeout = 0, whileDead = true, hideOnEscape = true,
}

------------------------------------------------------------------------
-- Raid nights (left)
------------------------------------------------------------------------
local function RaidRow(i)
    if hp.raidRows[i] then return hp.raidRows[i] end
    local b = CreateFrame("Button", nil, hp.listContent)
    b:SetHeight(54)
    b:SetPoint("TOPLEFT", 0, -(i - 1) * 56)
    b:SetPoint("RIGHT", hp.listContent, "RIGHT")
    Skin.RowBackground(b, 1)
    b.sel = Skin.Selection(b)
    b.top = Skin.Text(b, Skin.FontLarge)
    b.top:SetPoint("TOPLEFT", 12, -9)
    b.top:SetPoint("RIGHT", b, "RIGHT", -22, 0)
    b.top:SetWordWrap(false)
    b.top:SetJustifyH("LEFT")
    b.bottom = Skin.Text(b, Skin.FontSmall)
    b.bottom:SetPoint("BOTTOMLEFT", 12, 9)
    b.bottom:SetPoint("RIGHT", b, "RIGHT", -10, 0)
    b.bottom:SetWordWrap(false)
    b.bottom:SetJustifyH("LEFT")
    b.dot = b:CreateTexture(nil, "OVERLAY")
    b.dot:SetSize(8, 8)
    b.dot:SetPoint("TOPRIGHT", -10, -12)
    b.dot:SetColorTexture(0.357, 0.839, 0.541, 1)
    b:SetScript("OnClick", function(self)
        selectedId = self.raidId
        view = "raids"
        Refresh()
    end)
    hp.raidRows[i] = b
    return b
end

------------------------------------------------------------------------
-- Detail rows (right). Kinds: "item", "heading", "text", "table"
------------------------------------------------------------------------
local function DetailRow(i)
    if hp.rows[i] then return hp.rows[i] end
    local row = CreateFrame("Button", nil, hp.detailContent)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT", hp.detailContent, "RIGHT")
    row.hl = row:CreateTexture(nil, "HIGHLIGHT")
    row.hl:SetAllPoints()
    row.hl:SetColorTexture(1, 1, 1, 0.05)
    row.line = row:CreateTexture(nil, "ARTWORK")
    row.line:SetPoint("BOTTOMLEFT", 8, 0)
    row.line:SetPoint("BOTTOMRIGHT", -8, 0)
    row.line:SetHeight(1)
    row.line:SetColorTexture(Skin.C.border[1], Skin.C.border[2], Skin.C.border[3], 1)
    row.icon = Skin.ItemIcon(row, 22)
    row.icon:SetPoint("LEFT", 8, 0)
    row.cols = {}
    for c = 1, 7 do
        local fs = Skin.Text(row)
        fs:SetJustifyH(c == 5 and "RIGHT" or "LEFT")
        fs:SetWordWrap(false)
        row.cols[c] = fs
    end
    -- Players table: a small attendance bar after "6/7"
    row.att = row:CreateTexture(nil, "ARTWORK")
    row.att:SetHeight(4)
    row.att:SetColorTexture(Skin.C.border[1], Skin.C.border[2], Skin.C.border[3], 1)
    row.attFill = row:CreateTexture(nil, "OVERLAY")
    row.attFill:SetHeight(4)
    row.attFill:SetPoint("LEFT", row.att, "LEFT")
    row.attFill:SetColorTexture(0.36, 0.84, 0.54, 1)
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.sel:SetColorTexture(1, 1, 1, 0.06)
    row.sel:Hide()
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            if self.onRightClick then self.onRightClick() end
        elseif self.onClick then
            self.onClick()
        end
    end)
    row:SetScript("OnEnter", function(self)
        if not self.tip and not self.itemID then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.itemID then pcall(GameTooltip.SetItemByID, GameTooltip, self.itemID) end
        if self.tip then
            if self.itemID then GameTooltip:AddLine(" ") end
            for _, l in ipairs(self.tip) do GameTooltip:AddLine(l, 0.8, 0.8, 0.8, true) end
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    hp.rows[i] = row
    return row
end

-- Column x positions as fractions of the detail width
local ITEM_COLS = { { 38, 0.44 }, { 0.46, 0.24 }, { 0.71, 0.17 } } -- item, winner, how; time on the right
local TABLE_COLS = { 0, 0.36, 0.50, 0.66, 0.80 }
-- Players: player, raids, items, epics, MS · OS
local PLAYER_COLS = { 0, 0.36, 0.58, 0.71, 0.84 }
hp.PLAYER_COLS = PLAYER_COLS

local function Place(fs, row, x, w)
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", row, "LEFT", x, 0)
    fs:SetWidth(math.max(10, w))
    fs:Show()
end

local function SetRow(i, kind, texts, opts)
    local row = DetailRow(i)
    local W = hp.detailContent:GetWidth()
    for c = 1, 7 do row.cols[c]:SetText(texts[c] or "") row.cols[c]:Hide() end
    row.icon:Hide()
    row.att:Hide()
    row.attFill:Hide()
    row.sel:SetShown(opts and opts.selected or false)
    row.line:SetShown(kind == "heading")
    row.hl:SetShown(kind == "item" or (opts and opts.onClick ~= nil))
    if kind == "item" then
        row.icon:SetItem(opts.itemID, opts.quality)
        row.icon:Show()
        Place(row.cols[1], row, ITEM_COLS[1][1], W * ITEM_COLS[1][2] - ITEM_COLS[1][1])
        Place(row.cols[2], row, W * ITEM_COLS[2][1], W * ITEM_COLS[2][2])
        Place(row.cols[3], row, W * ITEM_COLS[3][1], W * ITEM_COLS[3][2])
        row.cols[5]:ClearAllPoints()
        row.cols[5]:SetPoint("RIGHT", row, "RIGHT", -10, 0)
        row.cols[5]:SetWidth(60)
        row.cols[5]:Show()
    elseif kind == "player" or kind == "pheader" then
        for c = 1, #PLAYER_COLS do
            local x = W * PLAYER_COLS[c] + 10
            local nx = PLAYER_COLS[c + 1] and (W * PLAYER_COLS[c + 1] + 10) or W
            Place(row.cols[c], row, x, nx - x - 6)
            row.cols[c]:SetJustifyH("LEFT")
        end
        if kind == "player" and opts and opts.att then
            local x = W * PLAYER_COLS[2] + 10 + 40
            local w = math.max(10, math.min(70, W * (PLAYER_COLS[3] - PLAYER_COLS[2]) - 56))
            row.att:ClearAllPoints()
            row.att:SetPoint("LEFT", row, "LEFT", x, 0)
            row.att:SetWidth(w)
            row.attFill:SetWidth(math.max(1, w * math.min(1, opts.att)))
            row.att:Show()
            row.attFill:Show()
        end
    elseif kind == "table" then
        for c = 1, 5 do
            local x = W * TABLE_COLS[c] + 10
            local nx = TABLE_COLS[c + 1] and (W * TABLE_COLS[c + 1] + 10) or W
            Place(row.cols[c], row, x, nx - x - 8)
            row.cols[c]:SetJustifyH("LEFT")
        end
    else -- heading / text: one line across
        Place(row.cols[1], row, 10, W - 20)
        row.cols[5]:SetJustifyH("RIGHT")
    end
    row.onClick = opts and opts.onClick
    row.onRightClick = opts and opts.onRightClick
    row.kind = kind
    row.tip = opts and opts.tip
    row.itemID = kind == "item" and opts.itemID or nil
    row:Show()
end

local function LootTip(l)
    local t = {}
    local rolled = l.source == "baton" or l.source == "drumroll" or l.source == "ingot" or l.source == "paymaster" or l.source == "cohort"
    if l.rollType == "DE" then
        t[#t + 1] = "Disenchanted by " .. (l.player or "?") .. "."
    elseif l.assigned and not l.rollType then
        t[#t + 1] = "Given by the master looter."
    elseif l.assigned then
        t[#t + 1] = "Given by the master looter: " .. (l.rollType == "OS" and "off spec" or "main spec") .. "."
    elseif rolled and l.awarded then
        local choice = l.winRoll and l.winRoll.choice or l.rollType or "MS"
        t[#t + 1] = "Won in a roll-off: " .. (l.rollType == "OS" and "off spec" or "main spec")
            .. (choice:find("%+") and (" (" .. choice:match("%+%d+") .. " at the time)") or "")
            .. (l.winRoll and l.winRoll.roll and (", rolled " .. l.winRoll.roll) or "")
    elseif l.source == "gargul" then
        t[#t + 1] = "Won with Gargul" .. (l.rollType and (": " .. (l.rollType == "OS" and "off spec" or "main spec")) or "") ..
            (l.winRoll and l.winRoll.roll and (", rolled " .. l.winRoll.roll) or "")
    end
    if ns.CountsPlusOne(l) then t[#t + 1] = "Counts toward +1." end
    if l.rolls and #l.rolls > 0 then
        t[#t + 1] = " "
        t[#t + 1] = "Rolls:"
        for _, r in ipairs(l.rolls) do
            t[#t + 1] = string.format("   %s  %s%s", r.player, r.choice or "", r.roll and (" " .. r.roll) or "")
        end
    end
    t[#t + 1] = " "
    t[#t + 1] = "|cff9499a8Click to change who got it or delete it.|r"
    if l.awarded and not l.allPassed and l.rollType ~= "DE" then
        t[#t + 1] = "|cff9499a8Right-click to " .. (ns.CountsPlusOne(l) and "remove the +1" or "count it as +1") .. ".|r"
    end
    return t
end

-- "MS 94", "MS +1 87", "Off spec", "Disenchant", "Assigned", "Need 54"...
local function HowText(l)
    if l.allPassed then return Skin.DIM .. "Everyone passed|r" end
    if l.held == "held" then return Skin.WARN .. "Held · to roll|r" end
    if l.held == "de" then return Skin.MUTED .. "Disenchant · to trade|r" end
    if l.rollType == "DE" then return Skin.MUTED .. "Disenchant|r" end
    local w = ns.WinRollText(l)
    if not w or w == "" then return "" end
    w = w:gsub(" %(assigned%)", ""):gsub("^assigned$", "Assigned")
    local col = (l.rollType == "MS" and Skin.GOOD) or (l.rollType == "OS" and Skin.INFO) or Skin.MUTED
    -- A gold "+1" when this win counts toward +1
    return col .. w .. "|r" .. (ns.CountsPlusOne(l) and (Skin.ACCENT .. "  +1|r") or "")
        .. (l.held == "won" and (Skin.WARN .. "  · to trade|r") or "")
end

------------------------------------------------------------------------
-- One raid night
------------------------------------------------------------------------
local FILTER_LABEL = { [4] = "epics", [3] = "rares and up", [2] = "every drop" }

local function RefreshRaid(raid)
    local minQ = ns.db.lootFilter or 4
    local epics = 0
    for _, l in ipairs(raid.loot) do if (l.quality or 4) >= 4 then epics = epics + 1 end end
    hp.title:SetText(raid.instance)
    hp.subtitle:SetText(string.format("%s%s  ·  %d boss%s  ·  %d drops, %d epic%s%s", Skin.MUTED,
        date("%a %d %b %Y", raid.started or time()), #raid.bosses, #raid.bosses == 1 and "" or "es",
        #raid.loot, epics, epics == 1 and "" or "s",
        ns.currentRaidId == raid.id and ("  ·  |r" .. Skin.GOOD .. "● recording") or "") .. "|r")

    -- +1 tonight, on one line
    local plus, order = {}, {}
    for _, l in ipairs(raid.loot) do
        if ns.CountsPlusOne(l) then
            local key = ns.NameKey(l.player)
            if key then
                if not plus[key] then plus[key] = { name = l.player, n = 0 } order[#order + 1] = key end
                plus[key].n = plus[key].n + 1
            end
        end
    end
    if #order > 0 then
        table.sort(order, function(a, b)
            if plus[a].n ~= plus[b].n then return plus[a].n > plus[b].n end
            return plus[a].name < plus[b].name
        end)
        local parts = {}
        for _, key in ipairs(order) do
            local p = plus[key]
            local pl = ns.RaidPlayerFor(raid, p.name)
            parts[#parts + 1] = ns.ColorName(p.name, pl and pl.class) .. " " .. Skin.ACCENT .. "+" .. p.n .. "|r"
        end
        hp.plus:SetText(Skin.MUTED .. "+1 TONIGHT|r   " .. table.concat(parts, Skin.DIM .. "  ·  |r"))
    else
        hp.plus:SetText(Skin.MUTED .. "+1 TONIGHT|r   " .. Skin.DIM .. "nobody yet|r")
    end

    -- Group the shown loot by boss (in kill order), then trash
    local groups, keys = {}, {}
    for _, b in ipairs(raid.bosses) do
        groups[b.name] = { name = b.name, time = b.time, items = {} }
        keys[#keys + 1] = b.name
    end
    local trash = { name = "Trash", items = {}, trash = true }
    local shown = 0
    for _, l in ipairs(raid.loot) do
        if (l.quality or 4) >= minQ then
            local g = (l.boss and groups[l.boss]) or trash
            g.items[#g.items + 1] = l
            shown = shown + 1
        end
    end
    keys[#keys + 1] = "__trash"
    groups.__trash = trash

    local i = 0
    if shown == 0 then
        i = i + 1
        SetRow(i, "text", { Skin.DIM .. "No " .. FILTER_LABEL[minQ] .. " recorded this night.|r" })
    end
    for _, key in ipairs(keys) do
        local g = groups[key]
        if #g.items > 0 then
            table.sort(g.items, function(a, b)
                if (a.quality or 0) ~= (b.quality or 0) then return (a.quality or 0) > (b.quality or 0) end
                return (a.time or 0) < (b.time or 0)
            end)
            local open = not g.trash or hp.trashOpen
            i = i + 1
            SetRow(i, "heading", {
                Skin.ACCENT .. string.upper(g.name) .. "|r" .. Skin.MUTED ..
                (g.time and ("   " .. FormatTime(g.time)) or "") .. "   ·   " .. #g.items .. " item" .. (#g.items == 1 and "" or "s") ..
                (g.trash and ("   ·   " .. (open and "click to hide" or "click to show")) or "") .. "|r",
            }, g.trash and { onClick = function() hp.trashOpen = not hp.trashOpen Refresh() end } or nil)
            if open then
                for _, l in ipairs(g.items) do
                    local pl = not l.allPassed and ns.RaidPlayerFor(raid, l.player)
                    local who = l.allPassed and (Skin.DIM .. "—|r") or ns.ColorName(l.player, pl and pl.class)
                    i = i + 1
                    SetRow(i, "item", {
                        "|cff" .. (QCOLOR[l.quality or 4] or "ffffff") .. l.itemName .. "|r" ..
                            ((l.count or 1) > 1 and (Skin.MUTED .. "  ×" .. l.count .. "|r") or ""),
                        who, HowText(l), nil, Skin.DIM .. FormatTime(l.time) .. "|r",
                    }, {
                        itemID = l.itemID, quality = l.quality,
                        tip = LootTip(l),
                        onRightClick = (l.awarded and not l.allPassed and l.rollType ~= "DE") and function()
                            l.plusOne = not ns.CountsPlusOne(l)
                            print(string.format("%s%s for %s %s. %s is now +%d tonight.", ns.CHAT, l.itemName, l.player,
                                l.plusOne and "now counts as +1" or "no longer counts as +1",
                                l.player, ns.PlusOneIn(raid, l.player)))
                            ns.RefreshUI()
                        end or nil,
                        onClick = function()
                            local dialog = StaticPopup_Show("BATON_EDIT_LOOT", l.itemName)
                            if dialog then
                                dialog.data = { raid = raid, entry = l }
                                local eb = dialog.editBox or dialog.EditBox
                                if eb then eb:SetText(l.allPassed and "" or l.player) eb:HighlightText() end
                            end
                        end,
                    })
                end
            end
        end
    end
    return i
end

------------------------------------------------------------------------
-- Players across every raid
------------------------------------------------------------------------
-- Sorting: which column, and which way
local SORTS = {
    { key = "name", label = "PLAYER", asc = true },
    { key = "attended", label = "RAIDS" },
    { key = "items", label = "ITEMS" },
    { key = "epics", label = "EPICS" },
    { key = "ms", label = "MS · OS" },
}
hp.pSort, hp.pDesc = 2, true

local function ShortDate(t) return t and date("%a %d %b", t) or "?" end

-- The right-hand panel: one player's raids, items and lost rolls. Each item
-- is its own line, so pointing at it shows the item's tooltip.
local function SideLine(n)
    local P = hp.pside
    if P.lines[n] then return P.lines[n] end
    local b = CreateFrame("Button", nil, P.sc)
    b:SetPoint("LEFT", P.sc, "LEFT", 4, 0)
    b:SetPoint("RIGHT", P.sc, "RIGHT", 0, 0)
    b.top = Skin.Text(b, Skin.FontSmall)
    b.top:SetPoint("TOPLEFT", 0, -1)
    b.top:SetPoint("RIGHT", 0, 0)
    b.top:SetJustifyH("LEFT")
    b.top:SetWordWrap(false)
    b.sub = Skin.Text(b, Skin.FontSmall)
    b.sub:SetPoint("TOPLEFT", b.top, "BOTTOMLEFT", 10, -2)
    b.sub:SetPoint("RIGHT", 0, 0)
    b.sub:SetJustifyH("LEFT")
    b.sub:SetWordWrap(false)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints()
    b.hl:SetColorTexture(1, 1, 1, 0.05)
    b:SetScript("OnEnter", function(self)
        if not self.itemID then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        pcall(GameTooltip.SetItemByID, GameTooltip, self.itemID)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:SetScript("OnClick", function(self)
        -- shift-click: link it in chat
        if self.itemID and IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
            local _, link = pcall(GetItemInfo, self.itemID)
            if type(link) == "string" then ChatEdit_InsertLink(link) end
        end
    end)
    P.lines[n] = b
    return b
end

local function LayoutSide(entries)
    local P = hp.pside
    local y = 0
    for n, e in ipairs(entries) do
        local b = SideLine(n)
        local h = e.gap and 10 or (e.sub and 30 or 15)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", P.sc, "TOPLEFT", 4, -y)
        b:SetPoint("RIGHT", P.sc, "RIGHT", 0, 0)
        b:SetHeight(h)
        b.top:SetText(e.text or "")
        b.sub:SetText(e.sub or "")
        b.sub:SetShown(e.sub ~= nil)
        b.itemID = e.itemID
        b.hl:SetShown(e.itemID ~= nil)
        b:Show()
        y = y + h
    end
    for n = #entries + 1, #P.lines do P.lines[n]:Hide() end
    P.sc:SetHeight(math.max(1, y + 6))
end

local function RefreshPlayerSide(stats, nights)
    local P = hp.pside
    local sel
    for _, s in ipairs(stats) do if s.key == hp.pSel then sel = s end end
    if not sel then
        P.name:SetText(Skin.MUTED .. "Click a player|r")
        P.sub:SetText(Skin.DIM .. "to see their raids, every item they got and the rolls they lost.|r")
        LayoutSide({})
        return
    end
    P.name:SetText(ns.ColorName(sel.name, sel.class))
    local cls = sel.class and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[sel.class]
    P.sub:SetText(Skin.MUTED .. (cls and cls .. " · " or "") .. sel.attended .. " of " .. #nights .. " raids"
        .. (sel.lastSeen and (" · last seen " .. ShortDate(sel.lastSeen)) or "") .. "|r")
    local e = {}
    local function Head(t)
        if #e > 0 then e[#e + 1] = { gap = true } end
        e[#e + 1] = { text = Skin.MUTED .. t .. "|r" }
    end
    local order, counts = ns.RaidInstances()
    Head("RAIDS")
    for _, inst in ipairs(order) do
        if not hp.pInst or hp.pInst == inst then
            e[#e + 1] = { text = inst .. " " .. Skin.MUTED .. (sel.perInstance[inst] or 0) .. "/" .. counts[inst] .. "|r" }
        end
    end
    local items, lost = ns.PlayerHistory(sel.key, hp.pInst)
    Head("ITEMS (" .. #items .. ")")
    if #items == 0 then
        e[#e + 1] = { text = Skin.WARN .. "Nothing yet, in " .. sel.attended .. (sel.attended == 1 and " raid." or " raids.") .. "|r" }
    end
    for _, h in ipairs(items) do
        local l = h.entry
        local how = l.rollType == "DE" and "disenchanted" or l.rollType or (l.winRoll and l.winRoll.choice) or (l.assigned and "given") or ""
        e[#e + 1] = { text = "|cff" .. (QCOLOR[l.quality or 4] or "ffffff") .. (l.itemName or "?") .. "|r"
            .. ((l.count or 1) > 1 and (Skin.MUTED .. " ×" .. l.count .. "|r") or ""),
            sub = Skin.MUTED .. ShortDate(h.raid.started) .. (how ~= "" and (" · " .. how) or "") .. "|r", itemID = l.itemID }
    end
    if #lost > 0 then
        Head("ROLLED BUT LOST (" .. #lost .. ")")
        for _, h in ipairs(lost) do
            local l = h.entry
            e[#e + 1] = { text = "|cff" .. (QCOLOR[l.quality or 4] or "ffffff") .. (l.itemName or "?") .. "|r",
                sub = Skin.MUTED .. (h.roll.choice or "") .. " " .. (h.roll.roll or "") .. " · " .. ShortDate(h.raid.started)
                    .. " · won by " .. (l.player or "?") .. "|r", itemID = l.itemID }
        end
    end
    LayoutSide(e)
end

local function RefreshPlayers()
    local stats, nights = ns.PlayerStats(hp.pInst)
    hp.title:SetText("Attendance")
    hp.subtitle:SetText(Skin.MUTED .. #stats .. " players across " .. #nights .. (#nights == 1 and " raid" or " raids")
        .. (hp.pInst and (" of " .. hp.pInst) or "") .. ". Click a column to sort, a player for their loot.|r")
    hp.plus:SetText("")

    -- search
    local q = hp.psearch and (hp.psearch:GetText() or ""):lower() or ""
    if q ~= "" then
        local keep = {}
        for _, st in ipairs(stats) do if st.name:lower():find(q, 1, true) then keep[#keep + 1] = st end end
        stats = keep
    end
    -- sort
    local col = SORTS[hp.pSort] or SORTS[2]
    table.sort(stats, function(a, b)
        local x, y
        if col.key == "name" then x, y = a.name:lower(), b.name:lower()
        elseif col.key == "ms" then x, y = a.ms * 1000 + a.os, b.ms * 1000 + b.os
        else x, y = a[col.key] or 0, b[col.key] or 0 end
        if x ~= y then
            if hp.pDesc then return x > y else return x < y end
        end
        return a.name:lower() < b.name:lower()
    end)

    local heads = {}
    for c, sdef in ipairs(SORTS) do
        heads[c] = (c == hp.pSort and Skin.ACCENT or Skin.MUTED) .. sdef.label .. (c == hp.pSort and (hp.pDesc and " |TInterface\\Buttons\\Arrow-Down-Up:12:12:0:-3|t" or " |TInterface\\Buttons\\Arrow-Up-Up:12:12:0:2|t") or "") .. "|r"
    end
    local i = 1
    SetRow(i, "pheader", heads, { onClick = function()
        local row = hp.rows[1]
        local x = GetCursorPosition() / (row:GetEffectiveScale() or 1) - (row:GetLeft() or 0)
        local W = hp.detailContent:GetWidth()
        local c = 1
        for k = #PLAYER_COLS, 1, -1 do if x >= W * PLAYER_COLS[k] then c = k break end end
        if hp.pSort == c then hp.pDesc = not hp.pDesc else hp.pSort, hp.pDesc = c, not SORTS[c].asc end
        Refresh()
    end })
    local total = #nights
    for _, st in ipairs(stats) do
        i = i + 1
        local ms = (st.ms + st.os == 0) and (Skin.DIM .. "–|r") or (Skin.GOOD .. st.ms .. "|r" .. Skin.MUTED .. " · |r" .. Skin.INFO .. st.os .. "|r")
        SetRow(i, "player", {
            ns.ColorName(st.name, st.class),
            st.attended .. Skin.MUTED .. "/" .. total .. "|r",
            st.items > 0 and tostring(st.items) or (Skin.DIM .. "0|r"),
            st.epics > 0 and tostring(st.epics) or (Skin.DIM .. "0|r"),
            ms,
        }, {
            att = total > 0 and st.attended / total or 0,
            selected = st.key == hp.pSel,
            onClick = function() hp.pSel = (hp.pSel ~= st.key) and st.key or nil Refresh() end,
            tip = st.de > 0 and { "Disenchanted " .. st.de .. (st.de == 1 and " item" or " items") .. " (not counted as items)." } or nil,
        })
    end
    if i == 1 then
        i = i + 1
        SetRow(i, "text", { Skin.DIM .. (q ~= "" and "No player matches that search." or "No raids recorded yet.") .. "|r" })
    end
    RefreshPlayerSide(stats, nights)
    return i
end

-- The raid chips above the players table, rebuilt as raids are recorded
local function LayoutPlayerChips(show)
    hp.pchips = hp.pchips or {}
    for _, c in ipairs(hp.pchips) do c:Hide() end
    if hp.psearch then hp.psearch:SetShown(show) end
    if hp.pside then hp.pside:SetShown(show) end
    if not show then return end
    local order, counts = ns.RaidInstances()
    local total = 0
    for _, inst in ipairs(order) do total = total + counts[inst] end
    if hp.pInst and not counts[hp.pInst] then hp.pInst = nil end
    local list = { { nil, "All raids · " .. total } }
    for _, inst in ipairs(order) do list[#list + 1] = { inst, inst .. " · " .. counts[inst] } end
    local last
    for n, item in ipairs(list) do
        local c = hp.pchips[n]
        if not c then
            c = Skin.Chip(win, "")
            hp.pchips[n] = c
        end
        c:SetText(item[2])
        c:SetWidth(c:GetFontString():GetStringWidth() + 22)
        c:ClearAllPoints()
        if last then c:SetPoint("LEFT", last, "RIGHT", 6, 0) else c:SetPoint("TOPLEFT", 18, -102) end
        c:SetSelected(hp.pInst == item[1])
        c:SetScript("OnClick", function() hp.pInst = item[1] Refresh() end)
        c:Show()
        last = c
    end
end

function Refresh()
    if not win or not win:IsShown() then return end
    -- From the window's size (scroll frames report 0 until their first layout)
    local full = view ~= "raids"
    local left = full and 18 or 304
    hp.detailContent:SetWidth(math.max(300, (win:GetWidth() or DEFAULT_W) - left - 18 - 30))
    for _, tab in ipairs(hp.tabs) do tab:SetSelected(tab.view == view) end
    hp.listLabel:SetShown(not full)
    hp.listCard:SetShown(not full)
    if full then hp.empty:Hide() end
    hp.title:ClearAllPoints()
    hp.title:SetPoint("TOPLEFT", left, -64)
    hp.title:SetPoint("RIGHT", win, "RIGHT", -230, 0)
    hp.card:ClearAllPoints()
    hp.card:SetPoint("TOPLEFT", left, view == "players" and -132 or -132)
    hp.card:SetPoint("BOTTOMRIGHT", view == "players" and -258 or -18, view == "players" and 16 or 60)
    hp.detailContent:SetWidth(math.max(300, (win:GetWidth() or DEFAULT_W) - left - (view == "players" and 258 or 18) - 30))
    LayoutPlayerChips(view == "players")

    local list = ns.RaidList()
    if not selectedId and list[1] then selectedId = list[1].id end
    if selectedId and not ns.db.raids[selectedId] then selectedId = list[1] and list[1].id end

    for i, raid in ipairs(list) do
        local b = RaidRow(i)
        b.raidId = raid.id
        b.top:SetText(date("%a %d %b", raid.started or time()) .. "  " .. Skin.MUTED .. raid.instance .. "|r")
        local epics = 0
        for _, l in ipairs(raid.loot) do if (l.quality or 4) >= 4 then epics = epics + 1 end end
        b.bottom:SetText(string.format("%d kill%s  ·  %d epic%s  ·  %d drops", #raid.bosses, #raid.bosses == 1 and "" or "s",
            epics, epics == 1 and "" or "s", #raid.loot))
        b.dot:SetShown(ns.currentRaidId == raid.id)
        b.sel:SetShown(view == "raids" and raid.id == selectedId)
        b:Show()
    end
    for i = #list + 1, #hp.raidRows do hp.raidRows[i]:Hide() end
    hp.listContent:SetHeight(math.max(1, #list) * 56)
    hp.empty:SetShown(#list == 0 and not full)

    local minQ = ns.db.lootFilter or 4
    for q, chip in pairs(hp.chips) do chip:SetSelected(q == minQ) chip:SetShown(view == "raids") end

    local raid = selectedId and ns.db.raids[selectedId]
    local page = view == "settings" or view == "test"
    hp.settingsPage:SetShown(view == "settings")
    hp.testPage:SetShown(view == "test")
    hp.card:SetShown(not page)
    hp.title:SetShown(not page)
    hp.subtitle:SetShown(not page)
    hp.plus:SetShown(not page)
    hp.discordBtn:SetShown(view == "raids")
    hp.cardBtn:SetShown(view == "raids")
    hp.cardBtn:SetEnabled(raid ~= nil)
    hp.moreBtn:SetShown(view == "raids")
    hp.discordBtn:SetEnabled(raid ~= nil)
    hp.moreBtn:SetEnabled(raid ~= nil)
    if view == "settings" then RefreshSettings() return end
    if view == "test" then RefreshTests() return end

    local used
    if view == "players" then
        used = RefreshPlayers()
    elseif raid then
        used = RefreshRaid(raid)
    else
        hp.title:SetText("Loot log")
        hp.subtitle:SetText(Skin.MUTED .. "Loot is recorded automatically when you raid.|r")
        hp.plus:SetText("")
        SetRow(1, "text", { Skin.MUTED .. "Nothing here yet. Try the Test mode tab to see how it works.|r" })
        used = 1
    end
    for i = used + 1, #hp.rows do hp.rows[i]:Hide() end
    hp.detailContent:SetHeight(math.max(1, used) * ROW_H)
end

function ns.RefreshUI()
    Refresh()
    if ns.RefreshMLPanel then ns.RefreshMLPanel() end
end

------------------------------------------------------------------------
-- Settings tab: four small cards in two columns, so everything fits on
-- one screen. Each row: name and a short line on the left, its control
-- on the right.
------------------------------------------------------------------------
local ROLL_TIMES = { 10, 15, 20, 30, 45, 60 }

local function SectionCard(parent, title, sub)
    local card = Skin.Card(parent)
    card.head = Skin.Label(card, title)
    card.head:SetPoint("TOPLEFT", 16, -14)
    if sub then
        card.sub = Skin.Text(card, Skin.FontLabel)
        card.sub:SetPoint("LEFT", card.head, "RIGHT", 8, 0)
        card.sub:SetText(Skin.DIM .. string.upper(sub) .. "|r")
    end
    card.y = -38
    return card
end

-- A row in a section card. controlW: room kept on the right for the control.
local function CardRow(card, label, desc, controlW, height)
    local name = Skin.Text(card)
    name:SetPoint("TOPLEFT", 16, card.y)
    name:SetText(label)
    local d = Skin.Text(card, Skin.FontSmall)
    d:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -4)
    d:SetPoint("RIGHT", card, "RIGHT", -((controlW or 0) + 28), 0)
    d:SetJustifyH("LEFT")
    d:SetText(desc or "")
    local top = card.y
    card.y = card.y - (height or 56)
    return name, d, top
end

local function PlaceControl(card, ctrl, top, dy)
    ctrl:SetPoint("TOPRIGHT", card, "TOPRIGHT", -16, top + (dy or 3))
end

local function CreateSettingsPage(parent)
    local page = CreateFrame("Frame", nil, parent)
    local scroll = Skin.Scroll(page)
    scroll:SetPoint("TOPLEFT", 0, 0)
    scroll:SetPoint("BOTTOMRIGHT", -18, 0)
    local c = CreateFrame("Frame", nil, scroll)
    c:SetSize(700, 420)
    scroll:SetScrollChild(c)
    page.content = c

    -- Left column ------------------------------------------------------
    local rolls = SectionCard(c, "Roll-offs", "raid leader")
    rolls:SetPoint("TOPLEFT", 0, 0)
    rolls:SetPoint("RIGHT", c, "CENTER", -7, 0)
    CardRow(rolls, "Roll time", "How long raiders have to /roll.", 0, 34)
    page.timeChips = {}
    local prev
    for _, s in ipairs(ROLL_TIMES) do
        local chip = Skin.Chip(rolls, s .. "s")
        chip:SetWidth(46)
        if prev then chip:SetPoint("LEFT", prev, "RIGHT", 6, 0) else chip:SetPoint("TOPLEFT", 16, rolls.y) end
        chip:SetScript("OnClick", function() ns.db.rollSeconds = s ns.RefreshUI() end)
        page.timeChips[s] = chip
        prev = chip
    end
    page.timeOther = Skin.Text(rolls, Skin.FontSmall)
    page.timeOther:SetPoint("LEFT", prev, "RIGHT", 10, 0)
    rolls.y = rolls.y - 40
    local _, _, top = CardRow(rolls, "Alt+click to roll off", "Alt+click an item in your bags or the loot window.", 40)
    page.altRoll = Skin.Toggle(rolls, function(on) ns.db.altRoll = on end)
    PlaceControl(rolls, page.altRoll, top)
    rolls:SetHeight(-rolls.y + 4)

    local ml = SectionCard(c, "Master loot", "raid leader")
    ml:SetPoint("TOPLEFT", rolls, "BOTTOMLEFT", 0, -14)
    ml:SetPoint("RIGHT", c, "CENTER", -7, 0)
    _, _, top = CardRow(ml, "Master loot panel", "Roll, Give and DE beside the loot window.", 40)
    page.mlPanel = Skin.Toggle(ml, function(on) ns.db.mlPanel = on end)
    PlaceControl(ml, page.mlPanel, top)
    _, page.de, top = CardRow(ml, "Disenchanter", "", 146)
    local clear = Skin.Button(ml, "Clear", 58, 26, "ghost")
    PlaceControl(ml, clear, top, 5)
    clear:SetScript("OnClick", function() ns.SetDisenchanter(nil) end)
    page.deClear = clear
    local change = Skin.Button(ml, "Change", 80, 26)
    change:SetPoint("RIGHT", clear, "LEFT", -6, 0)
    change:SetScript("OnClick", function()
        if IsInGroup() then ns.PickDisenchanter() else
            print(ns.CHAT .. "join your group first, or type /ba de <name>.")
        end
    end)
    ml:SetHeight(-ml.y + 4)

    local look = SectionCard(c, "Look", "loot frames")
    look:SetPoint("TOPLEFT", ml, "BOTTOMLEFT", 0, -14)
    look:SetPoint("RIGHT", c, "CENTER", -7, 0)
    CardRow(look, "Size", "Roll bar, roll popup, Loot rolls and the roll windows.", 0, 34)
    page.scaleChips = {}
    local prevS
    for _, v in ipairs({ 0.8, 0.9, 1, 1.1, 1.25, 1.4 }) do
        local chip = Skin.Chip(look, math.floor(v * 100 + 0.5) .. "%")
        chip:SetWidth(46)
        if prevS then chip:SetPoint("LEFT", prevS, "RIGHT", 4, 0) else chip:SetPoint("TOPLEFT", 16, look.y) end
        chip:SetScript("OnClick", function()
            ns.db.lootScale = v
            Skin.ApplyLootScale()
            ns.RefreshUI()
        end)
        page.scaleChips[v] = chip
        prevS = chip
    end
    look.y = look.y - 40
    _, _, top = CardRow(look, "Sounds", "A soft chime when there's loot to roll on, and when you win.", 40)
    page.sounds = Skin.Toggle(look, function(on) ns.db.lootSounds = on end)
    PlaceControl(look, page.sounds, top)
    look:SetHeight(-look.y + 4)

    -- Right column -----------------------------------------------------
    local raider = SectionCard(c, "Roll popup", "everyone")
    raider:SetPoint("TOPLEFT", c, "TOP", 7, 0)
    raider:SetPoint("RIGHT", c, "RIGHT", 0, 0)
    _, _, top = CardRow(raider, "Show the roll popup", "The item, a countdown and MS / OS / Pass when a roll-off starts.", 40)
    page.rollPopup = Skin.Toggle(raider, function(on) ns.db.rollPopup = on ns.RefreshUI() end)
    PlaceControl(raider, page.rollPopup, top)
    raider:SetHeight(-raider.y + 4)

    local group = SectionCard(c, "Group loot", "dungeons")
    group:SetPoint("TOPLEFT", raider, "BOTTOMLEFT", 0, -14)
    group:SetPoint("RIGHT", c, "RIGHT", 0, 0)
    _, page.groupDesc, top = CardRow(group, "Need / Greed / Pass rows", "", 116)
    page.groupRolls = Skin.Toggle(group, function(on)
        if on ~= (ns.db.groupRolls ~= false) then
            SlashCmdList.BATON("rolls toggle")
            if not on then page.needsReload = true end
        end
        ns.RefreshUI()
    end)
    PlaceControl(group, page.groupRolls, top)
    page.reload = Skin.Button(group, "Reload", 66, 24, "primary")
    page.reload:SetPoint("RIGHT", page.groupRolls, "LEFT", -10, 0)
    page.reload:SetScript("OnClick", function() ReloadUI() end)
    _, _, top = CardRow(group, "Position", "Show sample rows and drag them where you want.", 100)
    local move = Skin.Button(group, "Move rows", 100, 26)
    PlaceControl(group, move, top, 5)
    move:SetScript("OnClick", function() ns.ToggleSampleRolls() end)
    _, _, top = CardRow(group, "Lock in place", "Stop the roll bar and Loot rolls from being dragged.", 40)
    page.rollsLock = Skin.Toggle(group, function(on) ns.db.rollsLocked = on end)
    PlaceControl(group, page.rollsLock, top)
    _, _, top = CardRow(group, "Loot rolls", "Every roll this run: your pick, who won and the rolls. Only opens when you ask: /loot or here.", 100)
    local openRolls = Skin.Button(group, "Open", 100, 26)
    PlaceControl(group, openRolls, top, 5)
    openRolls:SetScript("OnClick", function() ns.ToggleRollsWindow(true) end)
    group:SetHeight(-group.y + 4)

    local rb = SectionCard(c, "Raid bar", "leader / assist")
    rb:SetPoint("TOPLEFT", group, "BOTTOMLEFT", 0, -14)
    rb:SetPoint("RIGHT", c, "RIGHT", 0, 0)
    _, _, top = CardRow(rb, "Show the raid bar", "Ready check, pull, loot method, target and ground markers.", 40)
    page.raidBar = Skin.Toggle(rb, function(on)
        if on ~= (ns.db.raidBar ~= false) then ns.ToggleRaidBar() end
    end)
    PlaceControl(rb, page.raidBar, top)
    CardRow(rb, "Pull time", "Right-click Pull on the bar to change it there too.", 0, 34)
    page.pullChips = {}
    local prevP
    for _, v in ipairs({ 5, 10, 15 }) do
        local chip = Skin.Chip(rb, v .. "s")
        chip:SetWidth(46)
        if prevP then chip:SetPoint("LEFT", prevP, "RIGHT", 6, 0) else chip:SetPoint("TOPLEFT", 16, rb.y) end
        chip:SetScript("OnClick", function() ns.db.pullSeconds = v if ns.RefreshRaidBar then ns.RefreshRaidBar() end ns.RefreshUI() end)
        page.pullChips[v] = chip
        prevP = chip
    end
    rb.y = rb.y - 40
    rb:SetHeight(-rb.y + 4)

    local keys = SectionCard(c, "Shortcuts")
    keys:SetPoint("TOPLEFT", rb, "BOTTOMLEFT", 0, -14)
    keys:SetPoint("RIGHT", c, "RIGHT", 0, 0)
    local lines = {
        { "/ba", "open this window" },
        { "/ba roll [item]", "roll off an item" },
        { "/loot", "Loot rolls (group loot)" },
        { "/ba de <name>", "set the disenchanter" },
        { "/ba test", "Test mode" },
        { "/ba bar", "raid bar on/off" },
    }
    for _, l in ipairs(lines) do
        local t = Skin.Text(keys, Skin.FontSmall)
        t:SetPoint("TOPLEFT", 16, keys.y)
        t:SetText(Skin.ACCENT .. l[1] .. "|r  " .. l[2])
        keys.y = keys.y - 18
    end
    keys:SetHeight(-keys.y + 10)

    page.cols = { rolls, ml, raider, group, keys, look, rb }
    return page
end

function RefreshSettings()
    local page = hp.settingsPage
    page.content:SetWidth(math.max(600, (win:GetWidth() or DEFAULT_W) - 36 - 18))
    local left = page.cols[1]:GetHeight() + page.cols[2]:GetHeight() + page.cols[6]:GetHeight() + 28
    local right = page.cols[3]:GetHeight() + page.cols[4]:GetHeight() + page.cols[5]:GetHeight() + page.cols[7]:GetHeight() + 42
    page.content:SetHeight(math.max(left, right) + 4)

    local secs = ns.db.rollSeconds or 20
    local listed = false
    for s, chip in pairs(page.timeChips) do chip:SetSelected(s == secs) listed = listed or s == secs end
    page.timeOther:SetText(listed and "" or (Skin.ACCENT .. secs .. "s|r"))
    page.altRoll:SetChecked(ns.db.altRoll ~= false)
    page.rollPopup:SetChecked(ns.db.rollPopup ~= false)
    local rowsOn = ns.db.groupRolls ~= false
    page.groupRolls:SetChecked(rowsOn)
    page.reload:SetShown(page.needsReload and not rowsOn)
    page.groupDesc:SetText(page.needsReload and not rowsOn
        and (Skin.WARN .. "Reload to bring back the game's roll popups.|r")
        or "Small rows instead of the game's roll popups.")
    page.mlPanel:SetChecked(ns.db.mlPanel ~= false)
    page.rollsLock:SetChecked(ns.db.rollsLocked == true)
    local sc = tonumber(ns.db.lootScale) or 1
    for v, chip in pairs(page.scaleChips) do chip:SetSelected(math.abs(v - sc) < 0.01) end
    page.sounds:SetChecked(ns.db.lootSounds ~= false)
    page.raidBar:SetChecked(ns.db.raidBar ~= false)
    local ps = tonumber(ns.db.pullSeconds) or 10
    for v, chip in pairs(page.pullChips) do chip:SetSelected(v == ps) end
    local de = ns.Disenchanter and ns.Disenchanter()
    if de then
        local _, class = UnitClass(de)
        page.de:SetText("DE items go to " .. ns.ColorName(de, class))
    else
        page.de:SetText(Skin.WARN .. "Not set.|r DE items need someone to go to.")
    end
    page.deClear:SetEnabled(de ~= nil)
end

------------------------------------------------------------------------
-- Test mode tab: one card per situation. Each says who it's for, what
-- happens, and shows whether it's running; Start becomes Stop while it is.
------------------------------------------------------------------------
local function TestNight()
    for _, r in pairs(ns.db.raids) do if r.test then return r end end
end

local SCENARIOS = {
    { key = "ml", tag = "Master looter", title = "Raid roll-off", icon = "Interface\\GroupFrame\\UI-Group-MasterLooter",
      desc = "You're the master looter. A pretend boss corpse opens with the master loot panel. Click Roll on an epic: six test raiders /roll (join in with /roll or /roll 99), then Award hands it to the winner. Give and DE work too, and greens go in one click.",
      start = function() ns.TestMasterLoot() end,
      stop = function()
          if ns.TestRollState and ns.TestRollState() then ns.CancelRoll() end
          ns.EndTestMasterLoot()
      end,
      status = function()
          local cur = ns.TestRollState and ns.TestRollState()
          if cur then
              local left = math.ceil((cur.ends or 0) - GetTime())
              return cur.closed and "Rolls closed · click Award" or ("Rolling · " .. math.max(0, left) .. "s left")
          end
          local n = ns.TestMLState and ns.TestMLState()
          if not n then return end
          return n > 0 and (n .. " item" .. (n == 1 and "" or "s") .. " on the corpse") or "Corpse empty · close to finish"
      end },
    { key = "popup", tag = "Raider", title = "Raid roll popup", icon = "Interface\\Buttons\\UI-GroupLoot-Dice-Up",
      desc = "What your raiders see. A pretend master looter starts a roll-off: the popup shows the item and a timer. Roll MS or OS from it, and the winner is called after 15s.",
      start = function() ns.TestPopup() end, stop = function() ns.StopTestPopup() end,
      status = function()
          local st = ns.TestPopupState and ns.TestPopupState()
          if not st then return end
          return st.rolledValue and "Rolled · waiting for the winner" or ("Roll now · " .. math.max(0, math.ceil(st.ends - GetTime())) .. "s left")
      end,
      blocked = function() return ns.db.rollPopup == false and "The roll popup is off." end,
      unblock = function() ns.db.rollPopup = true ns.RefreshUI() end },
    { key = "group", tag = "Dungeon", title = "Need / Greed / Pass", icon = "Interface\\Buttons\\UI-GroupLoot-Coin-Up",
      desc = "Group loot. Three drops come up on the roll bar, one you can't Need. Pick on each; when the rolls finish, Loot rolls opens with who won and everyone's rolls.",
      start = function() ns.TestGroupLoot() end, stop = function() ns.StopTestGroupLoot() end,
      status = function()
          local n, left = 0, 0
          if ns.TestGroupState then n, left = ns.TestGroupState() end
          if n == 0 then return end
          return n .. " to roll on · " .. math.max(0, math.ceil(left)) .. "s left"
      end },
}

-- Three cards side by side across the grid
local function LayoutTestCards(page)
    local w = page.grid:GetWidth()
    if type(w) ~= "number" or w <= 0 then w = (win and win:GetWidth() or DEFAULT_W) - 36 end
    local cw = math.floor((w - 28) / 3)
    for i, card in ipairs(page.cards) do
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", page.grid, "TOPLEFT", (i - 1) * (cw + 14), 0)
        card:SetPoint("BOTTOM", page.grid, "BOTTOM", 0, 0)
        card:SetWidth(cw)
    end
end

local function CreateTestPage(parent)
    local page = CreateFrame("Frame", nil, parent)

    -- Banner: what test mode is, and the results
    local banner = Skin.Card(page)
    banner:SetPoint("TOPLEFT")
    banner:SetPoint("TOPRIGHT")
    banner:SetHeight(64)
    local head = Skin.Text(banner, Skin.FontLarge)
    head:SetPoint("TOPLEFT", 16, -14)
    head:SetText("Practise every loot situation on your own")
    local sub = Skin.Text(banner, Skin.FontSmall)
    sub:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -6)
    sub:SetText("Nothing goes to chat. Results land in the " .. Skin.ACCENT .. "Test mode|r night of the loot log.")
    page.clear = Skin.Button(banner, "Clear", 70, 28, "danger")
    page.clear:SetPoint("RIGHT", -16, 0)
    page.clear:SetScript("OnClick", function() ns.ClearTestData() end)
    page.view = Skin.Button(banner, "View results", 120, 28)
    page.view:SetPoint("RIGHT", page.clear, "LEFT", -8, 0)
    page.view:SetScript("OnClick", function()
        local night = TestNight()
        if night then selectedId = night.id view = "raids" Refresh() end
    end)
    page.count = Skin.Text(banner, Skin.FontSmall)
    page.count:SetPoint("RIGHT", page.view, "LEFT", -14, 0)

    -- 2 x 2 scenario cards
    local grid = CreateFrame("Frame", nil, page)
    grid:SetPoint("TOPLEFT", banner, "BOTTOMLEFT", 0, -14)
    grid:SetPoint("BOTTOMRIGHT")
    page.cards = {}
    page.grid = grid
    for i, sc in ipairs(SCENARIOS) do
        local card = Skin.Card(grid)
        card.sc = sc
        local icon = card:CreateTexture(nil, "ARTWORK")
        icon:SetSize(34, 34)
        icon:SetPoint("TOPLEFT", 16, -16)
        icon:SetTexture(sc.icon)
        card.tag = Skin.Label(card, sc.tag)
        card.tag:SetPoint("TOPLEFT", icon, "TOPRIGHT", 12, -2)
        card.tag:SetTextColor(Skin.C.accent[1], Skin.C.accent[2], Skin.C.accent[3])
        card.title = Skin.Text(card, Skin.FontLarge)
        card.title:SetPoint("TOPLEFT", card.tag, "BOTTOMLEFT", 0, -5)
        card.title:SetText(sc.title)
        card.desc = Skin.Text(card, Skin.FontSmall)
        card.desc:SetPoint("TOPLEFT", icon, "BOTTOMLEFT", 0, -12)
        card.desc:SetPoint("RIGHT", card, "RIGHT", -16, 0)
        card.desc:SetJustifyH("LEFT")
        card.desc:SetJustifyV("TOP")
        card.desc:SetText(sc.desc)
        card.btn = Skin.Button(card, "Start", 84, 28, "primary")
        card.btn:SetPoint("BOTTOMRIGHT", -14, 14)
        card.stop = Skin.Button(card, "Stop", 84, 28)
        card.stop:SetPoint("BOTTOMRIGHT", -14, 14)
        card.stop:SetScript("OnClick", function() sc.stop() RefreshTests() end)
        card.status = Skin.Text(card, Skin.FontSmall)
        card.status:SetPoint("LEFT", card, "BOTTOMLEFT", 16, 28)
        card.status:SetPoint("RIGHT", card.btn, "LEFT", -10, 0)
        card.status:SetWordWrap(false)
        card.dot = card:CreateTexture(nil, "OVERLAY")
        card.dot:SetSize(8, 8)
        card.dot:SetPoint("TOPRIGHT", -16, -18)
        card.dot:SetColorTexture(0.357, 0.839, 0.541, 1)
        card.btn:SetScript("OnClick", function()
            local why = sc.blocked and sc.blocked()
            if why then sc.unblock() else sc.start() end
            RefreshTests()
        end)
        page.cards[i] = card
    end

    -- Keep the running / time-left lines fresh while the tab is open
    local acc = 0
    page:SetScript("OnUpdate", function(_, dt)
        acc = acc + dt
        if acc >= 0.5 then acc = 0 RefreshTests() end
    end)
    return page
end

function RefreshTests()
    local page = hp.testPage
    if not page or not page:IsShown() then return end
    LayoutTestCards(page)
    local night = TestNight()
    local n = night and #night.loot or 0
    page.count:SetText(n > 0 and (n .. " result" .. (n == 1 and "" or "s")) or (Skin.DIM .. "No results yet|r"))
    page.view:SetEnabled(n > 0)
    page.clear:SetEnabled(night ~= nil)
    for _, card in ipairs(page.cards) do
        local sc = card.sc
        local running = sc.status()
        local blocked = not running and sc.blocked and sc.blocked()
        card.dot:SetShown(running ~= nil)
        card.btn:SetShown(not running)
        card.stop:SetShown(running ~= nil)
        card.btn:SetText(blocked and "Turn on" or "Start")
        if running then
            card.status:SetText(Skin.GOOD .. running .. "|r")
        elseif blocked then
            card.status:SetText(Skin.WARN .. blocked .. "|r")
        else
            card.status:SetText(Skin.DIM .. "Ready|r")
        end
    end
end

------------------------------------------------------------------------
-- Window
------------------------------------------------------------------------
local function CreateWindow()
    local size = ns.db.size or { DEFAULT_W, DEFAULT_H }
    win = Skin.Window("BatonFrame", size[1], size[2], "Baton")
    local p = ns.db.point
    if p then win:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else win:SetPoint("CENTER") end
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local a, _, b, x, y = self:GetPoint()
        ns.db.point = { a, b, x, y }
    end)
    if ns.db.scale then win:SetScale(ns.db.scale) end
    Skin.ResizeGrip(win, 780, 480, 1600, 1100, function(w, h)
        ns.db.size = { math.floor(w), math.floor(h) }
    end)
    win:SetScript("OnSizeChanged", function() if win:IsShown() then Refresh() end end)

    -- Tabs along the header, their gold underline sitting on the divider
    hp.tabs = {}
    local prevTab
    for _, t in ipairs({ { "raids", "Loot log" }, { "players", "Attendance" }, { "settings", "Settings" }, { "test", "Test mode" } }) do
        local tab = Skin.Tab(win, t[2])
        if prevTab then tab:SetPoint("LEFT", prevTab, "RIGHT", 2, 0) else tab:SetPoint("TOPLEFT", win.title, "TOPRIGHT", 28, 7) end
        tab:SetScript("OnClick", function() view = t[1] Refresh() end)
        tab.view = t[1]
        hp.tabs[#hp.tabs + 1] = tab
        prevTab = tab
    end

    local divider = Skin.Divider(win)
    divider:SetPoint("TOPLEFT", 1, -52)
    divider:SetPoint("TOPRIGHT", -1, -52)

    -- Left: raid nights
    local listLabel = Skin.Label(win, "Raid nights")
    hp.listLabel = listLabel
    listLabel:SetPoint("TOPLEFT", 18, -68)
    local listCard = Skin.Card(win)
    listCard:SetPoint("TOPLEFT", 18, -84)
    listCard:SetPoint("BOTTOMLEFT", 18, 16)
    listCard:SetWidth(268)
    hp.listCard = listCard
    local listScroll = Skin.Scroll(listCard)
    listScroll:SetPoint("TOPLEFT", 4, -4)
    listScroll:SetPoint("BOTTOMRIGHT", -22, 4)
    hp.listContent = CreateFrame("Frame", nil, listScroll)
    hp.listContent:SetSize(240, 1)
    listScroll:SetScrollChild(hp.listContent)
    hp.empty = Skin.Text(win, Skin.FontSmall)
    hp.empty:SetPoint("TOPLEFT", listScroll, "TOPLEFT", 8, -8)
    hp.empty:SetWidth(230)
    hp.empty:SetJustifyH("LEFT")
    hp.empty:SetText("No raids yet. Baton starts recording when you enter a raid with your raid group.")


    -- Right: the night
    local right = 304
    hp.title = Skin.Text(win, Skin.FontTitle)
    hp.title:SetPoint("RIGHT", win, "RIGHT", -230, 0)
    hp.title:SetJustifyH("LEFT")
    hp.title:SetWordWrap(false)
    hp.subtitle = Skin.Text(win, Skin.FontSmall)
    hp.subtitle:SetPoint("TOPLEFT", hp.title, "BOTTOMLEFT", 0, -6)
    hp.subtitle:SetPoint("RIGHT", win, "RIGHT", -18, 0)
    hp.subtitle:SetJustifyH("LEFT")

    hp.chips = {}
    local last
    for _, q in ipairs({ 2, 3, 4 }) do -- right to left: All, Rare+, Epic+
        local chip = Skin.Chip(win, q == 4 and "Epic+" or (q == 3 and "Rare+" or "All"))
        if last then chip:SetPoint("RIGHT", last, "LEFT", -6, 0) else chip:SetPoint("TOPRIGHT", -18, -66) end
        chip:SetScript("OnClick", function() ns.db.lootFilter = q Refresh() end)
        hp.chips[q] = chip
        last = chip
    end

    hp.plus = Skin.Text(win, Skin.FontSmall)
    hp.plus:SetPoint("TOPLEFT", hp.subtitle, "BOTTOMLEFT", 0, -10)
    hp.plus:SetPoint("RIGHT", win, "RIGHT", -18, 0)
    hp.plus:SetJustifyH("LEFT")
    hp.plus:SetWordWrap(false)

    local card = Skin.Card(win)
    hp.card = card
    hp.settingsPage = CreateSettingsPage(win)
    hp.settingsPage:SetPoint("TOPLEFT", 18, -68)
    hp.settingsPage:SetPoint("BOTTOMRIGHT", -18, 16)
    hp.settingsPage:Hide()
    hp.testPage = CreateTestPage(win)
    hp.testPage:SetPoint("TOPLEFT", 18, -68)
    hp.testPage:SetPoint("BOTTOMRIGHT", -18, 16)
    hp.testPage:Hide()
    hp.detailScroll = Skin.Scroll(card)
    hp.detailScroll:SetPoint("TOPLEFT", 4, -4)
    hp.detailScroll:SetPoint("BOTTOMRIGHT", -22, 4)
    hp.detailContent = CreateFrame("Frame", nil, hp.detailScroll)
    hp.detailContent:SetSize(600, 1)
    hp.detailScroll:SetScrollChild(hp.detailContent)

    -- Players: search box, and the panel with one player's loot
    local sb = CreateFrame("EditBox", nil, win, "BackdropTemplate")
    sb:SetSize(170, 24)
    sb:SetPoint("TOPRIGHT", -18, -101)
    sb:SetAutoFocus(false)
    sb:SetFontObject(Skin.FontNormal)
    sb:SetTextInsets(8, 8, 0, 0)
    Skin.Backdrop(sb, Skin.C.surface2, Skin.C.border)
    sb.hint = Skin.Text(sb, Skin.FontSmall)
    sb.hint:SetPoint("LEFT", 8, 0)
    sb.hint:SetText(Skin.DIM .. "Search players…|r")
    sb:SetScript("OnTextChanged", function(self)
        self.hint:SetShown((self:GetText() or "") == "")
        if view == "players" then Refresh() end
    end)
    sb:SetScript("OnEscapePressed", function(self) self:SetText("") self:ClearFocus() end)
    sb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    sb:Hide()
    hp.psearch = sb

    local side = Skin.Card(win)
    side:SetPoint("TOPLEFT", card, "TOPRIGHT", 10, 0)
    side:SetPoint("BOTTOMRIGHT", -18, 16)
    side.name = Skin.Text(side, Skin.FontLarge)
    side.name:SetPoint("TOPLEFT", 12, -12)
    side.name:SetPoint("RIGHT", -12, 0)
    side.name:SetJustifyH("LEFT")
    side.sub = Skin.Text(side, Skin.FontSmall)
    side.sub:SetPoint("TOPLEFT", side.name, "BOTTOMLEFT", 0, -4)
    side.sub:SetPoint("RIGHT", -12, 0)
    side.sub:SetJustifyH("LEFT")
    side.sub:SetWordWrap(true)
    local ss = Skin.Scroll(side)
    ss:SetPoint("TOPLEFT", 8, -52)
    ss:SetPoint("BOTTOMRIGHT", -22, 8)
    local sc = CreateFrame("Frame", nil, ss)
    sc:SetSize(190, 1)
    ss:SetScrollChild(sc)
    side.sc, side.lines = sc, {}
    side:Hide()
    hp.pside = side

    -- Bottom right: the one main action, and the rest in "..."
    hp.moreBtn = Skin.Button(win, "...", 40, 32)
    hp.moreBtn:SetPoint("BOTTOMRIGHT", -22, 16)
    hp.moreBtn:SetScript("OnClick", function(self)
        local raid = selectedId and ns.db.raids[selectedId]
        if not raid then return end
        Skin.Menu(self, {
            { text = "Export data", fn = function()
                ns.ShowExport(ns.ExportRaid(raid), "Export: " .. raid.date .. " " .. raid.instance,
                    "This night's loot as plain data, one line per item. Ctrl+C (Cmd+C on Mac) to copy.")
            end },
            { text = "Delete this night", style = "danger", fn = function()
                local dialog = StaticPopup_Show("BATON_DELETE_RAID", raid.date .. " " .. raid.instance)
                if dialog then dialog.data = { id = raid.id } end
            end },
        })
    end)
    hp.discordBtn = Skin.Button(win, "Loot for Discord", 160, 32, "primary")
    hp.discordBtn:SetPoint("RIGHT", hp.moreBtn, "LEFT", -8, 0)
    hp.discordBtn:SetScript("OnClick", function()
        local raid = selectedId and ns.db.raids[selectedId]
        if not raid then return end
        ns.ShowExport(ns.DiscordLootLog(raid, 2), "Loot log: " .. raid.date .. " " .. raid.instance,
            "Copy with Ctrl+C (Cmd+C on Mac) and paste into Discord. Long logs come in parts: paste each one.")
    end)
    hp.cardBtn = Skin.Button(win, "Loot card", 110, 32)
    hp.cardBtn:SetPoint("RIGHT", hp.discordBtn, "LEFT", -8, 0)
    hp.cardBtn:SetScript("OnClick", function()
        if selectedId then ns.ShowLootCard(selectedId) end
    end)
    Skin.Tooltip(hp.cardBtn, "Loot card", "This night's loot as a clean picture: screenshot it and paste it into Discord.")
    Skin.Tooltip(hp.discordBtn, "Loot for Discord", "Every drop from green up, grouped by boss and trash, with who got it, how they won it and Wowhead links. Ready to paste into a Discord channel.")

    win:SetScript("OnShow", Refresh)
end

function ns.SelectedRaidId() return selectedId end

function ns.ToggleWindow()
    -- A new window starts out shown, so the first toggle used to hide it
    -- straight away and /baton needed typing twice
    if not win then
        CreateWindow()
        win:Hide()
    end
    if win:IsShown() then win:Hide() else win:Show() end
end

function ns.ShowSettings(tab)
    if not win then CreateWindow() end
    view = tab or "settings"
    win:Show()
    Refresh()
end

function ns.ShowTests() ns.ShowSettings("test") end

function ns.ShowWindow()
    if not win then CreateWindow() end
    win:Show()
    Refresh()
end
