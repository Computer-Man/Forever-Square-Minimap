local ADDON, ns = ...

-- Font files by name for the widgets (Infos.lua knows the fonts; Friz
-- Quadrata where a name is unknown).
ns.Media = ns.Media or {}
function ns.Media.FontPath(name)
    if ns.Infos and ns.Infos.FontList then
        for _, f in ipairs(ns.Infos.FontList()) do
            if f.key == name and f.path then return f.path end
        end
    end
    return "Fonts\\FRIZQT__.TTF"
end

-- The options window's look: gold frames and controls on dark slate (the
-- textures from tools/make_gold, measures in Options/GoldArt.lua), warm
-- text, Friz Quadrata.
local Style = {}
ns.Style = Style

Style.COLORS = {
    bg = { 0.07, 0.07, 0.08, 0.96 }, panel = { 0.10, 0.10, 0.12, 1 },
    hover = { 1, 0.85, 0.5, 0.05 }, border = { 0.42, 0.32, 0.17, 1 },
    accent = { 1.00, 0.80, 0.38, 1 }, text = { 0.93, 0.89, 0.80, 1 },
    muted = { 0.62, 0.58, 0.50, 1 }, control = { 0.12, 0.13, 0.15, 1 },
    error = { 0.90, 0.30, 0.30, 1 },
}
-- Tints for SetBorderColor on gold art: hover brightens, an error reddens.
local TINTS = { border = { 0.85, 0.85, 0.85 }, accent = { 1, 1, 1 }, error = { 1, 0.35, 0.35 },
    muted = { 0.6, 0.6, 0.6 } }
Style.TEXTURE = "Interface\\Buttons\\WHITE8X8"

function Style.Fill(frame, colorKey, layer)
    local t = frame:CreateTexture(nil, layer or "BACKGROUND")
    t:SetAllPoints(frame)
    local c = Style.COLORS[colorKey]
    t:SetColorTexture(c[1], c[2], c[3], c[4])
    return t
end

function Style.Border(frame, colorKey)
    local c = Style.COLORS[colorKey or "border"]
    local edges = {}
    for i = 1, 4 do
        local t = frame:CreateTexture(nil, "BORDER")
        t:SetColorTexture(c[1], c[2], c[3], c[4])
        edges[i] = t
    end
    edges[1]:SetPoint("TOPLEFT"); edges[1]:SetPoint("TOPRIGHT"); edges[1]:SetHeight(1)
    edges[2]:SetPoint("BOTTOMLEFT"); edges[2]:SetPoint("BOTTOMRIGHT"); edges[2]:SetHeight(1)
    edges[3]:SetPoint("TOPLEFT"); edges[3]:SetPoint("BOTTOMLEFT"); edges[3]:SetWidth(1)
    edges[4]:SetPoint("TOPRIGHT"); edges[4]:SetPoint("BOTTOMRIGHT"); edges[4]:SetWidth(1)
    frame.edges = edges
    return edges
end

function Style.SetBorderColor(frame, colorKey)
    if frame.skin then
        local t = TINTS[colorKey] or TINTS.border
        frame.skin:SetVertexColor(t[1], t[2], t[3])
        return
    end
    local c = Style.COLORS[colorKey]
    for _, t in ipairs(frame.edges or {}) do t:SetColorTexture(c[1], c[2], c[3], c[4]) end
end

function Style.Text(parent, size, colorKey, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    fs:SetFont(ns.Media.FontPath("Friz Quadrata"), size, "")
    local c = Style.COLORS[colorKey or "text"]
    fs:SetTextColor(c[1], c[2], c[3], c[4])
    fs:SetShadowOffset(1, -1)
    return fs
end

-- Recolours a font string or edit box with one of the COLORS.
function Style.Paint(textRegion, colorKey)
    local c = Style.COLORS[colorKey]
    textRegion:SetTextColor(c[1], c[2], c[3], c[4])
end

-- Gold art ---------------------------------------------------------------------
-- Every texture is stored at twice its size on screen (sharp on big UI scales).

local ART_PATH = "Interface\\AddOns\\" .. ADDON .. "\\Media\\Gold\\"
local HALF = 0.5

function Style.ArtPath(name) return ART_PATH .. name end

local function setPiece(t, name, x0, x1, y0, y1)
    local a = ns.GoldArt[name]
    t:SetTexture(ART_PATH .. name)
    t:SetTexCoord(x0 / a.tw, x1 / a.tw, y0 / a.th, y1 / a.th)
end

-- A slice: art drawn over a frame in nine pieces, corners at their own size,
-- edges and middle stretched. Pieces of size 0 (no margin) are left out.
local Slice = {}
Slice.__index = Slice

function Slice:SetArt(name)
    for _, p in ipairs(self.pieces) do setPiece(p.t, name, p.x0, p.x1, p.y0, p.y1) end
end
function Slice:SetShown(on) for _, p in ipairs(self.pieces) do p.t:SetShown(on) end end
function Slice:Show() self:SetShown(true) end
function Slice:Hide() self:SetShown(false) end
function Slice:SetAlpha(v) for _, p in ipairs(self.pieces) do p.t:SetAlpha(v) end end
function Slice:SetVertexColor(r, g, b) for _, p in ipairs(self.pieces) do p.t:SetVertexColor(r, g, b) end end

function Style.Slice(frame, name, layer, sublevel)
    local a = ns.GoldArt[name]
    local xs, ys = { 0, a.l, a.w - a.r, a.w }, { 0, a.t, a.h - a.b, a.h }
    local left = { 0, a.l * HALF, -a.r * HALF }
    local right = { a.l * HALF, -a.r * HALF, 0 }
    local top = { 0, -a.t * HALF, a.b * HALF }
    local bottom = { -a.t * HALF, a.b * HALF, 0 }
    local slice = setmetatable({ pieces = {} }, Slice)
    for row = 1, 3 do
        for col = 1, 3 do
            local x0, x1, y0, y1 = xs[col], xs[col + 1], ys[row], ys[row + 1]
            if x1 > x0 and y1 > y0 then
                local t = frame:CreateTexture(nil, layer or "BACKGROUND", nil, sublevel)
                local h1, v1 = col == 3 and "RIGHT" or "LEFT", row == 3 and "BOTTOM" or "TOP"
                local h2, v2 = col == 1 and "LEFT" or "RIGHT", row == 1 and "TOP" or "BOTTOM"
                t:SetPoint("TOPLEFT", frame, v1 .. h1, left[col], top[row])
                t:SetPoint("BOTTOMRIGHT", frame, v2 .. h2, right[col], bottom[row])
                local p = { t = t, x0 = x0, x1 = x1, y0 = y0, y1 = y1 }
                setPiece(t, name, x0, x1, y0, y1)
                slice.pieces[#slice.pieces + 1] = p
            end
        end
    end
    return slice
end

-- One picture at its own size (or the size given).
function Style.Image(parent, name, layer, width, height)
    local a = ns.GoldArt[name]
    local t = parent:CreateTexture(nil, layer or "ARTWORK")
    setPiece(t, name, 0, a.w, 0, a.h)
    t:SetSize(width or a.w * HALF, height or a.h * HALF)
    return t
end

-- The gold frame's rim (RIM wide, over the window's edges) moves the window
-- like its title bar: the same drag scripts, so the position is saved alike.
Style.RIM = 15
local RIM_SIDES = {
    { "TOPLEFT", "TOPRIGHT", "height" }, { "BOTTOMLEFT", "BOTTOMRIGHT", "height" },
    { "TOPLEFT", "BOTTOMLEFT", "width" }, { "TOPRIGHT", "BOTTOMRIGHT", "width" },
}
function Style.DragRim(frame, bar)
    for _, side in ipairs(RIM_SIDES) do
        local strip = CreateFrame("Frame", nil, frame)
        strip:SetPoint(side[1]); strip:SetPoint(side[2])
        if side[3] == "height" then strip:SetHeight(Style.RIM) else strip:SetWidth(Style.RIM) end
        strip:SetFrameLevel(frame:GetFrameLevel() + 49)
        strip:EnableMouse(true)
        strip:RegisterForDrag("LeftButton")
        strip:SetScript("OnDragStart", function() bar:GetScript("OnDragStart")(bar) end)
        strip:SetScript("OnDragStop", function() bar:GetScript("OnDragStop")(bar) end)
    end
end

-- A surface filled with a repeating tile.
function Style.Tile(frame, name, layer)
    local t = frame:CreateTexture(nil, layer or "BACKGROUND")
    t:SetTexture(ART_PATH .. name, "REPEAT", "REPEAT")
    t:SetHorizTile(true)
    t:SetVertTile(true)
    t:SetAllPoints(frame)
    return t
end

-- The gold field behind edit boxes, buttons and lists.
function Style.Field(frame, name)
    local slice = Style.Slice(frame, name or "Field")
    frame.skin = slice
    Style.SetBorderColor(frame, "border")
    return slice
end

-- A tiny event helper for the widgets (fn(event, ...) per event).
local handlers = {}
local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, ...)
    for _, fn in ipairs(handlers[event] or {}) do fn(event, ...) end
end)
function ns.On(event, fn)
    if not handlers[event] then
        handlers[event] = {}
        pcall(events.RegisterEvent, events, event)
    end
    table.insert(handlers[event], fn)
end
