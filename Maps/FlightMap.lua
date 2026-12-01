-- Maps/FlightMap.lua
-- WoW Forever only. A bigger flight map in place of the small TaxiFrame: the
-- continent's own world-map art in a window you can size, move, zoom and drag,
-- flight points in their faction's colour, the route to wherever you hover,
-- how long the flight takes (estimated until you have flown it, then the real
-- time), a bar counting the flight down, and each character's known flight
-- points and routes drawn on the world map.
--
-- The idea is Enhanced Flight Map Forever's. That addon has no licence, so
-- none of its code is used here; it was read for behaviour only, and it was
-- the source for two Forever facts this file relies on:
--   * the legacy taxi API (NumTaxiNodes, TaxiNodeGetType, TakeTaxiNode...) is
--     authoritative for what you can fly to; C_TaxiMap's slot indices can
--     disagree with it, so its nodes are matched to the slots by slot AND
--     name, or by a name that only one slot has.
--   * C_TaxiMap's isUndiscovered being false does not prove the character
--     knows a point, so "known" is what this character has been offered at a
--     flight master since this was installed.
-- Waits while Enhanced Flight Map Forever itself is loaded.
--
-- The map is Blizzard's MapCanvas (zoom, pan and the art tiles) built in Lua;
-- the pins and lines are our own plain frames on its canvas, laid out by the
-- same code on the world map (an ordinary data provider there).

local addonName, ns = ...
local BH = ns.BH

if not BH.IS_FOREVER then return end

local FM = {}
ns.FlightMap = FM

local SQ_COLORS = ns.SQ_COLORS
local PREFIX = "|cff33cc99Squizzumables:|r "

local settingsView = setmetatable({}, { __index = function(_, k)
    local s = BH.settings
    local v = s and s[k]
    if v == nil and BH.defaultSettings then v = BH.defaultSettings[k] end
    return v
end })
local function Settings() return settingsView end

function FM.OtherAddon()
    return C_AddOns.IsAddOnLoaded("EnhancedFlightMap") and true or false
end
local function Active() return BH.settings and BH.settings.fmEnabled and not FM.OtherAddon() end
local function Apply() if FM.Apply then FM.Apply() end end

-- Account-wide: window placement, flight times (the same for every
-- character) and each character's known network.
local function Store()
    if type(SquizzumablesDB) ~= "table" then return { times = {}, chars = {} } end
    local d = SquizzumablesDB.flightMap
    if type(d) ~= "table" then d = {}; SquizzumablesDB.flightMap = d end
    if type(d.times) ~= "table" then d.times = {} end
    if type(d.chars) ~= "table" then d.chars = {} end
    return d
end

local function CharKey()
    local guid = UnitGUID("player")
    if type(guid) == "string" and guid ~= "" and canaccessvalue(guid) then return guid end
end

local MIN_WIDTH, MAX_WIDTH, DEFAULT_WIDTH = 700, 1800, 1000
local TITLE_H = 26
local MAX_ZOOM = 4          -- times the whole-continent view
-- Yards a second along the real path (FlightPaths_Forever.lua), measured in
-- game. A hop missing from that table falls back to the straight line times
-- PATH_DETOUR, the real paths' typical excess over it.
local TAXI_SPEED = 30
local PATH_DETOUR = 1.25

local FILTER_ITEMS = {
    { text = "All Flight Points", value = "all" },
    { text = "Alliance and Neutral", value = "Alliance" },
    { text = "Horde and Neutral", value = "Horde" },
    { text = "Neutral Only", value = "Neutral" },
}
local FILTER_LABEL = { all = "All", Alliance = "Alliance", Horde = "Horde", Neutral = "Neutral" }
local FILTER_NEXT = { all = "Alliance", Alliance = "Horde", Horde = "Neutral", Neutral = "all" }

-- ============================================================================
-- Settings
-- ============================================================================

local function Refresh() if FM.Refresh then FM.Refresh() end end

FM.SETTINGS = ns.Settings.Describe({
    master = "fmEnabled",
    apply = Apply,
    pages = {
        { key = "general", label = "General", rows = {
            { key = "fmEnabled", type = "check", default = true, label = "Bigger Flight Map",
              tip = "A flight map you can resize, move, zoom and drag, in place of the small one.\n\n"
                .. "Waits while Enhanced Flight Map Forever is loaded.",
              apply = function(v)
                  if v and FM.OtherAddon() then
                      print(PREFIX .. "Enhanced Flight Map Forever is loaded, so its flight map is used. "
                          .. "Disable it and /reload to use this one.")
                  end
              end },
            { key = "fmWidth", type = "slider", default = DEFAULT_WIDTH, min = MIN_WIDTH, max = MAX_WIDTH,
              step = 10, label = "Window Width", tip = "The height follows the continent's shape.",
              apply = function() if FM.Fit then FM.Fit() end end },
            { type = "button", label = "Reset Size and Position", width = 180, height = 24,
              onClick = function()
                  Store().pos = nil
                  BH.settings.fmWidth = DEFAULT_WIDTH
                  BH:SaveSettings()
                  if FM.Fit then FM.Fit() end
                  if ns.Rows and ns.Rows.RefreshAll then ns.Rows.RefreshAll() end
              end },
            { type = "text", label = "Scroll to zoom, drag to move the map, left-click to zoom in and right-click "
                .. "to zoom out. Click a flight point to fly there." },
            { type = "header", label = "FLIGHT POINTS" },
            { key = "fmFilter", type = "dropdown", default = "all", items = FILTER_ITEMS,
              label = "Show", tip = "Your current flight master is always shown. Also on the map's title bar.",
              apply = Refresh },
            { key = "fmUndiscovered", type = "check", default = false, label = "Show Undiscovered Flight Points",
              tip = "Greyed out. On the world map too.", apply = Refresh },
            { key = "fmOpposing", type = "check", default = false, label = "Show the Other Faction's",
              tip = "On the world map too.", apply = Refresh },
            { type = "header", label = "FLIGHT TIMES" },
            { key = "fmTimes", type = "check", default = true, label = "Flight Time in the Tooltip",
              tip = "Estimated (marked ~) until you have flown that route, then the time it really took." },
            { key = "fmBar", type = "check", default = true, label = "Flight Timer Bar",
              tip = "Counts the flight down. Drag it to move it." },
            { type = "header", label = "WORLD MAP" },
            { key = "fmWorldMap", type = "check", default = true, label = "Your Flight Paths on the World Map",
              tip = "The flight points and routes this character has been offered at a flight master, on the "
                .. "continent and zone maps. Also a button on the world map.", apply = Refresh },
            { key = "fmWorldMapLines", type = "check", default = false, label = "Routes Between Them",
              tip = "Lines between the flight points on the world map. Off shows the points only.",
              apply = Refresh },
        } },
    },
})

function BH:BuildFlightMapTab(parent)
    ns.Settings.Build(FM.SETTINGS, parent)
end

-- ============================================================================
-- Helpers
-- ============================================================================

-- Dressed like Blizzard's skinned windows while the Skins module's skin for
-- them is on (Flight Maps, or World Map for the world map's button); our
-- options look otherwise. Decided when each piece is made, so turning a
-- skin on or off shows after a /reload, as the Skins module's own do.
local function SkinOn(key)
    local SK = ns.Skins
    return SK and SK.IsOn and SK.IsOn(key) or false
end

local function ValidXY(x, y)
    return type(x) == "number" and type(y) == "number" and x == x and y == y
        and x >= 0 and x <= 1 and y >= 0 and y <= 1
end

local function Call(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, a, b, c, d = pcall(fn, ...)
    if ok then return a, b, c, d end
end

local function FactionName(v)
    local E = Enum.FlightPathFaction or { Neutral = 0, Horde = 1, Alliance = 2 }
    if v == E.Alliance or v == "Alliance" then return "Alliance" end
    if v == E.Horde or v == "Horde" then return "Horde" end
    if v == E.Neutral or v == "Neutral" then return "Neutral" end
end

local FACTION_RGB = {
    Alliance = { 0.35, 0.65, 1 },
    Horde    = { 1, 0.32, 0.22 },
    Neutral  = { 1, 0.82, 0.3 },
}
local function FactionRGB(f)
    local c = FACTION_RGB[f]
    if c then return c[1], c[2], c[3] end
    return 0.85, 0.85, 0.85
end

local function IsOpposing(f)
    local mine = UnitFactionGroup("player")
    return (mine == "Alliance" and f == "Horde") or (mine == "Horde" and f == "Alliance")
end

local function PassesFilter(f)
    local filter = Settings().fmFilter or "all"
    if filter == "all" then return true end
    if filter == "Neutral" then return f == "Neutral" end
    return f == filter or f == "Neutral" or f == nil
end

local function Clock(seconds)
    local whole = math.ceil(math.max(0, seconds))
    return ("%d:%02d"):format(math.floor(whole / 60), whole % 60)
end

-- The part of a segment inside the unit square (Liang-Barsky), or nothing.
local function Clip(x1, y1, x2, y2)
    local dx, dy, t0, t1 = x2 - x1, y2 - y1, 0, 1
    local p = { -dx, dx, -dy, dy }
    local q = { x1, 1 - x1, y1, 1 - y1 }
    for i = 1, 4 do
        if p[i] == 0 then
            if q[i] < 0 then return end
        else
            local t = q[i] / p[i]
            if p[i] < 0 then
                if t > t1 then return end
                if t > t0 then t0 = t end
            else
                if t < t0 then return end
                if t < t1 then t1 = t end
            end
        end
    end
    return x1 + t0 * dx, y1 + t0 * dy, x1 + t1 * dx, y1 + t1 * dy
end

-- ============================================================================
-- Pins and lines on a map canvas (our flight map and the world map)
-- ============================================================================
--
-- Children of the canvas, so they pan and clip with it. Pins are scaled by
-- 1/canvas scale to stay one size at every zoom, so their offsets are given
-- in that scaled space; lines are thickened the same way.

local Layer = {}
Layer.__index = Layer

local function NewLayer(map, lineLevel, pinLevel)
    local canvas = map:GetCanvas()
    local L = setmetatable({ map = map, pins = {}, lines = {}, nPins = 0, nLines = 0 }, Layer)
    L.lineFrame = CreateFrame("Frame", nil, canvas)
    L.lineFrame:SetAllPoints(canvas)
    L.pinFrame = CreateFrame("Frame", nil, canvas)
    L.pinFrame:SetAllPoints(canvas)
    L.lineLevel, L.pinLevel = lineLevel, pinLevel
    L:Levels()
    return L
end

function Layer:Levels()
    local base = self.map:GetCanvas():GetFrameLevel()
    local lineLevel = type(self.lineLevel) == "function" and self.lineLevel() or (base + (self.lineLevel or 20))
    local pinLevel = type(self.pinLevel) == "function" and self.pinLevel() or (base + (self.pinLevel or 40))
    self.lineFrame:SetFrameLevel(lineLevel)
    self.pinFrame:SetFrameLevel(pinLevel)
end

function Layer:Clear()
    for i = 1, self.nPins do self.pins[i]:Hide(); self.pins[i].node = nil end
    for i = 1, self.nLines do self.lines[i]:Hide() end
    self.nPins, self.nLines = 0, 0
end

function Layer:ClearLines()
    for i = 1, self.nLines do self.lines[i]:Hide() end
    self.nLines = 0
end

function Layer:Scale()
    return math.max(self.map:GetCanvasScale() or 1, 0.01)
end

function Layer:AddLine(x1, y1, x2, y2, thickness, r, g, b, a)
    self.nLines = self.nLines + 1
    local line = self.lines[self.nLines]
    if not line then
        line = self.lineFrame:CreateLine(nil, "ARTWORK")
        line:SetTexture("Interface\\Buttons\\WHITE8X8")
        self.lines[self.nLines] = line
    end
    line.x1, line.y1, line.x2, line.y2, line.thickness = x1, y1, x2, y2, thickness
    line:SetVertexColor(r, g, b, a)
    self:PlaceLine(line)
    line:Show()
    return line
end

function Layer:PlaceLine(line)
    local canvas = self.map:GetCanvas()
    local w, h = canvas:GetWidth(), canvas:GetHeight()
    line:ClearAllPoints()
    line:SetStartPoint("TOPLEFT", self.lineFrame, line.x1 * w, -line.y1 * h)
    line:SetEndPoint("TOPLEFT", self.lineFrame, line.x2 * w, -line.y2 * h)
    line:SetThickness(line.thickness / self:Scale())
end

function Layer:AddPin(node, size, setup)
    self.nPins = self.nPins + 1
    local pin = self.pins[self.nPins]
    if not pin then
        pin = CreateFrame("Button", nil, self.pinFrame)
        pin.Icon = pin:CreateTexture(nil, "ARTWORK")
        pin.Icon:SetAllPoints()
        if setup then setup(pin) end
        self.pins[self.nPins] = pin
    end
    pin.node = node
    pin:SetSize(size, size)
    self:PlacePin(pin)
    pin:Show()
    return pin
end

function Layer:PlacePin(pin)
    local canvas = self.map:GetCanvas()
    local s = self:Scale()
    pin:SetScale(1 / s)
    pin:ClearAllPoints()
    pin:SetPoint("CENTER", self.pinFrame, "TOPLEFT",
        pin.node.x * canvas:GetWidth() * s, -pin.node.y * canvas:GetHeight() * s)
end

function Layer:Relayout()
    for i = 1, self.nPins do self:PlacePin(self.pins[i]) end
    for i = 1, self.nLines do self:PlaceLine(self.lines[i]) end
end

local function TintPin(pin, hovered)
    local node = pin.node
    if not node then return end
    local lift = hovered and 0.5 or 0
    local r, g, b, a
    if node.kind == "CURRENT" then
        r, g, b, a = 1, 1, 1, 1
    elseif not node.known then
        r, g, b, a = 0.6, 0.6, 0.6, 0.6
    else
        r, g, b = FactionRGB(node.faction)
        a = (node.kind == "UNREACHABLE") and 0.6 or 1
    end
    pin.Icon:SetDesaturated(not node.known and node.kind ~= "CURRENT")
    pin.Icon:SetVertexColor(r + (1 - r) * lift, g + (1 - g) * lift, b + (1 - b) * lift, a + (1 - a) * lift)
end

local function PinTexture(node)
    if node.kind == "CURRENT" then return "Interface\\TaxiFrame\\UI-Taxi-Icon-Green" end
    if node.kind == "DISTANT" then return "Interface\\TaxiFrame\\UI-Taxi-Icon-Nub" end
    return "Interface\\TaxiFrame\\UI-Taxi-Icon-White"
end

local function FactionLine(node)
    if node.faction then
        local r, g, b = FactionRGB(node.faction)
        local label = node.faction == "Alliance" and (FACTION_ALLIANCE or "Alliance")
            or node.faction == "Horde" and (FACTION_HORDE or "Horde") or "Neutral"
        GameTooltip:AddLine(label, r, g, b)
    end
end

-- ============================================================================
-- Reading the flight master
-- ============================================================================

local session -- the open flight master: { mapID, nodes, bySlot, slots }

local function ReadSlots()
    local slots, byName = {}, {}
    for i = 1, NumTaxiNodes() do
        local kind = TaxiNodeGetType(i)
        if kind and kind ~= "NONE" then
            local name = TaxiNodeName(i)
            slots[i] = { index = i, kind = kind, name = name }
            if type(name) == "string" and name ~= "" then
                -- Two slots with one name: never guess between them.
                if byName[name] == nil then byName[name] = i else byName[name] = false end
            end
        end
    end
    -- Everything a flight can pass through must be on the map we draw.
    local needed = {}
    for i, slot in pairs(slots) do
        if slot.kind == "CURRENT" or slot.kind == "REACHABLE" then needed[i] = true end
        if slot.kind == "REACHABLE" then
            for hop = 1, GetNumRoutes(i) do
                local a, b = TaxiGetNodeSlot(i, hop, true), TaxiGetNodeSlot(i, hop, false)
                if slots[a] then needed[a] = true end
                if slots[b] then needed[b] = true end
            end
        end
    end
    return slots, byName, needed
end

-- C_TaxiMap's nodes on one map, matched to the slots. Nothing unless every
-- slot a flight needs is matched exactly once.
local function MatchNodes(mapID, slots, byName, needed)
    local layers = Call(C_Map.GetMapArtLayers, mapID)
    if not (layers and layers[1] and layers[1].layerWidth and layers[1].layerWidth > 0) then return end
    local raw = Call(C_TaxiMap.GetAllTaxiNodes, mapID)
    if type(raw) ~= "table" then return end
    local picks = {}
    for _, r in ipairs(raw) do
        if r.position and not r.isMapLayerTransition and type(r.name) == "string" then
            local x, y = r.position:GetXY()
            if ValidXY(x, y) then
                local direct = slots[r.slotIndex] and slots[r.slotIndex].name == r.name
                local idx = direct and r.slotIndex or byName[r.name]
                if idx and slots[idx] then
                    local prev = picks[idx]
                    local cand = { nodeID = r.nodeID, x = x, y = y, direct = direct and true or false }
                    if prev == nil then
                        picks[idx] = cand
                    elseif prev then
                        if cand.direct and not prev.direct then
                            picks[idx] = cand
                        elseif cand.direct == prev.direct
                            and (cand.nodeID ~= prev.nodeID or math.abs(cand.x - prev.x) > 1e-6
                                or math.abs(cand.y - prev.y) > 1e-6) then
                            picks[idx] = false
                        end
                    end
                end
            end
        end
    end
    for idx in pairs(needed) do
        if not picks[idx] then return end
    end
    local nodes, bySlot = {}, {}
    for idx, p in pairs(picks) do
        if p then
            local slot = slots[idx]
            local node = { slot = idx, kind = slot.kind, name = slot.name, nodeID = p.nodeID, x = p.x, y = p.y,
                known = slot.kind == "CURRENT" or slot.kind == "REACHABLE" or needed[idx] or false }
            nodes[#nodes + 1] = node
            bySlot[idx] = node
        end
    end
    if #nodes == 0 then return end
    return nodes, bySlot, layers[1]
end

local function KnownOn(mapID)
    local key = CharKey()
    local rec = key and Store().chars[key]
    rec = rec and rec[mapID]
    return rec and rec.nodes or {}
end

-- Every flight point of the map (undiscovered and the other faction's too),
-- joined onto the matched nodes by ID; the rest are information only.
local function AddCatalog(mapID, nodes)
    local byID = {}
    for _, n in ipairs(nodes) do if n.nodeID then byID[n.nodeID] = n end end
    local known = KnownOn(mapID)
    local catalog = Call(C_TaxiMap.GetTaxiNodesForMap, mapID)
    for _, c in ipairs(type(catalog) == "table" and catalog or {}) do
        if c.position and type(c.name) == "string" and c.name ~= "" and not c.name:lower():match("^zzold") then
            local x, y = c.position:GetXY()
            local faction = FactionName(c.faction)
            local live = c.nodeID and byID[c.nodeID]
            if live then
                live.faction = faction
            elseif ValidXY(x, y) then
                local n = { nodeID = c.nodeID, name = c.name, x = x, y = y, faction = faction, info = true,
                    known = (c.nodeID and known[c.nodeID]) and true or false,
                    undiscovered = c.isUndiscovered and true or false }
                nodes[#nodes + 1] = n
                if c.nodeID then byID[c.nodeID] = n end
            end
        end
    end
end

local function NewSession()
    if not (C_TaxiMap and C_TaxiMap.GetAllTaxiNodes) then return end
    local slots, byName, needed = ReadSlots()
    if not next(slots) then return end
    local candidates, seen = {}, {}
    local function Add(id)
        if type(id) == "number" and id > 0 and not seen[id] then
            seen[id] = true
            candidates[#candidates + 1] = id
        end
    end
    -- The continent first: every route must fit on the map.
    local mapID, guard = C_Map.GetBestMapForUnit("player"), 0
    while mapID and mapID > 0 and guard < 20 do
        guard = guard + 1
        local info = C_Map.GetMapInfo(mapID)
        if info and info.mapType == Enum.UIMapType.Continent then Add(mapID) end
        mapID = info and info.parentMapID
    end
    Add(C_Map.GetBestMapForUnit("player"))
    Add(Call(GetTaxiMapID))
    for _, id in ipairs(candidates) do
        local nodes, bySlot, art = MatchNodes(id, slots, byName, needed)
        if nodes then
            local info = C_Map.GetMapInfo(id)
            local s = { mapID = id, nodes = nodes, bySlot = bySlot, slots = slots, art = art,
                continent = info and info.mapType == Enum.UIMapType.Continent }
            AddCatalog(id, nodes)
            return s
        end
    end
end

-- This character's network on this continent, merged with what it knew before.
local function Record(s)
    local key = CharKey()
    if not (s and s.continent and key) then return end
    local chars = Store().chars
    chars[key] = chars[key] or {}
    local rec = chars[key][s.mapID]
    if type(rec) ~= "table" then rec = {}; chars[key][s.mapID] = rec end
    rec.nodes = type(rec.nodes) == "table" and rec.nodes or {}
    rec.edges = type(rec.edges) == "table" and rec.edges or {}
    for _, n in ipairs(s.nodes) do
        if not n.info and n.known and n.nodeID then
            rec.nodes[n.nodeID] = { name = n.name, x = n.x, y = n.y, faction = n.faction }
        end
    end
    for i, slot in pairs(s.slots) do
        if slot.kind == "REACHABLE" then
            for hop = 1, GetNumRoutes(i) do
                local a = s.bySlot[TaxiGetNodeSlot(i, hop, true)]
                local b = s.bySlot[TaxiGetNodeSlot(i, hop, false)]
                if a and b and a.nodeID and b.nodeID and a.nodeID ~= b.nodeID then
                    local lo, hi = math.min(a.nodeID, b.nodeID), math.max(a.nodeID, b.nodeID)
                    rec.edges[lo .. ":" .. hi] = true
                end
            end
        end
    end
end

-- ============================================================================
-- Flight times
-- ============================================================================

-- The route to a slot as node IDs ("12>34>56"), its time and whether that
-- time was measured. Nothing when the route can't be named.
local function Route(slot)
    if not (session and session.bySlot[slot]) then return end
    local count = GetNumRoutes(slot)
    if type(count) ~= "number" or count < 1 or count > 64 then return end
    local ids, estimate = {}, 0
    local w, h = Call(C_Map.GetMapWorldSize, session.mapID)
    local prev
    for hop = 1, count do
        local a = session.bySlot[TaxiGetNodeSlot(slot, hop, true)]
        local b = session.bySlot[TaxiGetNodeSlot(slot, hop, false)]
        if not (a and b and a.nodeID and b.nodeID) then return end
        if prev and prev ~= a then return end
        if hop == 1 then ids[1] = a.nodeID end
        ids[#ids + 1] = b.nodeID
        prev = b
        local yards = ns.FlightPathYards and ns.FlightPathYards[a.nodeID]
        yards = yards and yards[b.nodeID]
        if not estimate then
            -- already unknown
        elseif yards then
            estimate = estimate + yards / TAXI_SPEED
        elseif type(w) == "number" and type(h) == "number" and w > 0 and h > 0 then
            local dx, dy = (b.x - a.x) * w, (b.y - a.y) * h
            estimate = estimate + math.sqrt(dx * dx + dy * dy) * PATH_DETOUR / TAXI_SPEED
        else
            estimate = nil
        end
    end
    local key = table.concat(ids, ">")
    local measured = Store().times[key]
    if type(measured) == "number" and measured > 0 then return key, measured, true, count end
    return key, estimate, false, count
end

local function AddTimeLine(slot)
    if not Settings().fmTimes then return end
    local _, seconds, measured, legs = Route(slot)
    local text
    if seconds then
        text = ("Flight time: %s%s"):format(measured and "" or "~", Clock(seconds))
    else
        text = "Flight time: unknown"
    end
    if legs and legs > 1 then text = text .. (" (%d stops)"):format(legs - 1) end
    GameTooltip:AddLine(text, 0.95, 0.83, 0.48)
end

local flight -- the flight being timed: { key, name, seconds, measured, asked, started }
local bar

local function SaveBarPos()
    local x, y = bar:GetCenter()
    if not (x and y) then return end
    local s = bar:GetEffectiveScale() / UIParent:GetEffectiveScale()
    Store().barPos = { x = x * s / UIParent:GetWidth(), y = y * s / UIParent:GetHeight() }
end

local function GetBar()
    if bar then return bar end
    bar = CreateFrame("Frame", "SquizzumablesFlightBar", UIParent, "BackdropTemplate")
    bar:SetSize(260, 20)
    bar:SetFrameStrata("MEDIUM")
    bar:SetClampedToScreen(true)
    bar:SetMovable(true)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", bar.StartMoving)
    bar:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SaveBarPos()
    end)
    if SkinOn("taxi") then
        ns.Skins.Backdrop(bar, "panel")
        ns.Skins.Shadow(bar)
    else
        ns.ApplySQBackdrop(bar, SQ_COLORS.panelSolid, SQ_COLORS.border)
    end
    local fill = CreateFrame("StatusBar", nil, bar)
    fill:SetPoint("TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", -1, 1)
    fill:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    bar.Fill = fill
    bar.Time = fill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bar.Time:SetPoint("RIGHT", -5, 0)
    bar.Name = fill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bar.Name:SetPoint("LEFT", 5, 0)
    bar.Name:SetPoint("RIGHT", bar.Time, "LEFT", -6, 0)
    bar.Name:SetJustifyH("LEFT")
    bar.Name:SetWordWrap(false)
    local pos = Store().barPos
    bar:ClearAllPoints()
    if type(pos) == "table" and ValidXY(pos.x, pos.y) then
        bar:SetPoint("CENTER", UIParent, "BOTTOMLEFT", pos.x * UIParent:GetWidth(), pos.y * UIParent:GetHeight())
    else
        bar:SetPoint("TOP", UIParent, "TOP", 0, -160)
    end
    return bar
end

local ticker = CreateFrame("Frame")
ticker:Hide()

local function StopTiming()
    flight = nil
    ticker:Hide()
    if bar then bar:Hide() end
end

local function OnTaxi()
    local v = UnitOnTaxi("player")
    if not canaccessvalue(v) then return nil end
    return v and true or false
end

local elapsedSince = 0
ticker:SetScript("OnUpdate", function(_, elapsed)
    elapsedSince = elapsedSince + elapsed
    if elapsedSince < 0.1 then return end
    elapsedSince = 0
    if not flight then ticker:Hide(); return end
    local now, onTaxi = GetTime(), OnTaxi()
    if onTaxi == nil then StopTiming(); return end
    if not flight.started then
        if now - flight.asked > 15 then StopTiming(); return end
        if not onTaxi then return end
        flight.started = now
    end
    local duration = now - flight.started
    if not onTaxi then
        -- Landed. A cut-short flight or a blip isn't the route's time.
        if flight.key and not flight.cut and duration >= 5 then Store().times[flight.key] = duration end
        StopTiming()
        return
    end
    if not (Active() and Settings().fmBar) then
        if bar then bar:Hide() end
        return
    end
    local b = GetBar()
    local r, g, bl = ns.GetAccentColor()
    b.Fill:SetStatusBarColor(r, g, bl, 0.85)
    b.Name:SetText(flight.name or "")
    if flight.seconds and duration < flight.seconds then
        b.Fill:SetMinMaxValues(0, flight.seconds)
        b.Fill:SetValue(flight.seconds - duration)
        b.Time:SetText((flight.measured and "" or "~") .. Clock(flight.seconds - duration))
    else
        b.Fill:SetMinMaxValues(0, 1)
        b.Fill:SetValue(0)
        b.Time:SetText("+" .. Clock(duration))
    end
    b:Show()
end)

local function StartTiming(slot)
    if not (Active() and session and session.slots[slot]) then return end
    local ok, key, seconds, measured = pcall(Route, slot)
    flight = { key = ok and key or nil, seconds = ok and seconds or nil, measured = ok and measured or false,
        name = session.slots[slot].name, asked = GetTime() }
    elapsedSince = 0
    ticker:Show()
end

-- ============================================================================
-- The window
-- ============================================================================

local win, canvas, layer, origShow
local suppressClose = false
local hovered -- the pin whose route is drawn

local function Visible(node)
    if node.kind == "CURRENT" then return true end
    if node.kind == "DISTANT" then return false end -- shown only on a hovered route
    if not PassesFilter(node.faction) then return false end
    if node.info then
        if IsOpposing(node.faction) then return Settings().fmOpposing and true or false end
        if not node.known then return Settings().fmUndiscovered and true or false end
    end
    return true
end

local function PinSize(node)
    if node.kind == "CURRENT" or node.kind == "REACHABLE" then return 24 end
    if node.kind == "DISTANT" then return 14 end
    return 18
end

local distantPins = {} -- [slot] = pin, kept hidden until a hovered route passes through
local zygorSlot          -- the slot Zygor's route flies to, while our map is open

-- Zygor Guides' destination: the flight its current route ends with, the
-- same node its own taxi highlight looks for (taxiFinal), and only when its
-- "highlight taxi" option is on and its guide isn't hidden, as it checks.
local function ZygorDestinationID()
    local zgv = _G.ZygorGuidesViewer
    local profile = type(zgv) == "table" and zgv.db and zgv.db.profile
    if type(profile) ~= "table" or not profile.highlighttaxi then return end
    local rover = LibStub and LibStub("LibRover-1.0", true)
    local results = rover and rover.RESULTS
    if type(results) ~= "table" then return end
    local way = rover.extradata and rover.extradata.waypoint
    if not profile.enable_viewer and type(way) == "table" and way.type == "way" then return end
    for _, node in ipairs(results) do
        if type(node) == "table" and node.type == "taxi" and node.taxiFinal and node.taxinodeID then
            return node.taxinodeID
        end
    end
end

local function RouteTo(slot, thickness, r, g, b, a)
    for hop = 1, GetNumRoutes(slot) do
        local sa, sb = TaxiGetNodeSlot(slot, hop, true), TaxiGetNodeSlot(slot, hop, false)
        local na, nb = session.bySlot[sa], session.bySlot[sb]
        if na and nb then layer:AddLine(na.x, na.y, nb.x, nb.y, thickness, r, g, b, a) end
        if distantPins[sa] then distantPins[sa]:Show() end
        if distantPins[sb] then distantPins[sb]:Show() end
    end
end

-- Lines only. Hovering never hides or re-creates a pin: hiding the pin under
-- the cursor fires its OnLeave, which would redraw again.
local function DrawLines()
    if not (layer and session) then return end
    layer:ClearLines()
    -- One-hop lines from here, as Blizzard draws them.
    for slot, s in pairs(session.slots) do
        if s.kind == "REACHABLE" and TaxiIsDirectFlight(slot) then
            local a = session.bySlot[TaxiGetNodeSlot(slot, 1, true)]
            local b = session.bySlot[TaxiGetNodeSlot(slot, 1, false)]
            if a and b then layer:AddLine(a.x, a.y, b.x, b.y, 3, 0.05, 0.04, 0.02, 0.75) end
        end
    end
    for _, pin in pairs(distantPins) do pin:Hide() end
    -- Zygor's route stays drawn; a hovered one goes over it.
    if zygorSlot then RouteTo(zygorSlot, 4, 0.3, 0.95, 0.45, 0.95) end
    local node = hovered and hovered.node
    if node and node.slot and node.kind == "REACHABLE" then
        RouteTo(node.slot, 4, 1, 0.78, 0.15, 0.95)
    end
end

-- A pulsing ring round Zygor's destination.
local function ZygorRing(pin, on)
    if not pin.Ring then
        if not on then return end
        local ring = pin:CreateTexture(nil, "BACKGROUND")
        ring:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
        ring:SetBlendMode("ADD")
        ring:SetVertexColor(0.3, 1, 0.45)
        ring:SetPoint("CENTER")
        local pulse = ring:CreateAnimationGroup()
        pulse:SetLooping("BOUNCE")
        local fade = pulse:CreateAnimation("Alpha")
        fade:SetFromAlpha(1)
        fade:SetToAlpha(0.35)
        fade:SetDuration(0.7)
        pin.Ring, pin.RingPulse = ring, pulse
    end
    local size = pin:GetWidth() * 2.6
    pin.Ring:SetSize(size, size)
    pin.Ring:SetShown(on)
    if on then pin.RingPulse:Play() else pin.RingPulse:Stop() end
end

local function PinEnter(pin)
    local node = pin.node
    if not node then return end
    TintPin(pin, true)
    GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
    GameTooltip:AddLine(node.name or "?", 1, 1, 1, true)
    FactionLine(node)
    if node.kind == "REACHABLE" then
        if node.slot == zygorSlot then GameTooltip:AddLine("Zygor's route flies here", 0.3, 1, 0.45) end
        GameTooltip_AddMoneyLine(GameTooltip, TaxiNodeCost(node.slot))
        AddTimeLine(node.slot)
        GameTooltip:AddLine("Click to fly here", 0.55, 0.55, 0.58)
        hovered = pin
        DrawLines()
    elseif node.kind == "CURRENT" then
        GameTooltip:AddLine(TAXINODEYOUAREHERE or "You are here", 0.3, 1, 0.3, true)
    elseif node.kind == "DISTANT" and not node.known then
        GameTooltip:AddLine("Not discovered", 1, 0.45, 0.3, true)
    elseif node.kind == "DISTANT" then
        GameTooltip:AddLine("On the way", 0.9, 0.9, 0.9, true)
    elseif node.info and IsOpposing(node.faction) then
        GameTooltip:AddLine("The other faction's", 1, 0.45, 0.3, true)
    elseif node.info and not node.known then
        GameTooltip:AddLine(node.undiscovered and "Not discovered" or "Not discovered (or not offered here yet)",
            1, 0.45, 0.3, true)
    else
        GameTooltip:AddLine("No route from here", 1, 0.45, 0.3, true)
    end
    GameTooltip:Show()
end

local function PinLeave(pin)
    GameTooltip:Hide()
    TintPin(pin, false)
    if hovered == pin then
        hovered = nil
        DrawLines()
    end
end

local function SetupFlightPin(pin)
    pin:RegisterForClicks("LeftButtonUp")
    pin:SetScript("OnEnter", PinEnter)
    pin:SetScript("OnLeave", PinLeave)
    pin:SetScript("OnClick", function(self)
        local node = self.node
        if node and node.slot and session and TaxiNodeGetType(node.slot) == "REACHABLE" then
            -- Timed first: taking the flight closes the flight master.
            pcall(StartTiming, node.slot)
            TakeTaxiNode(node.slot)
        end
    end)
end

-- Every pin, then the lines.
local function Draw()
    if not (layer and session) then return end
    hovered = nil
    layer:Clear()
    wipe(distantPins)
    zygorSlot = nil
    local ok, zygorID = pcall(ZygorDestinationID)
    if ok and zygorID then
        for _, node in ipairs(session.nodes) do
            if node.nodeID == zygorID and node.slot and node.kind == "REACHABLE" then zygorSlot = node.slot end
        end
    end
    local knownHere = KnownOn(session.mapID)
    -- Information-only points first, so live ones draw over them.
    for pass = 1, 2 do
        for _, node in ipairs(session.nodes) do
            local distant = node.kind == "DISTANT"
            local zygor = zygorSlot ~= nil and node.slot == zygorSlot
            -- The flight master lists a point you can't fly to as DISTANT, the
            -- undiscovered ones included, and the catalog doesn't add those
            -- again since they matched a slot. One this character has never
            -- been offered is shown greyed like the other undiscovered points
            -- while that option is on; the rest only on a hovered route.
            local undiscovered = distant and not node.known
                and not (node.nodeID and knownHere[node.nodeID])
                and Settings().fmUndiscovered and not IsOpposing(node.faction) and PassesFilter(node.faction)
            if (pass == 1) == (node.info == true) and (distant or zygor or Visible(node)) then
                local pin = layer:AddPin(node, undiscovered and 18 or PinSize(node), SetupFlightPin)
                pin.Icon:SetTexture(undiscovered and "Interface\\TaxiFrame\\UI-Taxi-Icon-White" or PinTexture(node))
                TintPin(pin, false)
                ZygorRing(pin, zygor)
                if distant and not undiscovered then
                    distantPins[node.slot] = pin
                    pin:Hide()
                end
            end
        end
    end
    DrawLines()
end

local function SavePos()
    local x, y = win:GetCenter()
    if not (x and y) then return end
    local s = win:GetEffectiveScale() / UIParent:GetEffectiveScale()
    Store().pos = { x = x * s / UIParent:GetWidth(), y = y * s / UIParent:GetHeight() }
end

function FM.Fit()
    if not (win and session) then return end
    local width = math.max(MIN_WIDTH, math.min(MAX_WIDTH, Settings().fmWidth or DEFAULT_WIDTH))
    local art = session.art
    local aspect = (art and art.layerHeight and art.layerHeight > 0) and (art.layerWidth / art.layerHeight) or 1.5
    local height = (width - 2) / aspect + TITLE_H + 1
    win:SetSize(width, height)
    local scale = math.min(1, (UIParent:GetWidth() - 40) / width, (UIParent:GetHeight() - 60) / height)
    win:SetScale(scale)
    win:ClearAllPoints()
    local pos = Store().pos
    if type(pos) == "table" and ValidXY(pos.x, pos.y) then
        win:SetPoint("CENTER", UIParent, "BOTTOMLEFT",
            pos.x * UIParent:GetWidth() / scale, pos.y * UIParent:GetHeight() / scale)
    else
        win:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
    canvas:OnFrameSizeChanged()
end

local function UpdateFilterButton()
    if win and win.Filter then
        win.Filter:SetText("Show: " .. (FILTER_LABEL[Settings().fmFilter or "all"] or "All"))
    end
end

local function TitleButton(parent, text, width)
    local b
    if SkinOn("taxi") then
        b = CreateFrame("Button", nil, parent)
        b:SetSize(width, 18)
        b:SetNormalFontObject("GameFontNormalSmall")
        b:SetHighlightFontObject("GameFontHighlightSmall")
        b:SetText(text)
        if text == "X" then
            b:SetText("")
            ns.Skins.Close(b, 12)
        else
            ns.Skins.Button(b, 0, 0, 0, 0)
        end
    else
        b = ns.CreateSQButton(parent, text, width, 18)
    end
    -- Above the title bar, which takes the mouse for dragging.
    b:SetFrameLevel(parent:GetFrameLevel() + 5)
    return b
end

local function CreateWindow()
    if win then return end
    win = CreateFrame("Frame", "SquizzumablesFlightMap", UIParent, "BackdropTemplate")
    win:Hide()
    win:SetFrameStrata("HIGH")
    win:SetToplevel(true)
    win:SetMovable(true)
    win:SetClampedToScreen(true)
    win:EnableMouse(true)
    local skinned = SkinOn("taxi")
    if skinned then
        ns.Skins.Backdrop(win, "panel")
        ns.Skins.Shadow(win)
    else
        ns.ApplySQBackdrop(win, SQ_COLORS.bg, SQ_COLORS.border)
    end

    local title = CreateFrame("Frame", nil, win)
    title:SetPoint("TOPLEFT", 1, -1)
    title:SetPoint("TOPRIGHT", -1, -1)
    title:SetHeight(TITLE_H - 1)
    title:EnableMouse(true)
    title:RegisterForDrag("LeftButton")
    title:SetScript("OnDragStart", function() win:StartMoving() end)
    title:SetScript("OnDragStop", function()
        win:StopMovingOrSizing()
        SavePos()
    end)
    local tbg = title:CreateTexture(nil, "BACKGROUND")
    tbg:SetAllPoints()
    tbg:SetColorTexture(SQ_COLORS.titleBar[1], SQ_COLORS.titleBar[2], SQ_COLORS.titleBar[3], 1)
    local label = title:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("LEFT", 8, 0)
    label:SetText(FLIGHT_MAP or "Flight Map")
    if skinned then
        tbg:Hide() -- the panel shows through, as on Blizzard's skinned windows
    else
        ns.ApplyAccent(label, "text")
    end
    win.Title = label

    local close = TitleButton(title, "X", 22)
    close:SetPoint("RIGHT", title, "RIGHT", -3, 0)
    close:SetScript("OnClick", function() win:Hide() end)

    local options = TitleButton(title, "Options", 70)
    options:SetPoint("RIGHT", close, "LEFT", -4, 0)
    options:SetScript("OnClick", function()
        BH:CreateOptionsPanel()
        if BH.switchTab then BH.switchTab("flightmap") end
    end)

    local blizz = TitleButton(title, "Blizzard's Map", 110)
    blizz:SetPoint("RIGHT", options, "LEFT", -4, 0)
    blizz:SetScript("OnClick", function() FM.UseBlizzard() end)
    blizz:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Switch to Blizzard's small flight map for this flight master.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    blizz:HookScript("OnLeave", function() GameTooltip:Hide() end)

    local filter = TitleButton(title, "Show: All", 120)
    filter:SetPoint("RIGHT", blizz, "LEFT", -4, 0)
    filter:SetScript("OnClick", function()
        BH.settings.fmFilter = FILTER_NEXT[Settings().fmFilter or "all"] or "all"
        BH:SaveSettings()
        UpdateFilterButton()
        GameTooltip:Hide()
        FM.Refresh()
        if ns.Rows and ns.Rows.RefreshAll then ns.Rows.RefreshAll() end
    end)
    filter:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Which flight points to show. Click to change.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    filter:HookScript("OnLeave", function() GameTooltip:Hide() end)
    win.Filter = filter

    -- Blizzard's map canvas, assembled in Lua.
    canvas = CreateFrame("Frame", nil, win)
    canvas:SetPoint("TOPLEFT", 1, -TITLE_H)
    canvas:SetPoint("BOTTOMRIGHT", -1, 1)
    Mixin(canvas, MapCanvasMixin)
    local scroll = CreateFrame("ScrollFrame", nil, canvas, "MapCanvasFrameScrollContainerTemplate")
    scroll:ClearAllPoints()
    scroll:SetAllPoints(canvas)
    canvas.ScrollContainer = scroll
    -- The canvas turns this on to swallow the mouse while it is locked
    -- (EvaluateLockReasons, run from OnLoad). The world map's comes from its
    -- XML; ours is an empty frame over the map, off unless locked.
    local border = CreateFrame("Frame", nil, canvas)
    border:SetAllPoints(canvas)
    border:SetFrameLevel(scroll:GetFrameLevel() + 100)
    border:EnableMouse(false)
    canvas.BorderFrame = border
    canvas:OnLoad()
    canvas:SetScript("OnUpdate", canvas.OnUpdate)
    canvas:SetScript("OnShow", canvas.OnShow)
    canvas:SetScript("OnHide", canvas.OnHide)
    canvas:SetScript("OnEvent", canvas.OnEvent)

    -- Continent art usually has a single zoom level; add steps up to
    -- MAX_ZOOM times the fitted view, reusing the deepest art layer.
    scroll.CreateZoomLevels = function(self)
        MapCanvasScrollControllerMixin.CreateZoomLevels(self)
        local levels, base = self.zoomLevels, self.baseScale
        if not (levels and levels[1] and base) then return end
        local last = levels[#levels]
        while last.scale < base * MAX_ZOOM - 0.001 do
            last = { scale = math.min(last.scale * 1.5, base * MAX_ZOOM), layerIndex = last.layerIndex }
            levels[#levels + 1] = last
        end
        self.zoomAmountPerMouseWheelDelta = base * 0.4
    end
    canvas:SetShouldNavigateOnClick(false)
    canvas:SetShouldPanOnClick(false)
    canvas:SetShouldZoomInOnClick(true)
    canvas:SetMouseWheelZoomMode(MAP_CANVAS_MOUSE_WHEEL_ZOOM_BEHAVIOR_SMOOTH or 1)
    scroll:SetScalingMode("SCALING_MODE_LINEAR")
    scroll.normalizedZoomLerpAmount = 0.3
    scroll.normalizedPanXLerpAmount = 0.3
    scroll.normalizedPanYLerpAmount = 0.3

    layer = NewLayer(canvas, 20, 40)
    local provider = CreateFromMixins(MapCanvasDataProviderMixin)
    function provider:RefreshAllData() Draw() end
    function provider:RemoveAllData() if layer then layer:Clear() end end
    function provider:OnCanvasScaleChanged() if layer then layer:Relayout() end end
    function provider:OnCanvasSizeChanged() if layer then layer:Relayout() end end
    canvas:AddDataProvider(provider)

    win:SetScript("OnShow", function() PlaySound(SOUNDKIT.IG_MAINMENU_OPEN) end)
    win:SetScript("OnHide", function(self)
        self:StopMovingOrSizing()
        GameTooltip:Hide()
        hovered = nil
        if not suppressClose then
            session = nil
            CloseTaxiMap()
        end
        PlaySound(SOUNDKIT.IG_MAINMENU_CLOSE)
    end)
    tinsert(UISpecialFrames, "SquizzumablesFlightMap")
end

local function ShowOurs()
    session = NewSession()
    if not session then return false end
    pcall(Record, session)
    CreateWindow()
    UpdateFilterButton()
    -- Size first, then the map, then show (the canvas draws on show), then
    -- size the canvas again: a hidden frame may not have measured yet, and
    -- the zoom levels are worked out from its size.
    FM.Fit()
    canvas:SetMapID(session.mapID)
    win:Show()
    canvas:OnFrameSizeChanged()
    Draw()
    if FM.RefreshWorldMap then FM.RefreshWorldMap() end
    return true
end

local function HideQuietly()
    if win and win:IsShown() then
        suppressClose = true
        win:Hide()
        suppressClose = false
    end
end

function FM.UseBlizzard()
    if not (win and win:IsShown()) then return end
    HideQuietly()
    session = nil
    if origShow then origShow() end
end

-- Zygor Guides (Forever): its taxi markers' TAXIMAP_OPENED handler assumes
-- that when TaxiFrame isn't shown, retail's FlightMapFrame exists, and
-- indexes it. Neither is true while our map is open, so it errored on every
-- flight master. Its handler only reads the taxi map's texture for Blizzard's
-- window, so with that window closed and no FlightMapFrame it has nothing to
-- do: skip it then, and run it untouched otherwise. Handler swapped in its
-- table (for markers made later) and on the markers that already exist.
--
-- Its taxi highlight (Pointer:HighlightTaxiDestination, which also runs its
-- "take the flight automatically" option) points at Blizzard's
-- TaxiButton<slot>, which TaxiFrame_OnShow creates the first time the small
-- window opens -- never, with ours. Those buttons are made here the way
-- TaxiFrame_OnShow makes them (same names, template, parent and IDs, and
-- NUM_TAXI_BUTTONS raised so Blizzard reuses rather than re-creates them),
-- left hidden: Zygor's marker on them sits in the closed TaxiFrame, and its
-- auto-flight works as before.
local function EnsureTaxiButtons()
    if not (TaxiRouteMap and type(NUM_TAXI_BUTTONS) == "number") then return end
    local n = NumTaxiNodes()
    if n <= NUM_TAXI_BUTTONS then return end
    for i = NUM_TAXI_BUTTONS + 1, n do
        if not _G["TaxiButton" .. i] then
            local b = CreateFrame("Button", "TaxiButton" .. i, TaxiRouteMap, "TaxiButtonTemplate")
            b:SetID(i)
            b:Hide()
        end
    end
    NUM_TAXI_BUTTONS = n
end

--
-- Its LibTaxi reads the flight master's slots (for its flight times and
-- route records) only while TaxiFrame or FlightMapFrame shows, and its
-- TakeTaxiNode hook then indexes the nil it got. The slots come from the
-- taxi API, not from the window, so while a flight master is open with
-- neither window up, it is given what it would have read from TaxiFrame.
local zygorSlots
local function PatchZygorTaxi(zgv)
    local lib = zgv.LibTaxi
    local adapter = type(lib) == "table" and lib.TaxiMapAdapter
    local fromTaxiFrame = type(lib) == "table" and lib.HooksForTaxiFrame
    if zygorSlots or type(adapter) ~= "table" or type(adapter.GetLastSlotsData) ~= "function"
        or type(fromTaxiFrame) ~= "table" or type(fromTaxiFrame.GetLastSlotsData) ~= "function" then return end
    zygorSlots = adapter.GetLastSlotsData
    adapter.GetLastSlotsData = function(self, ...)
        local data = zygorSlots(self, ...)
        if data == nil and NumTaxiNodes() > 0 then data = fromTaxiFrame:GetLastSlotsData() end
        return data or {}
    end
end

local zygorOrig, zygorWrap, zygorHighlight
local function PatchZygor()
    local zgv = _G.ZygorGuidesViewer
    if type(zgv) == "table" then pcall(PatchZygorTaxi, zgv) end
    local pointer = type(zgv) == "table" and type(zgv.Pointer) == "table" and zgv.Pointer
    if pointer and type(pointer.HighlightTaxiDestination) == "function" and not zygorHighlight then
        zygorHighlight = pointer.HighlightTaxiDestination
        pointer.HighlightTaxiDestination = function(...)
            if not (TaxiFrame and TaxiFrame:IsShown()) then pcall(EnsureTaxiButtons) end
            return zygorHighlight(...)
        end
    end
    local fns = pointer and pointer.frame_taximap_functions
    if type(fns) ~= "table" or type(fns.OnEvent) ~= "function" then return end
    if not zygorWrap then
        zygorOrig = fns.OnEvent
        zygorWrap = function(self, event, ...)
            if event == "TAXIMAP_OPENED" and not (TaxiFrame and TaxiFrame:IsShown()) and not _G.FlightMapFrame then
                return
            end
            return zygorOrig(self, event, ...)
        end
    end
    if fns.OnEvent == zygorOrig then fns.OnEvent = zygorWrap end
    for i = 1, 500 do
        local marker = _G["ZGVMarker" .. i .. "Taxi"]
        if not marker then break end
        if marker:GetScript("OnEvent") == zygorOrig then marker:SetScript("OnEvent", zygorWrap) end
    end
end

local reported
local function Open(...)
    if not Active() or InCombatLockdown() then return origShow(...) end
    pcall(PatchZygor)
    local ok, shown = pcall(ShowOurs)
    if ok and shown then return end
    HideQuietly()
    session = nil
    if not ok and not reported then
        reported = true
        print(PREFIX .. "couldn't draw the bigger flight map, so Blizzard's is shown.")
        geterrorhandler()(shown)
    end
    origShow(...)
end

function FM.Refresh()
    UpdateFilterButton()
    if win and win:IsShown() then Draw() end
    if FM.RefreshWorldMap then FM.RefreshWorldMap() end
end

-- ============================================================================
-- The world map
-- ============================================================================

local wmLayer, wmProvider, wmToggle

-- Where a point on `from` falls on `to`, when one map lies inside the other.
local function Projector(from, to)
    if from == to then return function(x, y) return x, y end end
    local minX, maxX, minY, maxY = Call(C_Map.GetMapRectOnMap, to, from)
    if minX and maxX > minX and maxY > minY then
        -- `to` is inside `from`.
        return function(x, y) return (x - minX) / (maxX - minX), (y - minY) / (maxY - minY) end
    end
    minX, maxX, minY, maxY = Call(C_Map.GetMapRectOnMap, from, to)
    if minX and maxX > minX and maxY > minY then
        -- `from` is inside `to`.
        return function(x, y) return minX + x * (maxX - minX), minY + y * (maxY - minY) end
    end
end

local function NativeFlightPins(map)
    local ids = {}
    if not map.EnumeratePinsByTemplate then return ids end
    pcall(function()
        for pin in map:EnumeratePinsByTemplate("FlightPointPinTemplate") do
            local info = pin.poiInfo or pin.taxiNodeInfo
            if info and info.nodeID and pin:IsShown() then ids[info.nodeID] = true end
        end
    end)
    return ids
end

local function WMPinEnter(pin)
    local node = pin.node
    if not node then return end
    TintPin(pin, true)
    GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
    GameTooltip:AddLine(node.name or "?", 1, 1, 1, true)
    FactionLine(node)
    if node.known then
        GameTooltip:AddLine("Flight point you know", 0.3, 1, 0.3)
    elseif IsOpposing(node.faction) then
        GameTooltip:AddLine("The other faction's", 1, 0.45, 0.3)
    else
        GameTooltip:AddLine(node.undiscovered and "Not discovered" or "Not discovered (or not seen at a flight master yet)",
            1, 0.45, 0.3, true)
    end
    GameTooltip:Show()
end

local function SetupWMPin(pin)
    -- Clicks go through to the map (zooming), only hovering is ours.
    pin:SetMouseClickEnabled(false)
    pin:SetScript("OnEnter", WMPinEnter)
    pin:SetScript("OnLeave", function(self) GameTooltip:Hide(); TintPin(self, false) end)
end

local function DrawWorldMap()
    if not wmLayer then return end
    wmLayer:Clear()
    local map = _G.WorldMapFrame
    local on = Active() and Settings().fmWorldMap
    if wmToggle then
        wmToggle:SetShown(Active() and true or false)
        wmToggle.Icon:SetDesaturated(not on)
        wmToggle.Icon:SetAlpha(on and 1 or 0.45)
    end
    if not (on and map and map:IsShown()) then return end
    local mapID = map:GetMapID()
    local info = mapID and C_Map.GetMapInfo(mapID)
    if not info or (info.mapType ~= Enum.UIMapType.Continent and info.mapType ~= Enum.UIMapType.Zone) then return end
    wmLayer:Levels()

    local key = CharKey()
    local recs = key and Store().chars[key] or {}
    local shown, nodes = {}, {}
    local native = NativeFlightPins(map)
    for continentID, rec in pairs(recs) do
        local project = type(rec) == "table" and type(rec.nodes) == "table" and Projector(continentID, mapID)
        if project then
            local placed = {}
            for id, n in pairs(rec.nodes) do
                if type(n) == "table" and ValidXY(n.x, n.y) then
                    local x, y = project(n.x, n.y)
                    placed[id] = { x = x, y = y, faction = n.faction }
                    if ValidXY(x, y) and not shown[id] and PassesFilter(n.faction) then
                        shown[id] = true
                        if not native[id] then
                            nodes[#nodes + 1] = { nodeID = id, name = n.name, x = x, y = y, faction = n.faction,
                                known = true }
                        end
                    end
                end
            end
            for edge in pairs(Settings().fmWorldMapLines and type(rec.edges) == "table" and rec.edges or {}) do
                local a, b = edge:match("^(%d+):(%d+)$")
                a, b = placed[tonumber(a)], placed[tonumber(b)]
                if a and b and PassesFilter(a.faction) and PassesFilter(b.faction) then
                    local x1, y1, x2, y2 = Clip(a.x, a.y, b.x, b.y)
                    if x1 then wmLayer:AddLine(x1, y1, x2, y2, 2.5, 1, 0.82, 0.3, 0.8) end
                end
            end
        end
    end
    -- The points this character doesn't know, from the game's list for this map.
    if Settings().fmUndiscovered or Settings().fmOpposing then
        local catalog = Call(C_TaxiMap.GetTaxiNodesForMap, mapID)
        for _, c in ipairs(type(catalog) == "table" and catalog or {}) do
            local id = c.nodeID
            if id and not shown[id] and not native[id] and c.position and type(c.name) == "string"
                and not c.name:lower():match("^zzold") then
                local x, y = c.position:GetXY()
                local faction = FactionName(c.faction)
                local opposing = IsOpposing(faction)
                if ValidXY(x, y) and PassesFilter(faction)
                    and ((opposing and Settings().fmOpposing) or (not opposing and Settings().fmUndiscovered)) then
                    shown[id] = true
                    nodes[#nodes + 1] = { nodeID = id, name = c.name, x = x, y = y, faction = faction,
                        known = false, undiscovered = c.isUndiscovered and true or false }
                end
            end
        end
    end
    for _, node in ipairs(nodes) do
        local pin = wmLayer:AddPin(node, node.known and 18 or 15, SetupWMPin)
        pin.Icon:SetTexture(PinTexture(node))
        TintPin(pin, false)
    end
end

function FM.RefreshWorldMap()
    local map = _G.WorldMapFrame
    if map and map:IsShown() then DrawWorldMap() end
end

local function WMLevel(kind)
    return function()
        local map = _G.WorldMapFrame
        local mgr = map and map.GetPinFrameLevelsManager and map:GetPinFrameLevelsManager()
        local level = mgr and Call(mgr.GetValidFrameLevel, mgr, "PIN_FRAME_LEVEL_FLIGHT_POINT")
        if type(level) ~= "number" then level = map:GetCanvas():GetFrameLevel() + 100 end
        return kind == "line" and math.max(1, level - 2) or level
    end
end

local function InstallWorldMap()
    local map = _G.WorldMapFrame
    if wmProvider or not (map and map.AddDataProvider and map.ScrollContainer) then return end
    wmLayer = NewLayer(map, WMLevel("line"), WMLevel("pin"))
    wmProvider = CreateFromMixins(MapCanvasDataProviderMixin)
    function wmProvider:RefreshAllData() DrawWorldMap() end
    function wmProvider:RemoveAllData() if wmLayer then wmLayer:Clear() end end
    function wmProvider:OnCanvasScaleChanged() if wmLayer then wmLayer:Relayout() end end
    function wmProvider:OnCanvasSizeChanged() if wmLayer then wmLayer:Relayout() end end
    map:AddDataProvider(wmProvider)

    wmToggle = CreateFrame("Button", "SquizzumablesFlightPathsToggle", map.ScrollContainer, "BackdropTemplate")
    wmToggle:SetSize(26, 26)
    wmToggle:SetPoint("BOTTOMLEFT", map.ScrollContainer, "BOTTOMLEFT", 6, 6)
    wmToggle:SetFrameLevel(map.ScrollContainer:GetFrameLevel() + 2000)
    if SkinOn("worldmap") then
        ns.Skins.Backdrop(wmToggle, "button")
    else
        ns.ApplySQBackdrop(wmToggle, SQ_COLORS.panelSolid, SQ_COLORS.border)
    end
    wmToggle.Icon = wmToggle:CreateTexture(nil, "ARTWORK")
    wmToggle.Icon:SetPoint("TOPLEFT", 3, -3)
    wmToggle.Icon:SetPoint("BOTTOMRIGHT", -3, 3)
    wmToggle.Icon:SetTexture("Interface\\TaxiFrame\\UI-Taxi-Icon-White")
    wmToggle.Icon:SetVertexColor(1, 0.82, 0.3)
    wmToggle:SetScript("OnClick", function()
        BH.settings.fmWorldMap = not Settings().fmWorldMap
        BH:SaveSettings()
        DrawWorldMap()
        if ns.Rows and ns.Rows.RefreshAll then ns.Rows.RefreshAll() end
    end)
    wmToggle:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Your Flight Paths", 1, 1, 1)
        GameTooltip:AddLine(Settings().fmWorldMap and "Shown. Click to hide." or "Hidden. Click to show.",
            0.9, 0.9, 0.9)
        GameTooltip:AddLine("The flight points and routes this character has been offered at a flight master.",
            0.55, 0.55, 0.58, true)
        GameTooltip:Show()
    end)
    wmToggle:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- After the scripts above: SetScript drops hooks.
    if ns.Skins.GetBackdrop(wmToggle) then ns.Skins.Hover(wmToggle) end
    wmToggle:Hide()
    DrawWorldMap()
end

-- ============================================================================
-- Apply
-- ============================================================================

local function InstallTaxiHook()
    if origShow or type(ShowTaxiMapFrame) ~= "function" then return end
    origShow = ShowTaxiMapFrame
    -- Ours only while active; otherwise straight through to Blizzard's.
    ShowTaxiMapFrame = function(...)
        if Active() then return Open(...) end
        return origShow(...)
    end
    -- Our pins start the timing themselves; this catches anything else that
    -- takes a flight while our map is open.
    hooksecurefunc("TakeTaxiNode", function(slot) if not flight then pcall(StartTiming, slot) end end)
    if TaxiRequestEarlyLanding then
        hooksecurefunc("TaxiRequestEarlyLanding", function() if flight then flight.cut = true end end)
    end
end

function FM.Apply()
    InstallTaxiHook()
    -- At login, before any flight master: the event can reach Zygor's
    -- markers before ours opens the map.
    pcall(PatchZygor)
    InstallWorldMap()
    if not Active() then
        if win and win:IsShown() then win:Hide() end
        if bar then bar:Hide() end
    end
    FM.Refresh()
end

function BH:ApplyFlightMap()
    FM.Apply()
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("TAXIMAP_CLOSED")
ev:RegisterEvent("TAXI_NODE_STATUS_CHANGED")
ev:RegisterEvent("DISPLAY_SIZE_CHANGED")
ev:RegisterEvent("UI_SCALE_CHANGED")
ev:RegisterEvent("PLAYER_LEAVING_WORLD")
ev:SetScript("OnEvent", function(_, event, arg)
    if event == "PLAYER_LOGIN" then
        BH:ApplyFlightMap()
    elseif event == "ADDON_LOADED" then
        if arg == "Blizzard_WorldMap" then InstallWorldMap() end
    elseif event == "TAXIMAP_CLOSED" then
        session = nil
        if win and win:IsShown() then win:Hide() end
    elseif event == "TAXI_NODE_STATUS_CHANGED" then
        if win and win:IsShown() and session then
            local ok, fresh = pcall(NewSession)
            if ok and fresh and fresh.mapID == session.mapID then
                session = fresh
                pcall(Record, session)
                GameTooltip:Hide()
                hovered = nil
                Draw()
            end
        end
        FM.RefreshWorldMap()
    elseif event == "PLAYER_LEAVING_WORLD" then
        StopTiming()
    elseif win and win:IsShown() then
        FM.Fit()
    end
end)
