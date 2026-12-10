--[[---------------------------------------------------------------------------
OptionsPanel -- the options window, built like Forever Unit Frames' (the
widgets in Options/Style.lua and Options/Widgets.lua are the same): a title
bar, the pages on the left with the language at the bottom, the chosen page
on the right.

Options.lua describes the pages as one list, each page starting with a
{ type = "tab" } entry:

    ns.BuildOptions({
        title = "Forever Square Minimap",
        { type = "tab", label = "TAB_MAP" },
        { type = "header", label = "OPT_MAP" },
        { label = "OPT_SIZE", min = 100, max = 400, step = 1, get = ..., set = ... },
        { type = "check", label = "OPT_PERF_SHOW", get = ..., set = ... },
        ...
    })

Labels are keys into ns.L. A plain window of the addon's own, not
Blizzard's settings panel: that one cannot be opened in combat ("Interface
action failed"). Under Interface Options -> AddOns there is only a button
that opens it.
-----------------------------------------------------------------------------]]

local ADDON, ns = ...
local L = ns.L
local Style, Widgets = ns.Style, ns.Widgets

local Window = {}
ns.Window = Window

local WIDTH, HEIGHT = 800, 580
-- The gold frame is about 17 px thick; everything inside starts here.
local FRAME_IN = 15
local TITLE_H, NAV_W = 30, 170
local NAV_ROW_H, NAV_TOP, NAV_ICON = 28, 10, 18
local SCROLLBAR_W, WHEEL_STEP = 12, 40
local CONTENT_W = WIDTH - 2 * FRAME_IN - NAV_W - SCROLLBAR_W
-- Rows of the Divider art (texture pixels): tips, a plain line piece, the gem.
local DIVIDER_TOP, DIVIDER_LINE, DIVIDER_GEM, DIVIDER_BOTTOM = { 0, 16 }, { 30, 60 }, { 90, 125 }, { 199, 215 }
local ORNAMENT_ALPHA, ORNAMENT_W = 0.55, 130
local PAGE_TOP, PAGE_BOTTOM, SECTION_GAP, INSET = 4, 16, 8, 16
local BUTTON_H, BUTTON_W, BUTTON_GAP = 24, 140, 8
local WINDOW_NAME = "ForeverSquareMinimapOptions"

local spec            -- the pages, from Options.lua
local pageSpecs = {}  -- { label, rows } per page
local frame, current
local pages = {}
local hideListeners = {}

-- A label: a locale key or a function.
local function labelText(label)
    if type(label) == "function" then return label() end
    return L[label]
end

-- Rows ------------------------------------------------------------------------------

-- Stacks rows top to bottom; a header after other rows gets a gap.
local function newStack(page)
    local stack = { y = PAGE_TOP, rows = {} }
    function stack.add(row, height)
        if row.isSection and #stack.rows > 0 then stack.y = stack.y + SECTION_GAP end
        row:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -stack.y)
        row:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -stack.y)
        row:SetHeight(height or row:GetHeight())
        stack.rows[#stack.rows + 1] = row
        stack.y = stack.y + (height or row:GetHeight())
    end
    return stack
end

-- Several buttons side by side; with `text` a line at the left and the
-- buttons in the control column.
local function buttonsRow(page, opt)
    local row = CreateFrame("Frame", nil, page)
    local x = INSET
    row.buttons = {}
    if opt.text then
        row.label = Style.Text(row, 12, opt.muted and "muted" or nil)
        row.label:SetPoint("LEFT", row, "LEFT", INSET, 0)
        -- A long line wraps before the buttons.
        row.label:SetWidth(Widgets.CONTROL_X - INSET - 12)
        row.label:SetJustifyH("LEFT")
        row.label:SetText(labelText(opt.text))
        x = Widgets.CONTROL_X
    end
    for _, b in ipairs(opt.buttons) do
        local button = Widgets.Button(row, { text = labelText(b.label), width = b.width or BUTTON_W,
            onClick = b.onClick })
        button:SetPoint("LEFT", row, "LEFT", x, 0)
        x = x + (b.width or BUTTON_W) + BUTTON_GAP
        row.buttons[#row.buttons + 1] = button
    end
    function row:Refresh() end
    function row:SetEnabled(on) for _, button in ipairs(row.buttons) do button:SetEnabled(on) end end
    return row, BUTTON_H + 12
end

-- The widget for one spec row, and its height (nil: the widget's own).
local function widgetFor(page, opt)
    local kind = opt.type or "slider"
    if kind == "header" then
        local icon = opt.icon
        if type(icon) == "function" then icon = icon() end
        local row = Widgets.Header(page, labelText(opt.label), icon)
        row.isSection = true
        return row
    elseif kind == "buttons" then
        return buttonsRow(page, opt)
    end
    local o = { label = labelText(opt.label), hint = opt.hint and labelText(opt.hint), get = opt.get, set = opt.set }
    if kind == "check" then return Widgets.Checkbox(page, o) end
    if kind == "select" then
        o.items = function()
            local c = opt.choices
            if type(c) == "function" then c = c() end
            local items = {}
            for _, choice in ipairs(c or {}) do
                items[#items + 1] = { value = choice.value, text = choice.label, font = choice.font }
            end
            return items
        end
        return Widgets.Dropdown(page, o)
    end
    if kind == "color" then return Widgets.Color(page, o) end
    o.min, o.max, o.step = opt.min, opt.max, opt.step or 1
    return Widgets.Slider(page, o)
end

-- The pages from the flat list: a "tab" entry starts the next one.
local function splitPages()
    pageSpecs = {}
    local page
    for _, opt in ipairs(spec) do
        if opt.type == "tab" then
            page = { label = opt.label, icon = opt.icon, rows = {} }
            pageSpecs[#pageSpecs + 1] = page
        elseif page then
            page.rows[#page.rows + 1] = opt
        end
    end
end

-- The window ------------------------------------------------------------------------

local function pageFor(i)
    if pages[i] then return pages[i] end
    local ps = pageSpecs[i]
    if not ps then return nil end
    local page = CreateFrame("Frame", "ForeverSquareMinimapPage" .. i, frame.scrollChild)
    page:SetPoint("TOPLEFT", frame.scrollChild, "TOPLEFT", 0, 0)
    page:SetWidth(CONTENT_W)
    local built = {}
    for i, opt in ipairs(ps.rows) do
        local row, height = widgetFor(page, opt)
        built[i] = { row = row, height = height, visible = opt.visible, disabled = opt.disabled }
    end
    -- A row with `visible` comes and goes: the page is stacked anew. One
    -- with `disabled` is greyed while that says so.
    page.relayout = function()
        local stack = newStack(page)
        for _, b in ipairs(built) do
            local shown = not b.visible or b.visible()
            b.row:SetShown(shown)
            if b.disabled then b.row:SetEnabled(not b.disabled()) end
            if shown then
                b.row:ClearAllPoints()
                stack.add(b.row, b.height)
            end
        end
        page.rows, page.height = stack.rows, stack.y + PAGE_BOTTOM
        page:SetHeight(page.height)
    end
    page.relayout()
    page:Hide()
    pages[i] = page
    return page
end

-- Scrolling: a gold thumb in a gold track.
local function updateScrollbar()
    local scroll, thumb = frame.scroll, frame.scrollThumb
    local range, view = scroll:GetVerticalScrollRange() or 0, scroll:GetHeight() or 0
    if range <= 0 or view <= 0 then thumb:Hide(); return end
    local thumbH = view * view / (view + range)
    thumb:SetHeight(thumbH)
    thumb:ClearAllPoints()
    thumb:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", SCROLLBAR_W - 2,
        -(view - thumbH) * (scroll:GetVerticalScroll() or 0) / range)
    thumb:Show()
end

local function onWheel(scroll, delta)
    local v = (scroll:GetVerticalScroll() or 0) - delta * WHEEL_STEP
    scroll:SetVerticalScroll(math.max(0, math.min(scroll:GetVerticalScrollRange() or 0, v)))
    updateScrollbar()
end

-- Besides the wheel the thumb can be dragged, and a click on the track above
-- or below it turns a page (reported: with a broken wheel the lower options
-- were out of reach). Hovered or dragged, the thumb lights up.
local function setScroll(v)
    local scroll = frame.scroll
    scroll:SetVerticalScroll(math.max(0, math.min(scroll:GetVerticalScrollRange() or 0, v)))
    updateScrollbar()
end

local function cursorY(region)
    return select(2, GetCursorPosition()) / region:GetEffectiveScale()
end

local function followDrag(thumb)
    local scroll = frame.scroll
    local free = (scroll:GetHeight() or 0) - thumb:GetHeight()
    if free > 0 then
        setScroll(thumb.startScroll + (thumb.startY - cursorY(thumb)) * (scroll:GetVerticalScrollRange() or 0) / free)
    end
end

local function createThumb(body)
    local thumb = CreateFrame("Button", nil, body)
    thumb:SetWidth(SCROLLBAR_W - 4)
    thumb:SetFrameLevel(body:GetFrameLevel() + 5)
    local skin = Style.Slice(thumb, "ScrollThumb", "ARTWORK")
    local function wide(on)
        local v = (on or thumb.startY) and 1 or 0.8
        skin:SetVertexColor(v, v, v)
    end
    wide(false)
    thumb:SetScript("OnEnter", function() wide(true) end)
    thumb:SetScript("OnLeave", function() wide(false) end)
    thumb:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" then return end
        self.startY, self.startScroll = cursorY(self), frame.scroll:GetVerticalScroll() or 0
        self:SetScript("OnUpdate", followDrag)
    end)
    thumb:SetScript("OnMouseUp", function(self)
        self.startY = nil
        self:SetScript("OnUpdate", nil)
        wide(self:IsMouseOver())
    end)
    thumb:EnableMouseWheel(true)
    thumb:SetScript("OnMouseWheel", function(_, delta) onWheel(frame.scroll, delta) end)
    thumb:Hide()
    return thumb
end

local function createTrack(body, scroll)
    local track = CreateFrame("Frame", nil, body)
    track:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 0, 0)
    track:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", SCROLLBAR_W, 0)
    local groove = CreateFrame("Frame", nil, track)
    groove:SetPoint("TOPRIGHT", track, "TOPRIGHT", -2, 0)
    groove:SetPoint("BOTTOMRIGHT", track, "BOTTOMRIGHT", -2, 0)
    groove:SetWidth(SCROLLBAR_W - 4)
    Style.Slice(groove, "ScrollTrack")
    track:EnableMouse(true)
    track:EnableMouseWheel(true)
    track:SetScript("OnMouseWheel", function(_, delta) onWheel(scroll, delta) end)
    track:SetScript("OnMouseDown", function(self, button)
        local thumb = frame.scrollThumb
        if button ~= "LeftButton" or not thumb:IsShown() then return end
        local step = (scroll:GetHeight() or 0) - WHEEL_STEP
        setScroll((scroll:GetVerticalScroll() or 0) + (cursorY(self) < thumb:GetBottom() and step or -step))
    end)
end

local function createScroll(body)
    local scroll = CreateFrame("ScrollFrame", "ForeverSquareMinimapOptionsScroll", body)
    scroll:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
    scroll:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -SCROLLBAR_W, 0)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", onWheel)
    scroll:SetScript("OnScrollRangeChanged", updateScrollbar)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(CONTENT_W, 1)
    scroll:SetScrollChild(child)
    createTrack(body, scroll)
    local thumb = createThumb(body)
    frame.scroll, frame.scrollChild, frame.scrollThumb = scroll, child, thumb
end

local function paintNav()
    for i, b in ipairs(frame.navButtons) do
        local selected = i == current
        Style.Paint(b.text, selected and "accent" or "text")
        b.selected:SetShown(selected)
        if b.icon then b.icon:SetAlpha(selected and 1 or 0.6) end
    end
end

local function navButton(nav, i, y)
    local b = CreateFrame("Button", "ForeverSquareMinimapNav" .. i, nav)
    b:SetHeight(NAV_ROW_H)
    b:SetPoint("TOPLEFT", nav, "TOPLEFT", 0, -y)
    b:SetPoint("TOPRIGHT", nav, "TOPRIGHT", -1, -y)
    b.hover = Style.Fill(b, "hover", "ARTWORK")
    b.hover:Hide()
    b.selected = Style.Slice(b, "NavSelected", "BORDER")
    b.text = Style.Text(b, 13, "text")
    b.text:SetPoint("LEFT", b, "LEFT", INSET, 0)
    b.text:SetText(labelText(pageSpecs[i].label))
    if pageSpecs[i].icon then
        b.icon = Style.Image(b, pageSpecs[i].icon, "ARTWORK", NAV_ICON, NAV_ICON)
        b.icon:SetPoint("RIGHT", b, "RIGHT", -INSET, 0)
    end
    b:SetScript("OnEnter", function(self) self.hover:Show() end)
    b:SetScript("OnLeave", function(self) self.hover:Hide() end)
    b:SetScript("OnClick", function() Window.ShowPage(i) end)
    frame.navButtons[i] = b
end

-- The language, at the bottom of the navigation; the list opens upwards.
local LANGUAGE_BUTTON_H, LANGUAGE_LABEL_H, LANGUAGE_BOTTOM = 22, 18, 10

local function languageRow(nav)
    local row = Widgets.Dropdown(nav, {
        label = L.OPT_LANGUAGE,
        items = function()
            local list = { { value = "AUTO", text = L.LANGUAGE_AUTO } }
            for _, c in ipairs(ns.Locale.CHOICES) do list[#list + 1] = { value = c.value, text = c.label } end
            return list
        end,
        get = function() return ns.Locale.Setting() end,
        set = function(v) ns.Locale.Set(v) end,
        listAbove = true,
    })
    row:SetHeight(LANGUAGE_LABEL_H + LANGUAGE_BUTTON_H)
    row:SetPoint("BOTTOMLEFT", nav, "BOTTOMLEFT", INSET, LANGUAGE_BOTTOM)
    row:SetPoint("BOTTOMRIGHT", nav, "BOTTOMRIGHT", -INSET, LANGUAGE_BOTTOM)
    row:EnableMouse(false)
    row.hover:SetAlpha(0)
    row.label:ClearAllPoints()
    row.label:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    Style.Paint(row.label, "muted")
    row.button:ClearAllPoints()
    row.button:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    row.button:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
    row.button:SetHeight(LANGUAGE_BUTTON_H)
    row:Refresh()
    frame.languageRow = row
end

local CLOSE_SIZE = 22

local function closeButton(titleBar)
    local b = CreateFrame("Button", nil, titleBar)
    b:SetSize(CLOSE_SIZE, CLOSE_SIZE)
    b:SetPoint("RIGHT", titleBar, "RIGHT", -6, 0)
    local normal = Style.Image(b, "Close", "ARTWORK", CLOSE_SIZE, CLOSE_SIZE)
    local hover = Style.Image(b, "CloseHover", "ARTWORK", CLOSE_SIZE, CLOSE_SIZE)
    normal:SetPoint("CENTER"); hover:SetPoint("CENTER")
    hover:Hide()
    b:SetScript("OnEnter", function() hover:Show(); normal:Hide() end)
    b:SetScript("OnLeave", function() hover:Hide(); normal:Show() end)
    b:SetScript("OnClick", function() frame:Hide() end)
    return b
end

local function createTitleBar(parent)
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetHeight(TITLE_H)
    bar:SetPoint("TOPLEFT", parent, "TOPLEFT", FRAME_IN, -FRAME_IN)
    bar:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -FRAME_IN, -FRAME_IN)
    Style.Slice(bar, "TitleBar")
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function() frame:StartMoving() end)
    bar:SetScript("OnDragStop", function() frame:StopMovingOrSizing() end)
    local title = Style.Text(bar, 16, "accent")
    title:SetPoint("LEFT", bar, "LEFT", INSET, 0)
    title:SetText(L.ADDON_NAME)
    local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    local version = Style.Text(bar, 11, "muted")
    version:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 8, 1)
    version:SetText("v" .. ((getMetadata and getMetadata(ADDON, "Version")) or ""))
    bar.close = closeButton(bar)
    return bar
end

-- The gold line on the navigation's right edge, its gem in the middle.
local function divider(nav)
    local a = ns.GoldArt.Divider
    local w = a.w / 2
    local function piece(rows, layer)
        local t = nav:CreateTexture(nil, layer or "BORDER")
        t:SetTexture(Style.ArtPath("Divider"))
        t:SetTexCoord(0, a.w / a.tw, rows[1] / a.th, rows[2] / a.th)
        t:SetWidth(w)
        return t, (rows[2] - rows[1]) / 2
    end
    local top, topH = piece(DIVIDER_TOP)
    top:SetPoint("TOPRIGHT", nav, "TOPRIGHT", w / 2, 0); top:SetHeight(topH)
    local bottom, bottomH = piece(DIVIDER_BOTTOM)
    bottom:SetPoint("BOTTOMRIGHT", nav, "BOTTOMRIGHT", w / 2, 0); bottom:SetHeight(bottomH)
    local gem, gemH = piece(DIVIDER_GEM, "ARTWORK")
    gem:SetPoint("RIGHT", nav, "RIGHT", w / 2, 0); gem:SetHeight(gemH)
    local upper = piece(DIVIDER_LINE)
    upper:SetPoint("TOP", top, "BOTTOM"); upper:SetPoint("BOTTOM", gem, "TOP")
    local lower = piece(DIVIDER_LINE)
    lower:SetPoint("TOP", gem, "BOTTOM"); lower:SetPoint("BOTTOM", bottom, "TOP")
end

local function createWindow()
    frame = CreateFrame("Frame", WINDOW_NAME, UIParent)
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    Style.Tile(frame, "Background")
    frame.titleBar = createTitleBar(frame)
    local nav = CreateFrame("Frame", nil, frame)
    nav:SetWidth(NAV_W)
    Style.Tile(nav, "NavBackground")
    divider(nav)
    nav:SetPoint("TOPLEFT", frame.titleBar, "BOTTOMLEFT", 0, 0)
    nav:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", FRAME_IN, FRAME_IN)
    frame.navButtons = {}
    for i in ipairs(pageSpecs) do navButton(nav, i, NAV_TOP + (i - 1) * NAV_ROW_H) end
    languageRow(nav)
    local ornament = Style.Image(nav, "NavOrnament", "BORDER")
    local a = ns.GoldArt.NavOrnament
    ornament:SetSize(ORNAMENT_W, ORNAMENT_W * a.h / a.w)
    ornament:SetPoint("BOTTOM", frame.languageRow, "TOP", 0, 16)
    ornament:SetAlpha(ORNAMENT_ALPHA)
    local body = CreateFrame("Frame", nil, frame)
    body:SetPoint("TOPLEFT", frame.titleBar, "BOTTOMLEFT", NAV_W, 0)
    body:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -FRAME_IN, FRAME_IN)
    createScroll(body)
    -- The gold frame lies over everything; it takes no clicks.
    local border = CreateFrame("Frame", nil, frame)
    border:SetAllPoints(frame)
    border:SetFrameLevel(frame:GetFrameLevel() + 50)
    Style.Slice(border, "Frame", "OVERLAY")
    -- Its rim moves the window, as the title bar does.
    Style.DragRim(frame, frame.titleBar)
    -- Hiding the window (ESC, the cross) closes an open list and tells the
    -- listeners (the mail test view ends).
    frame:SetScript("OnHide", function()
        Widgets.CloseList()
        for _, fn in ipairs(hideListeners) do pcall(fn) end
    end)
    frame:SetScript("OnShow", function() Window.Refresh() end)
    frame:Hide()
    if UISpecialFrames then
        local listed = false
        for _, name in ipairs(UISpecialFrames) do if name == WINDOW_NAME then listed = true end end
        if not listed then table.insert(UISpecialFrames, WINDOW_NAME) end
    end
end

-- Public API ------------------------------------------------------------------------

-- Options.lua hands the pages over at login.
function ns.BuildOptions(s)
    spec = s
    splitPages()
end

function Window.PageCount() return #pageSpecs end

function Window.ShowPage(i)
    if not spec then return end
    if not frame then createWindow() end
    local page = pageFor(i)
    if not page then return end
    Widgets.CloseList()
    for _, p in pairs(pages) do if p ~= page then p:Hide() end end
    current = i
    frame.scrollChild:SetHeight(page.height)
    frame.scroll:SetVerticalScroll(0)
    page:Show()
    for _, row in ipairs(page.rows) do row:Refresh() end
    paintNav()
    updateScrollbar()
end

-- Fetches every value on the visible page again.
function Window.Refresh()
    if not frame or not current or not pages[current] then return end
    local page = pages[current]
    page.relayout()
    frame.scrollChild:SetHeight(page.height)
    updateScrollbar()
    for _, row in ipairs(page.rows) do row:Refresh() end
    if frame.languageRow then frame.languageRow:Refresh() end
end
ns.RefreshOptions = Window.Refresh

function Window.Open(i)
    if not spec then return end
    if not frame then createWindow() end
    frame:Show()
    Window.ShowPage(i or current or 1)
end

function Window.IsShown() return frame ~= nil and frame:IsShown() end

function Window.Toggle()
    if Window.IsShown() then frame:Hide() else Window.Open() end
end

function Window.OnHide(fn) hideListeners[#hideListeners + 1] = fn end

-- Every label is set when its widget is built: a new language gets a new
-- window. Frames cannot be destroyed, so the old one stays hidden and
-- unreferenced; the new one takes over its global name and page.
ns.Locale.OnChange(function()
    if not frame then return end
    local wasOpen, page = frame:IsShown(), current
    frame:Hide()
    frame, pages = nil, {}
    if wasOpen then Window.Open(page) end
end)

-- The page under Interface Options -> AddOns: the name and a button that
-- opens the window.
local function Register(panel)
    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, panel, panel.name, panel.name)
        if ok and category then
            pcall(Settings.RegisterAddOnCategory, category)
            return category
        end
    end
    if InterfaceOptions_AddCategory then pcall(InterfaceOptions_AddCategory, panel) end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function()
    local panel = CreateFrame("Frame", "ForeverSquareMinimapInterfacePanel", UIParent)
    panel.name = L.ADDON_NAME
    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText(L.ADDON_NAME)
    local button = CreateFrame("Button", "ForeverSquareMinimapInterfaceOpen", panel, "UIPanelButtonTemplate")
    button:SetSize(220, 24)
    button:SetPoint("TOPLEFT", 16, -52)
    button:SetScript("OnClick", function()
        if HideUIPanel and SettingsPanel then pcall(HideUIPanel, SettingsPanel) end
        if InterfaceOptionsFrame and InterfaceOptionsFrame.Hide then InterfaceOptionsFrame:Hide() end
        Window.Open()
    end)
    local function relabel() button:SetText(L.OPEN_OPTIONS) end
    ns.Locale.OnChange(relabel)
    relabel()
    ns.optionsCategory = Register(panel)
    ns.optionsPanel = panel
end)
