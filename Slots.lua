--[[---------------------------------------------------------------------------
Slots.lua -- optional fixed places round the edge of the map for the buttons
of addons, and optionally one size for them. Both are off by default; with
both off this file does nothing and the buttons behave as before.

Slots: the buttons of addons (LibDBIcon's and the ones addons place
themselves) sit in slots on the edge of the square map, like the buttons of
an action bar. The slots of a side start in the middle of that side and go
outwards, a quarter of a button apart; what is left over at a corner stays
empty. A button takes the nearest free slot to where it is, and its place
along the edge is saved in the profile under its name, so after a reload it
is back in its slot.

A button can be dragged anywhere. Let go, it goes to the nearest slot, and how
far it covers a neighbour there decides the rest:
  nearly all of it (a quarter of a button off or less): the two swap;
  a little (a quarter of a button): the nearest clear place, nothing else
    moves;
  half a button or so, or a little with no clear place near: the neighbours
    are pushed aside along their side, no further than needed, so all stay
    shoulder to shoulder; down the row until a gap takes it up.
A push never goes into a corner or round to another side. When it cannot be
done, or the button was let go far from any slot, it goes back.

There is no timer. Buttons are picked up when the world loads, when an addon
loads, when LibDBIcon creates a button and when the settings change. An addon
that moves its button later is put back at once by a hook on its SetPoint.
LibDBIcon's saved angle is never touched, so turning slots off gives the old
places back.

Size: buttons that addons place themselves (LibDBIcon's are 31 already) are
scaled to LibDBIcon's size. Turning it off gives them their own scale back.
-----------------------------------------------------------------------------]]

local ADDON, ns = ...

local Slots = {}
ns.Slots = Slots

local SIZE = 31         -- LibDBIcon's button size
local RING_SIZE = 27    -- the gold ring is smaller than the button's frame
local SLOT_GAP = 1      -- what you see between two rings
local STEP = RING_SIZE + SLOT_GAP
local CORNER_KEEP = STEP / 2   -- a push stops this far from a corner
local EDGE_GAP = 5      -- from the edge of the map to the middle of a button
local SNAP_RANGE = 20   -- a button let go this close to a slot goes to it

local tracked = {}      -- button -> { key =, lib =, foreign =, base =, home =, slot =, from = }
local dragging = {}
local session = {}      -- places of buttons without a name, until the next reload
local placing = false
local pending = false
local nextAnon = 0
local wasOn = false

local function DB() return ns.DB() end
local function Lib() return LibStub and LibStub("LibDBIcon-1.0", true) end
local function SlotsOn() return DB().slotButtons and true or false end
local function SizeOn() return DB().sizeButtons and true or false end

-- A button's place along the edge, as a part of the way round the map (0 to 1).
local function Saved(key)
    if key:find("^anon:") then return session[key] end
    local places = DB().slotPlaces
    return places and places[key]
end

local function Save(key, fraction)
    if key:find("^anon:") then session[key] = fraction return end
    local db = DB()
    db.slotPlaces = db.slotPlaces or {}
    db.slotPlaces[key] = fraction
end

-- --------------------------------------------------------------------------
-- Geometry
-- --------------------------------------------------------------------------
-- The edge the slots lie on: a rectangle round the middle of the map, a little off it.
local function Half()
    local reach = ns.api.Reach()
    return Minimap:GetWidth() / 2 + EDGE_GAP + reach, Minimap:GetHeight() / 2 + EDGE_GAP + reach
end

-- The four sides, clockwise from the top: its length, and the point at a
-- distance along it (from the middle of the map).
local function Sides(hw, hh)
    return {
        { 2 * hw, function(d) return d - hw, hh end },
        { 2 * hh, function(d) return hw, hh - d end },
        { 2 * hw, function(d) return hw - d, -hh end },
        { 2 * hh, function(d) return -hw, d - hh end },
    }
end

-- Where along the edge the ray from the middle of the map to (x, y) meets it.
local function ToTrack(x, y, hw, hh)
    if x == 0 and y == 0 then return 0 end
    local k = 1 / max(math.abs(x) / hw, math.abs(y) / hh)
    local px, py = x * k, y * k
    if math.abs(y) / hh >= math.abs(x) / hw then
        if y > 0 then return px + hw end
        return 2 * hw + 2 * hh + (hw - px)
    end
    if x > 0 then return 2 * hw + (hh - py) end
    return 4 * hw + 2 * hh + (py + hh)
end

local function BuildSlots(hw, hh)
    local step = STEP / 4
    local slots, start = {}, 0
    for index, side in ipairs(Sides(hw, hh)) do
        local length, at = side[1], side[2]
        local reach = floor(length / 2 / step)
        for k = -reach, reach do
            local d = length / 2 + k * step
            local x, y = at(d)
            slots[#slots + 1] = { t = start + d, x = x, y = y, side = index, d = d }
        end
        start = start + length
    end
    return slots, start
end

local function Apart(a, b)
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end

-- Where a button is now, from the middle of the map.
local function Position(frame)
    local x, y = frame:GetCenter()
    local mx, my = Minimap:GetCenter()
    if not (x and mx) then return end
    local scale, mapScale = frame:GetEffectiveScale(), Minimap:GetEffectiveScale()
    return (x * scale - mx * mapScale) / mapScale, (y * scale - my * mapScale) / mapScale
end

-- --------------------------------------------------------------------------
-- Placing
-- --------------------------------------------------------------------------
local function Place(frame, slot)
    local scale = frame:GetScale()
    placing = true
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", Minimap, "CENTER", slot.x / scale, slot.y / scale)
    placing = false
end

-- A new scale without moving the button: the offset is in the button's units.
local function Rescale(frame, scale)
    local old = frame:GetScale()
    if math.abs(old - scale) < 0.001 then return end
    local point, rel, relPoint, x, y = frame:GetPoint(1)
    placing = true
    frame:SetScale(scale)
    if point and frame:GetNumPoints() == 1 then
        frame:SetPoint(point, rel, relPoint, (x or 0) * old / scale, (y or 0) * old / scale)
    end
    placing = false
end

local function ApplySize(frame, info)
    if not info.foreign then return end
    if SizeOn() then
        info.base = info.base or frame:GetScale()
        local biggest = max(frame:GetWidth(), frame:GetHeight())
        if biggest > 0 then Rescale(frame, SIZE / biggest) end
    elseif info.base then
        Rescale(frame, info.base)
        info.base = nil
    end
end

-- Back to where the button was before we took it. LibDBIcon's buttons and
-- ours put themselves back (see Apply). The map may have grown or shrunk
-- since: the button keeps its direction and its distance past the edge, as
-- in FollowEdge.
local function Restore(frame, info)
    info.slot = nil
    if not info.home then return end
    local x, y, half = unpack(info.home)
    local far = max(math.abs(x), math.abs(y))
    if far > 0 then
        local k = (Minimap:GetWidth() / 2 + far - half) / far
        x, y = x * k, y * k
    end
    local scale = frame:GetScale()
    placing = true
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", Minimap, "CENTER", x / scale, y / scale)
    placing = false
end

-- Every button takes the free slot nearest to its place; the one nearest to
-- a slot goes first.
function Slots.Relayout()
    if not SlotsOn() then return end
    local hw, hh = Half()
    local slots, perimeter = BuildSlots(hw, hh)
    local icons = {}
    for frame, info in pairs(tracked) do
        info.slot = nil
        if frame:IsShown() and not dragging[frame] then
            local t, fresh = Saved(info.key), false
            if t then
                t = t * perimeter
            else
                local x, y = Position(frame)
                if x then t, fresh = ToTrack(x, y, hw, hh), true end
            end
            if t then icons[#icons + 1] = { frame = frame, info = info, t = t, fresh = fresh } end
        end
    end
    table.sort(icons, function(a, b) return a.info.key < b.info.key end)
    for _ = 1, #icons do
        local bestIcon, bestSlot, bestD
        for _, icon in ipairs(icons) do
            if not icon.slot then
                for _, slot in ipairs(slots) do
                    if not slot.taken and not slot.blocked then
                        local d = math.abs(icon.t - slot.t) % perimeter
                        d = min(d, perimeter - d)
                        if not bestD or d < bestD then bestIcon, bestSlot, bestD = icon, slot, d end
                    end
                end
            end
        end
        if not bestIcon then break end
        bestIcon.slot, bestSlot.taken = bestSlot, true
        -- The slots this button covers are no longer free.
        for _, slot in ipairs(slots) do
            if Apart(slot, bestSlot) < STEP - 0.5 then slot.blocked = true end
        end
    end
    for _, icon in ipairs(icons) do
        if icon.slot then
            icon.info.slot = icon.slot
            if icon.fresh then Save(icon.info.key, icon.slot.t / perimeter) end
            Place(icon.frame, icon.slot)
        end
    end
end

-- --------------------------------------------------------------------------
-- Dragging
-- --------------------------------------------------------------------------
-- A dragged button is free to go anywhere; the cursor holds it.
local function Follow(frame)
    local x, y = GetCursorPosition()
    local scale = frame:GetEffectiveScale()
    placing = true
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / scale, y / scale)
    placing = false
end

-- If an addon moves the button while it is dragged (LibDBIcon holds it to
-- the edge) the cursor still wins: the SetPoint hook puts it back at once,
-- and this frame keeps it there. It only runs during a drag.
local driver = CreateFrame("Frame")
local function StopDriver() driver:SetScript("OnUpdate", nil) end
local function StartDriver(frame)
    driver:SetScript("OnUpdate", function() Follow(frame) end)
end

-- Puts the button on the slot target, or beside it. A little over a neighbour
-- it takes the nearest clear place. Otherwise the buttons next to it on that
-- side are pushed away, each only as far as it takes to clear it, and so on
-- down the row. A side whose push would reach a corner stays where it is, and
-- the button moves away from it until it fits. Nothing fits: false.
local function PlaceAmong(frame, info, target, hw, hh, perimeter)
    local sides = Sides(hw, hh)
    local length = sides[target.side][1]
    local start = 0
    for i = 1, target.side - 1 do start = start + sides[i][1] end
    local low, high = CORNER_KEEP, length - CORNER_KEEP
    local along, covering = {}, {}
    for other, otherInfo in pairs(tracked) do
        local slot = otherInfo.slot
        if other ~= frame and slot then
            if slot.side == target.side then
                along[#along + 1] = { info = otherInfo, d = slot.d }
            else
                covering[#covering + 1] = slot
            end
        end
    end
    table.sort(along, function(a, b) return a.d < b.d end)

    local function Clear(p)
        local x, y = sides[target.side][2](p)
        for _, slot in ipairs(covering) do
            if Apart(slot, { x = x, y = y }) < STEP - 0.5 then return false end
        end
        return true
    end
    local function Left(p)
        local moves, previous = {}, p
        for i = #along, 1, -1 do
            local button = along[i]
            if button.d < p then
                local d = min(button.d, previous - STEP)
                if d < button.d then
                    if d < low then return nil end
                    moves[button.info] = d
                end
                previous = d
            end
        end
        return moves
    end
    local function Right(p)
        local moves, previous = {}, p
        for i = 1, #along do
            local button = along[i]
            if button.d >= p then
                local d = max(button.d, previous + STEP)
                if d > button.d then
                    if d > high then return nil end
                    moves[button.info] = d
                end
                previous = d
            end
        end
        return moves
    end

    local p, pace = target.d, STEP / 4
    local nearest, away = STEP, 1
    for _, button in ipairs(along) do
        if math.abs(button.d - p) < nearest then
            nearest, away = math.abs(button.d - p), button.d > p and -1 or 1
        end
    end
    for _, slot in ipairs(covering) do nearest = min(nearest, Apart(slot, target)) end
    if STEP - nearest > 0.5 and STEP - nearest <= pace + 0.5 then
        for shift = pace, STEP, pace do
            for _, direction in ipairs({ away, -away }) do
                local q = p + direction * shift
                if q >= low and q <= high and Clear(q) then
                    local l, r = Left(q), Right(q)
                    if l and r and next(l) == nil and next(r) == nil then
                        Save(info.key, (start + q) / perimeter)
                        return true
                    end
                end
            end
        end
    end
    local left, right
    while p >= low and p <= high and Clear(p) do
        left, right = Left(p), Right(p)
        if left and right then break end
        if not left and not right then return false end
        -- The side that cannot move is shouldered; the button goes the other way.
        p = p + (left and -pace or pace)
        left, right = nil, nil
    end
    if not (left and right) then return false end
    Save(info.key, (start + p) / perimeter)
    for moved, d in pairs(left) do Save(moved.key, (start + d) / perimeter) end
    for moved, d in pairs(right) do Save(moved.key, (start + d) / perimeter) end
    return true
end

-- Let go: swap, nudge, push or back (see the top of the file).
local function Drop(frame)
    local info = tracked[frame]
    local x, y = Position(frame)
    if info and x and info.from then
        local hw, hh = Half()
        local slots, perimeter = BuildSlots(hw, hh)
        local target, best
        for _, slot in ipairs(slots) do
            local d = math.sqrt((slot.x - x) ^ 2 + (slot.y - y) ^ 2)
            if d <= SNAP_RANGE and (not best or d < best) then target, best = slot, d end
        end
        if target and math.abs(target.t - info.from) > 0.5 then
            local occupant, near = nil, STEP / 4 + 0.5
            for other, otherInfo in pairs(tracked) do
                local slot = otherInfo.slot
                if other ~= frame and slot and Apart(slot, target) < near then
                    occupant, near = otherInfo, Apart(slot, target)
                end
            end
            if occupant then
                Save(info.key, occupant.slot.t / perimeter)
                Save(occupant.key, info.from / perimeter)
            else
                PlaceAmong(frame, info, target, hw, hh, perimeter)
            end
        end
    end
    if info then info.from = nil end
    Slots.Relayout()
end

-- --------------------------------------------------------------------------
-- Picking buttons up
-- --------------------------------------------------------------------------
local function Track(frame, key, lib, foreign)
    if tracked[frame] then return end
    local info = { key = key, lib = lib, foreign = foreign }
    if foreign then
        local x, y = Position(frame)
        if x then info.home = { x, y, Minimap:GetWidth() / 2 } end
    end
    tracked[frame] = info
    hooksecurefunc(frame, "SetPoint", function(self)
        if placing or not SlotsOn() then return end
        if dragging[self] then return Follow(self) end
        local slot = tracked[self] and tracked[self].slot
        if slot then Place(self, slot) end
    end)
    -- A button its addon never made draggable can be dragged too.
    if not frame:GetScript("OnDragStart") and frame.RegisterForDrag then
        frame:RegisterForDrag("LeftButton")
    end
    frame:HookScript("OnDragStart", function(self)
        if not SlotsOn() then return end
        dragging[self] = true
        tracked[self].from = tracked[self].slot and tracked[self].slot.t
        -- LibDBIcon moves its button itself while it is dragged, and saves
        -- that; here the cursor does it.
        if tracked[self].lib and self:GetScript("OnUpdate") then self:SetScript("OnUpdate", nil) end
        if self.StopMovingOrSizing then self:StopMovingOrSizing() end
        StartDriver(self)
        Follow(self)
    end)
    frame:HookScript("OnDragStop", function(self)
        if not dragging[self] then return end
        dragging[self] = nil
        StopDriver()
        Drop(self)
    end)
end

function Slots.Scan()
    if not (SlotsOn() or SizeOn()) then return end
    local lib = Lib()
    local libButtons = {}
    for name, button in pairs(lib and lib.objects or {}) do
        libButtons[button] = true
        Track(button, "lib:" .. name, true, false)
    end
    -- Our own button is an addon button like the rest.
    local mine = ns.MinimapButton.button
    if mine then Track(mine, "frame:Forever Square Minimap", true, false) end
    for _, frame in ipairs(ns.ForeignButtons(libButtons)) do
        if not tracked[frame] then
            local name = frame:GetName()
            if not name then nextAnon = nextAnon + 1 end
            Track(frame, name and ("frame:" .. name) or ("anon:" .. nextAnon), false, true)
        end
    end
    for frame, info in pairs(tracked) do ApplySize(frame, info) end
    Slots.Relayout()
end

-- The settings changed: take the buttons, or give them back.
function Slots.Apply()
    -- Turned on: every button goes to the slot nearest to where it is now.
    if SlotsOn() and not wasOn then DB().slotPlaces = nil end
    wasOn = SlotsOn()
    Slots.Scan()
    if SlotsOn() then return end
    for frame, info in pairs(tracked) do
        ApplySize(frame, info)
        Restore(frame, info)
    end
    local lib = Lib()
    if lib and lib.SetButtonRadius then lib:SetButtonRadius(lib.radius or 5) end
    ns.MinimapButton.Place()
end

-- Addons load one after the other and register their buttons late; one scan
-- shortly after the last of them is enough.
local function Soon()
    if pending or not (SlotsOn() or SizeOn()) then return end
    pending = true
    C_Timer.After(2, function()
        pending = false
        Slots.Scan()
    end)
end

local registered = false
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_ENTERING_WORLD" and not registered then
        registered = true
        wasOn = SlotsOn()
        local lib = Lib()
        if lib and lib.RegisterCallback then lib.RegisterCallback(Slots, "LibDBIcon_IconCreated", Soon) end
    end
    Soon()
end)
