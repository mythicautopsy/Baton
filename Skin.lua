-- Baton: the visual style. Flat dark surfaces, 1px borders, one gold accent,
-- quiet text colours. Every frame in Baton is built from these pieces so the
-- whole addon looks the same.

local _, ns = ...

local Skin = {}
ns.Skin = Skin

local WHITE = "Interface\\Buttons\\WHITE8x8"

-- Palette
Skin.C = {
    bg       = { 0.067, 0.071, 0.090, 0.97 }, -- window
    surface  = { 0.102, 0.110, 0.137, 1 },    -- cards, inputs
    surface2 = { 0.137, 0.145, 0.180, 1 },    -- buttons
    hover    = { 0.180, 0.188, 0.231, 1 },
    border   = { 0.196, 0.208, 0.255, 1 },
    accent   = { 0.851, 0.663, 0.294, 1 },    -- gold
    accentHi = { 0.925, 0.745, 0.384, 1 },
    text     = { 0.925, 0.929, 0.945, 1 },
    muted    = { 0.580, 0.600, 0.659, 1 },
    danger   = { 0.941, 0.392, 0.431, 1 },
}

-- Colour codes for text
Skin.GOOD = "|cff5bd68a"
Skin.BAD = "|cfff0646e"
Skin.WARN = "|cffe6b450"
Skin.MUTED = "|cff9499a8"
Skin.DIM = "|cff5c6070"
Skin.ACCENT = "|cffd9a94b"
Skin.INFO = "|cff8fa8ff"

------------------------------------------------------------------------
-- Fonts
------------------------------------------------------------------------
local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local function MakeFont(name, size, r, g, b, flags)
    local f = _G[name] or CreateFont(name)
    f:SetFont(FONT, size, flags or "")
    f:SetTextColor(r, g, b)
    f:SetShadowOffset(0, 0)
    return f
end
Skin.FontTitle = MakeFont("BatonFontTitle", 17, 0.925, 0.929, 0.945)
Skin.FontNormal = MakeFont("BatonFontNormal", 13, 0.925, 0.929, 0.945)
Skin.FontSmall = MakeFont("BatonFontSmall", 11, 0.580, 0.600, 0.659)
Skin.FontLabel = MakeFont("BatonFontLabel", 10, 0.580, 0.600, 0.659)
Skin.FontButton = MakeFont("BatonFontButton", 12, 0.925, 0.929, 0.945)
Skin.FontButtonDark = MakeFont("BatonFontButtonDark", 12, 0.090, 0.075, 0.050)
Skin.FontDisabled = MakeFont("BatonFontDisabled", 12, 0.36, 0.38, 0.44)
Skin.FontLarge = MakeFont("BatonFontLarge", 14, 0.925, 0.929, 0.945)

function Skin.Text(parent, font, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    fs:SetFontObject(font or Skin.FontNormal)
    fs:SetJustifyH("LEFT")
    return fs
end

------------------------------------------------------------------------
-- Surfaces
------------------------------------------------------------------------
function Skin.Backdrop(frame, bg, border)
    if not frame.SetBackdrop then Mixin(frame, BackdropTemplateMixin) end
    frame:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    local b = bg or Skin.C.bg
    local e = border or Skin.C.border
    frame:SetBackdropColor(b[1], b[2], b[3], b[4] or 1)
    frame:SetBackdropBorderColor(e[1], e[2], e[3], e[4] or 1)
end

-- A card: slightly lighter surface with a border
function Skin.Card(parent)
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    Skin.Backdrop(f, Skin.C.surface, Skin.C.border)
    return f
end

-- Small uppercase section label
function Skin.Label(parent, text)
    local fs = Skin.Text(parent, Skin.FontLabel)
    fs:SetText(string.upper(text))
    return fs
end

-- Thin horizontal line
function Skin.Divider(parent)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetColorTexture(Skin.C.border[1], Skin.C.border[2], Skin.C.border[3], 1)
    t:SetHeight(1)
    return t
end

-- Row background with hover and selected states
function Skin.RowBackground(row, index)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(1, 1, 1, (index and index % 2 == 0) and 0.025 or 0)
    row.hl = row:CreateTexture(nil, "HIGHLIGHT")
    row.hl:SetAllPoints()
    row.hl:SetColorTexture(1, 1, 1, 0.05)
end

function Skin.Selection(row)
    local sel = CreateFrame("Frame", nil, row)
    sel:SetAllPoints()
    sel.fill = sel:CreateTexture(nil, "BORDER")
    sel.fill:SetAllPoints()
    sel.fill:SetColorTexture(Skin.C.accent[1], Skin.C.accent[2], Skin.C.accent[3], 0.12)
    sel.bar = sel:CreateTexture(nil, "ARTWORK")
    sel.bar:SetPoint("TOPLEFT")
    sel.bar:SetPoint("BOTTOMLEFT")
    sel.bar:SetWidth(2)
    sel.bar:SetColorTexture(Skin.C.accent[1], Skin.C.accent[2], Skin.C.accent[3], 1)
    sel:Hide()
    return sel
end

------------------------------------------------------------------------
-- Buttons. style: "primary" (gold), "default", "ghost" (no fill), "danger"
------------------------------------------------------------------------
local function Paint(b)
    local C = Skin.C
    local fill, edge
    if not b:IsEnabled() then
        fill, edge = C.surface, C.border
    elseif b.style == "primary" then
        fill = b.hovered and C.accentHi or C.accent
        edge = fill
    elseif b.style == "ghost" then
        fill = b.hovered and C.hover or { 0, 0, 0, 0 }
        edge = b.hovered and C.border or { 0, 0, 0, 0 }
    else
        fill = b.hovered and C.hover or C.surface2
        edge = C.border
    end
    b:SetBackdropColor(fill[1], fill[2], fill[3], fill[4] or 1)
    b:SetBackdropBorderColor(edge[1], edge[2], edge[3], edge[4] or 1)
end

function Skin.Button(parent, text, w, h, style)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(w or 120, h or 28)
    Skin.Backdrop(b)
    b.style = style or "default"
    local fs = b:CreateFontString(nil, "OVERLAY")
    fs:SetPoint("CENTER")
    b:SetFontString(fs)
    if b.style == "primary" then
        b:SetNormalFontObject(Skin.FontButtonDark)
        b:SetHighlightFontObject(Skin.FontButtonDark)
    else
        b:SetNormalFontObject(Skin.FontButton)
        b:SetHighlightFontObject(Skin.FontButton)
    end
    b:SetDisabledFontObject(Skin.FontDisabled)
    b:SetText(text or "")
    if b.style == "danger" then fs:SetTextColor(Skin.C.danger[1], Skin.C.danger[2], Skin.C.danger[3]) end
    b:HookScript("OnEnter", function(self) self.hovered = true; Paint(self) end)
    b:HookScript("OnLeave", function(self) self.hovered = false; Paint(self) end)
    b:HookScript("OnEnable", Paint)
    b:HookScript("OnDisable", Paint)
    Paint(b)
    return b
end

-- Small square close button with an ×
function Skin.CloseButton(parent)
    local b = Skin.Button(parent, "×", 26, 26, "ghost")
    b:GetFontString():SetFontObject(Skin.FontTitle)
    b:SetScript("OnClick", function() parent:Hide() end)
    return b
end

------------------------------------------------------------------------
-- Tabs: text with a gold underline when selected
------------------------------------------------------------------------
function Skin.Tab(parent, text)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(30)
    local fs = b:CreateFontString(nil, "OVERLAY")
    fs:SetFontObject(Skin.FontLarge)
    fs:SetPoint("CENTER", 0, 1)
    b:SetFontString(fs)
    b:SetText(text)
    b:SetWidth(fs:GetStringWidth() + 28)
    b.line = b:CreateTexture(nil, "ARTWORK")
    b.line:SetPoint("BOTTOMLEFT", 10, 0)
    b.line:SetPoint("BOTTOMRIGHT", -10, 0)
    b.line:SetHeight(2)
    b.line:SetColorTexture(Skin.C.accent[1], Skin.C.accent[2], Skin.C.accent[3], 1)
    function b:SetSelected(on)
        self.selected = on
        self.line:SetShown(on)
        local c = on and Skin.C.text or Skin.C.muted
        fs:SetTextColor(c[1], c[2], c[3])
    end
    b:SetScript("OnEnter", function(self) if not self.selected then fs:SetTextColor(0.8, 0.82, 0.88) end end)
    b:SetScript("OnLeave", function(self) self:SetSelected(self.selected) end)
    b:SetSelected(false)
    return b
end

------------------------------------------------------------------------
-- Scroll frame: the slim modern scrollbar when the game has it
------------------------------------------------------------------------
function Skin.Scroll(parent)
    local ok, scroll = pcall(CreateFrame, "ScrollFrame", nil, parent, "ScrollFrameTemplate")
    if not ok or not scroll then
        scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    end
    return scroll
end

-- A multi-line text input inside a dark well
function Skin.TextArea(parent)
    local well = Skin.Card(parent)
    Skin.Backdrop(well, { 0.047, 0.051, 0.067, 1 }, Skin.C.border)
    local scroll = Skin.Scroll(well)
    scroll:SetPoint("TOPLEFT", 8, -8)
    scroll:SetPoint("BOTTOMRIGHT", -26, 8)
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetFontObject(Skin.FontNormal)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(0)
    edit:SetTextInsets(2, 2, 2, 2)
    edit:SetScript("OnEscapePressed", edit.ClearFocus)
    scroll:SetScrollChild(edit)
    scroll:SetScript("OnSizeChanged", function(self, w) edit:SetWidth(w) end)
    well:EnableMouse(true)
    well:SetScript("OnMouseDown", function() edit:SetFocus() end)
    well.edit, well.scroll = edit, scroll
    edit:HookScript("OnEditFocusGained", function()
        well:SetBackdropBorderColor(Skin.C.accent[1], Skin.C.accent[2], Skin.C.accent[3], 0.8)
    end)
    edit:HookScript("OnEditFocusLost", function()
        well:SetBackdropBorderColor(Skin.C.border[1], Skin.C.border[2], Skin.C.border[3], 1)
    end)
    return well
end

------------------------------------------------------------------------
-- Window: dark panel, title, close button, draggable
------------------------------------------------------------------------
-- Loot frames sit above other windows and addon UI (but below
-- Baton's own confirm boxes, menus and tooltips), and come to the front
-- whenever they appear.
-- A quick fade-in whenever the frame appears
function Skin.FadeIn(f)
    if f.batonFade or not f.CreateAnimationGroup then return f end
    local ag = f:CreateAnimationGroup()
    if not ag or not ag.CreateAnimation then return f end
    local a = ag:CreateAnimation("Alpha")
    if a and a.SetFromAlpha then
        a:SetFromAlpha(0)
        a:SetToAlpha(1)
        a:SetDuration(0.15)
        if a.SetSmoothing then a:SetSmoothing("OUT") end
    end
    f.batonFade = ag
    f:HookScript("OnShow", function(self) if self.batonFade and self.batonFade.Play then self.batonFade:Stop() self.batonFade:Play() end end)
    return f
end

-- Pin a frame by its top-left corner (so it grows downward); returns the
-- position to save
function Skin.Pin(f)
    local l, t = f:GetLeft(), f:GetTop()
    if type(l) ~= "number" or type(t) ~= "number" then return end
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
    return { "TOPLEFT", "BOTTOMLEFT", l, t }
end

-- Loot frames: above other windows, fade in, and share one size setting.
-- saveKey: the ns.db key that holds the frame's pinned position, if any.
Skin.lootFrames = {}
function Skin.LootLayer(f, saveKey)
    -- Loot frames are time-critical: Escape (closing a whisper, the map,
    -- another addon's window) must never hide them. Only their own close
    -- buttons do. Skin.Window put named windows on the Escape list, so take
    -- them off it again.
    local name = f.GetName and f:GetName()
    if name and UISpecialFrames then
        for i = #UISpecialFrames, 1, -1 do
            if UISpecialFrames[i] == name then table.remove(UISpecialFrames, i) end
        end
    end
    f:SetFrameStrata("FULLSCREEN")
    if f.SetToplevel then f:SetToplevel(true) end
    f:HookScript("OnShow", function(self) if self.Raise then self:Raise() end end)
    f.batonSaveKey = saveKey
    Skin.lootFrames[#Skin.lootFrames + 1] = f
    local s = ns.db and tonumber(ns.db.lootScale) or 1
    if f.SetScale then f:SetScale(s) end
    Skin.FadeIn(f)
    return f
end

-- Place a loot window to the right of the last one showing, in this order:
-- the game's loot window, the master loot panel, the roll window, the player
-- picker. Each new one lines up beside the others instead of on top.
local CHAIN = { "LootFrame", "BatonMLFrame", "BatonRollFrame", "BatonPlayerPicker" }
function Skin.PlaceBeside(f, upTo)
    local anchor
    for _, name in ipairs(CHAIN) do
        if name == upTo then break end
        local o = _G[name]
        if o and o ~= f and o.IsShown and o:IsShown() then anchor = o end
    end
    f:ClearAllPoints()
    if f.SetClampedToScreen then f:SetClampedToScreen(true) end
    if anchor then
        f:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 8, 0)
        return true
    end
    return false
end

-- Put a small confirm box right under the window it belongs to
function Skin.PlaceUnder(f, owner)
    f:ClearAllPoints()
    if f.SetClampedToScreen then f:SetClampedToScreen(true) end
    if owner and owner.IsShown and owner:IsShown() then
        f:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -8)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    end
end

-- Apply the "Size" setting to every loot frame, keeping pinned ones in place
function Skin.ApplyLootScale()
    local s = ns.db and tonumber(ns.db.lootScale) or 1
    for _, f in ipairs(Skin.lootFrames) do
        local old = f:GetScale()
        -- The raid bar holds secure buttons: it can't be resized in combat
        local locked = InCombatLockdown() and f.IsProtected and f:IsProtected()
        if not locked and type(old) == "number" and old ~= s then
            local l, t = f:GetLeft(), f:GetTop()
            f:SetScale(s)
            if f.batonSaveKey and type(l) == "number" and type(t) == "number" then
                local x, y = l * old / s, t * old / s
                f:ClearAllPoints()
                f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
                ns.db[f.batonSaveKey] = { "TOPLEFT", "BOTTOMLEFT", x, y }
            end
        end
    end
end

-- Soft sounds: "start" when there's something to roll on, "win" when you win
local lastSound = 0
function Skin.Sound(kind)
    if not ns.db or ns.db.lootSounds == false or not PlaySound or not SOUNDKIT then return end
    if kind == "start" and GetTime() - lastSound < 2 then return end -- one chime per batch
    lastSound = GetTime()
    -- Roll starts: the loot window's coin jingle; you win: the epic loot sound
    local id = kind == "win" and (SOUNDKIT.UI_EPICLOOT_TOAST or SOUNDKIT.LEVELUP)
        or (SOUNDKIT.LOOT_WINDOW_COIN_SOUND or SOUNDKIT.IG_BACKPACK_COIN_SELECT or SOUNDKIT.IG_BACKPACK_OPEN)
    if type(id) == "number" then pcall(PlaySound, id, "SFX") end
end

-- Class icon for a class token ("HUNTER"), or nil
function Skin.ClassIcon(tex, class)
    local c = class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
    if not c then tex:Hide() return end
    tex:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES")
    tex:SetTexCoord(c[1], c[2], c[3], c[4])
    tex:Show()
end

-- A small tag like "+1" or "TIE"
function Skin.Tag(parent, text, rgb)
    local t = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    t:SetSize(26, 14)
    Skin.Backdrop(t, { rgb[1], rgb[2], rgb[3], 0.18 }, { rgb[1], rgb[2], rgb[3], 0.7 })
    t.text = t:CreateFontString(nil, "OVERLAY")
    t.text:SetFontObject(Skin.FontLabel)
    t.text:SetPoint("CENTER", 0, 0)
    t.text:SetTextColor(rgb[1], rgb[2], rgb[3])
    t.text:SetText(text)
    function t:SetLabel(s)
        self.text:SetText(s)
        self:SetWidth(math.max(22, math.ceil(self.text:GetStringWidth() or 16) + 10))
    end
    return t
end

function Skin.Window(name, w, h, titleText)
    local win = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    win:SetSize(w, h)
    Skin.Backdrop(win, Skin.C.bg, Skin.C.border)
    win:SetFrameStrata("DIALOG")
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", win.StopMovingOrSizing)
    if name then tinsert(UISpecialFrames, name) end
    -- gold hairline across the top
    local top = win:CreateTexture(nil, "ARTWORK")
    top:SetPoint("TOPLEFT", 1, -1)
    top:SetPoint("TOPRIGHT", -1, -1)
    top:SetHeight(2)
    top:SetColorTexture(Skin.C.accent[1], Skin.C.accent[2], Skin.C.accent[3], 1)
    win.title = Skin.Text(win, Skin.FontTitle)
    win.title:SetPoint("TOPLEFT", 18, -16)
    win.title:SetText(titleText or "")
    win.close = Skin.CloseButton(win)
    win.close:SetPoint("TOPRIGHT", -8, -8)
    return win
end

-- Tooltip helper
function Skin.Tooltip(frame, title, line)
    frame:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(title, 1, 1, 1)
        if line then GameTooltip:AddLine(line, 0.75, 0.77, 0.82, true) end
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", GameTooltip_Hide)
end

------------------------------------------------------------------------
-- Chip: a small pill that toggles (filters, quick choices)
------------------------------------------------------------------------
function Skin.Chip(parent, text)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetHeight(22)
    local fs = b:CreateFontString(nil, "OVERLAY")
    fs:SetFontObject(Skin.FontSmall)
    fs:SetPoint("CENTER")
    b:SetFontString(fs)
    b:SetText(text)
    b:SetWidth(fs:GetStringWidth() + 22)
    function b:SetSelected(on)
        self.selected = on
        local C = Skin.C
        if on then
            Skin.Backdrop(self, { C.accent[1], C.accent[2], C.accent[3], 0.16 }, C.accent)
            fs:SetTextColor(C.accentHi[1], C.accentHi[2], C.accentHi[3])
        else
            Skin.Backdrop(self, self.hovered and C.hover or C.surface, C.border)
            fs:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
        end
    end
    b:SetScript("OnEnter", function(self) self.hovered = true self:SetSelected(self.selected) end)
    b:SetScript("OnLeave", function(self) self.hovered = false self:SetSelected(self.selected) end)
    b:SetSelected(false)
    return b
end

------------------------------------------------------------------------
-- Item icon with a 1px border in the item's quality colour
------------------------------------------------------------------------
local QUALITY_RGB = {
    [0] = { 0.62, 0.62, 0.62 }, [1] = { 0.9, 0.9, 0.9 }, [2] = { 0.12, 1, 0 }, [3] = { 0, 0.44, 0.87 },
    [4] = { 0.64, 0.21, 0.93 }, [5] = { 1, 0.5, 0 }, [6] = { 0.9, 0.8, 0.5 },
}
Skin.QUALITY_RGB = QUALITY_RGB

function Skin.ItemIcon(parent, size)
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    f:SetSize(size, size)
    Skin.Backdrop(f, { 0, 0, 0, 1 }, Skin.C.border)
    f.tex = f:CreateTexture(nil, "ARTWORK")
    f.tex:SetPoint("TOPLEFT", 1, -1)
    f.tex:SetPoint("BOTTOMRIGHT", -1, 1)
    f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    function f:SetItem(itemID, quality, icon)
        local tex = icon
        if not tex and itemID then
            tex = C_Item and C_Item.GetItemIconByID and ns.SafeCall(C_Item.GetItemIconByID, itemID)
            if not tex and GetItemIcon then tex = ns.SafeCall(GetItemIcon, itemID) end
        end
        self.tex:SetTexture(tex or 134400)
        local c = QUALITY_RGB[quality or 1] or QUALITY_RGB[1]
        self:SetBackdropBorderColor(c[1], c[2], c[3], 1)
    end
    return f
end

------------------------------------------------------------------------
-- Menu: a small list of actions that opens under a button.
-- items = { { text, fn, style = "danger", disabled = bool }, ... }
------------------------------------------------------------------------
local menu
function Skin.Menu(anchor, items)
    if not menu then
        menu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        Skin.Backdrop(menu, Skin.C.surface, Skin.C.border)
        menu:SetFrameStrata("FULLSCREEN_DIALOG")
        menu:EnableMouse(true)
        menu.rows = {}
        -- Close when the mouse has been away for a moment
        menu:SetScript("OnUpdate", function(self, dt)
            if self:IsMouseOver(8, -8, -8, 8) or (self.anchor and self.anchor:IsMouseOver()) then
                self.away = 0
            else
                self.away = (self.away or 0) + dt
                if self.away > 0.6 then self:Hide() end
            end
        end)
    end
    if menu:IsShown() and menu.anchor == anchor then menu:Hide() return end
    menu.anchor, menu.away = anchor, 0
    local width = 180
    for i, it in ipairs(items) do
        local r = menu.rows[i]
        if not r then
            r = CreateFrame("Button", nil, menu)
            r:SetHeight(26)
            r.hl = r:CreateTexture(nil, "HIGHLIGHT")
            r.hl:SetAllPoints()
            r.hl:SetColorTexture(1, 1, 1, 0.06)
            r.text = Skin.Text(r)
            r.text:SetPoint("LEFT", 12, 0)
            menu.rows[i] = r
        end
        r:SetPoint("TOPLEFT", 1, -1 - (i - 1) * 26)
        r:SetPoint("RIGHT", menu, "RIGHT", -1, 0)
        r.text:SetText(it.text)
        local c = it.style == "danger" and Skin.C.danger or (it.disabled and Skin.C.muted or Skin.C.text)
        r.text:SetTextColor(c[1], c[2], c[3])
        r:SetEnabled(not it.disabled)
        r:SetScript("OnClick", function() menu:Hide() if it.fn then it.fn() end end)
        r:Show()
        width = math.max(width, r.text:GetStringWidth() + 30)
    end
    for i = #items + 1, #menu.rows do menu.rows[i]:Hide() end
    menu:SetSize(width, #items * 26 + 2)
    menu:ClearAllPoints()
    menu:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", 0, 4)
    menu:Show()
end

------------------------------------------------------------------------
-- Resize grip for the bottom-right corner of a resizable window
------------------------------------------------------------------------
function Skin.ResizeGrip(win, minW, minH, maxW, maxH, onDone)
    win:SetResizable(true)
    if win.SetResizeBounds then win:SetResizeBounds(minW, minH, maxW, maxH)
    elseif win.SetMinResize then win:SetMinResize(minW, minH) win:SetMaxResize(maxW, maxH) end
    local g = CreateFrame("Button", nil, win)
    g:SetSize(16, 16)
    g:SetPoint("BOTTOMRIGHT", -2, 2)
    g:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    g:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    g:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    g:SetScript("OnMouseDown", function() win:StartSizing("BOTTOMRIGHT") end)
    g:SetScript("OnMouseUp", function()
        win:StopMovingOrSizing()
        if onDone then onDone(win:GetWidth(), win:GetHeight()) end
    end)
    return g
end

------------------------------------------------------------------------
-- Toggle switch (on/off)
------------------------------------------------------------------------
function Skin.Toggle(parent, onChange)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(38, 20)
    b.knob = b:CreateTexture(nil, "OVERLAY")
    b.knob:SetSize(14, 14)
    function b:SetChecked(on)
        self.checked = on and true or false
        local C = Skin.C
        if self.checked then
            Skin.Backdrop(self, { C.accent[1], C.accent[2], C.accent[3], 0.9 }, C.accent)
            self.knob:SetColorTexture(0.09, 0.075, 0.05, 1)
            self.knob:ClearAllPoints()
            self.knob:SetPoint("RIGHT", -3, 0)
        else
            Skin.Backdrop(self, C.surface2, C.border)
            self.knob:SetColorTexture(C.muted[1], C.muted[2], C.muted[3], 1)
            self.knob:ClearAllPoints()
            self.knob:SetPoint("LEFT", 3, 0)
        end
    end
    b:SetScript("OnClick", function(self)
        self:SetChecked(not self.checked)
        if onChange then onChange(self.checked) end
    end)
    b:SetChecked(false)
    return b
end
