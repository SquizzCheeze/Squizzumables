-- Housing/NeighbourhoodsWindow.lua
-- The neighbourhood directory WINDOW over Housing/Neighbourhoods.lua.
-- /sqhood (or /sq hood) opens it.
--
-- Look and layout follow the user's mockup build pack (2026-12-31, see
-- Housing/EndeavourTheme.lua): a list on the left, one row per NEIGHBOURHOOD
-- with everyone we know there, and the selected neighbourhood on the right
-- under a village scene tinted in its endeavour's colour. Built at 1000 x 664
-- and scaled to the screen. The mockup covered the people tabs; the Decor tab
-- is the same two panes with decor in the list.
--
-- Also writes the endeavour (when we have read it) onto the rows of Blizzard's
-- own house finder.
--
-- THE VISIT BUTTON IS SECURE. C_Housing.VisitHouse is protected; the only
-- addon route is the secure action type "visithouse" on a real click
-- (CONFIRMED in game 2026-12-31). So:
--   * its attributes are written only out of combat;
--   * a frame holding secure children cannot be shown or hidden in combat, so
--     the window closes on PLAYER_REGEN_DISABLED (still allowed then) and comes
--     back on PLAYER_REGEN_ENABLED, and refuses to open mid-fight;
--   * the action runs on the mouse RELEASE: nothing may hide the button on the
--     down half (the first test button did, and nothing happened).
-- House GUIDs only last a session, so after a /reload Visit reads "Find" first:
-- it re-asks those people for their houses, then becomes Visit.

local addonName, ns = ...
local Hood = ns.Hood
if not (Hood and Hood.Available and Hood.Available()) then return end
local T = ns.EndeavourTheme
if not T then return end
local COL = T.colors
local FLAT = T.textures.flat

local W, H = 1000, 664
local LEFT_W = 384
local ROW_H = 53
local LIST_Y, LIST_H = 180, 448
local ROWS = math.ceil(LIST_H / ROW_H)   -- 9; the last one is clipped

local TABS = {
    { key = "friends", label = "Friends", kind = "bnet",  scan = "friends", people = "Friends who live here" },
    { key = "guild",   label = "Guild",   kind = "guild", scan = "guild",   people = "Guild members who live here" },
    { key = "public",  label = "Public",  kind = nil,     scan = "public",  people = "People you know here" },
    { key = "mine",    label = "Mine",    kind = "me",    scan = "mine",    people = "People you know here" },
    { key = "decor",   label = "Decor",   kind = nil,     scan = "all" },   -- Housing/Decor.lua
}
local SORTS = {
    { key = "name",     label = "Name" },
    { key = "progress", label = "Progress" },
    { key = "ends",     label = "Ending" },
    { key = "checked",  label = "Read" },
}
local DECOR_SORTS = {
    { key = "name",    label = "Name" },
    { key = "missing", label = "Not owned" },
    { key = "places",  label = "Places" },
}
local FILTERS = {
    people = { { flag = "onlyActive", label = "Active only" }, { flag = "onlyDecor", label = "Decor rewards" } },
    decor  = { { flag = "decorEndeavour", label = "Endeavours" }, { flag = "decorWish", label = "Wishlist" } },
}
local function IsDecorTab(u) return u.tab == "decor" end

local frame
local rows = {}
local list = {}
local totalBeforeFilter = 0
local offset = 0
local search = ""
local selected = {}          -- [tab] = guid or decorID
local reopenAfterCombat = false

local function UI()
    local db = Hood.DB()
    if not db then return {} end
    db.ui = db.ui or {}
    local u = db.ui
    u.tab = u.tab or "friends"
    u.sort = u.sort or "name"
    return u
end

local function ShortTag(label)
    if type(label) ~= "string" then return "?" end
    return label:match("^(.-)#%d+$") or label
end

local function Clock(s)
    if not s or s <= 0 then return nil end
    return SecondsToTime(s, true, false, 1)
end

local function Running(e) return e and not e.empty and e.title and true or false end

local function HasDecor(e)
    for _, r in ipairs(e and e.rewards or {}) do
        if r.decorID then return true end
    end
    return false
end

local function Frac(e)
    if e and type(e.progress) == "number" and type(e.required) == "number" and e.required > 0 then
        return math.min(1, e.progress / e.required), e.progress / e.required * 100
    end
    local p = e and e.pct or 0
    return math.min(1, p / 100), p
end

local function EColor(e)
    if not Running(e) then return T.noEndeavour end
    return T:GetEndeavourColor(e.title, e.initiativeID)
end

-- ============================================================================
-- The list: one group per neighbourhood
-- ============================================================================
-- group = { guid, hoodName, e, public, owner, people = {names}, keys = {person
--           keys, for visiting and favourites}, who (first name, for chat) }

local function NewGroup(db, guid)
    local hood = db.hoods[guid]
    return { guid = guid, hoodName = hood and hood.name or "Unknown neighbourhood",
             e = db.endeavours[guid], people = {}, keys = {} }
end

local function AddPerson(g, key, p)
    for _, k in ipairs(g.keys) do if k == key then return end end
    g.keys[#g.keys + 1] = key
    g.people[#g.people + 1] = p.kind == "me" and "You" or ShortTag(p.label)
end

local function GroupMatches(g, needle)
    if needle == "" then return true end
    local function has(s) return type(s) == "string" and s:lower():find(needle, 1, true) end
    if has(g.hoodName) or has(g.owner) then return true end
    for _, n in ipairs(g.people) do if has(n) then return true end end
    local e = g.e
    if Running(e) then
        if has(e.title) then return true end
        for _, r in ipairs(e.rewards or {}) do
            if has(r.title) or has(Hood.DecorName(r.decorID)) then return true end
        end
    end
    return false
end

local function IsFav(g)
    if not Hood.IsFavourite then return false end
    if Hood.IsFavourite("hood:" .. g.guid) then return true end
    for _, k in ipairs(g.keys) do
        if k ~= "me" and Hood.IsFavourite(k) then return true end
    end
    return false
end

local SORTERS = {
    name = function(a, b)
        if a.hoodName ~= b.hoodName then return a.hoodName:lower() < b.hoodName:lower() end
        return a.guid < b.guid
    end,
    progress = function(a, b)
        local pa = Running(a.e) and select(2, Frac(a.e)) or -1
        local pb = Running(b.e) and select(2, Frac(b.e)) or -1
        if pa ~= pb then return pa > pb end
        return a.hoodName < b.hoodName
    end,
    ends = function(a, b)
        local ea = Running(a.e) and a.e.endsAt or math.huge
        local eb = Running(b.e) and b.e.endsAt or math.huge
        if ea ~= eb then return ea < eb end
        return a.hoodName < b.hoodName
    end,
    checked = function(a, b)
        local ca = a.e and a.e.checked or 0
        local cb = b.e and b.e.checked or 0
        if ca ~= cb then return ca > cb end
        return a.hoodName < b.hoodName
    end,
}

local DECOR_SORTERS = {
    name = function(a, b) return (a.name or "") < (b.name or "") end,
    missing = function(a, b)
        local oa, ob = (a.owned or 0) > 0 and 1 or 0, (b.owned or 0) > 0 and 1 or 0
        if oa ~= ob then return oa < ob end
        return (a.name or "") < (b.name or "")
    end,
    places = function(a, b)
        if #a.where ~= #b.where then return #a.where > #b.where end
        return (a.name or "") < (b.name or "")
    end,
}

local function DecorMatches(d, needle)
    if needle == "" then return true end
    local function has(s) return type(s) == "string" and s:lower():find(needle, 1, true) end
    if has(d.name) then return true end
    if d.catalog and d.catalog.sourceText and has(d.catalog.sourceText) then return true end
    for _, s in ipairs(d.sources) do
        if has(s.title) or has(s.vendor) then return true end
        for id in pairs(s.initiatives or {}) do
            if has(Hood.Decor.InitiativeTitle(id)) then return true end
        end
    end
    for _, w in ipairs(d.where) do
        if has(w.who) or has(w.hoodName) then return true end
    end
    return false
end

local function CollectDecor(u)
    local needle = search:lower()
    local all = Hood.Decor.List()
    totalBeforeFilter = #all
    for _, d in ipairs(all) do
        if (not u.decorWish or d.wish) and (not u.decorEndeavour or d.fromEndeavour)
            and DecorMatches(d, needle) then
            list[#list + 1] = d
        end
    end
    table.sort(list, DECOR_SORTERS[u.decorSort or "name"] or DECOR_SORTERS.name)
end

local function Collect()
    wipe(list)
    totalBeforeFilter = 0
    local db = Hood.DB()
    if not db then return end
    local u = UI()
    if IsDecorTab(u) then
        if Hood.Decor then CollectDecor(u) end
        return
    end
    local tab
    for _, t in ipairs(TABS) do if t.key == u.tab then tab = t end end
    tab = tab or TABS[1]
    local groups = {}
    if tab.key == "public" then
        for guid, hood in pairs(db.hoods) do
            -- Only the house finder's latest set: the rest cannot be visited.
            if hood.public and Hood.InFinderList(guid) ~= false then
                local g = NewGroup(db, guid)
                g.public, g.owner = true, hood.owner
                groups[guid] = g
            end
        end
    else
        for key, p in pairs(db.people) do
            if p.kind == tab.kind then
                for guid in pairs(p.hoods or {}) do
                    local g = groups[guid] or NewGroup(db, guid)
                    groups[guid] = g
                    -- Your own row visits your house; the names listed are the
                    -- people you know who live there too.
                    if tab.kind == "me" then
                        g.keys[1] = "me"
                    else
                        AddPerson(g, key, p)
                    end
                end
            end
        end
    end
    -- Public and Mine list everyone else we know there.
    if tab.key == "public" or tab.key == "mine" then
        for key, p in pairs(db.people) do
            if p.kind ~= "me" then
                for guid in pairs(p.hoods or {}) do
                    local g = groups[guid]
                    if g then
                        AddPerson(g, key, p)
                        if tab.key == "mine" then
                            -- AddPerson put the key first only if none; keep "me" first.
                            if g.keys[1] ~= "me" then table.insert(g.keys, 1, "me") end
                        end
                    end
                end
            end
        end
    end
    local needle = search:lower()
    for _, g in pairs(groups) do
        totalBeforeFilter = totalBeforeFilter + 1
        table.sort(g.people)
        g.who = g.people[1] or g.owner or "-"
        g.key = g.keys[1]
        g.fav = IsFav(g)
        if (not u.onlyActive or Running(g.e)) and (not u.onlyDecor or HasDecor(g.e))
            and GroupMatches(g, needle) then
            list[#list + 1] = g
        end
    end
    local base = SORTERS[u.sort] or SORTERS.name
    table.sort(list, function(a, b)
        if a.fav ~= b.fav then return a.fav end
        return base(a, b)
    end)
end

local function EntryID(entry)
    return entry and (entry.decorID or entry.guid)
end

-- ============================================================================
-- Menus and tooltips
-- ============================================================================

local function SourceLine(s)
    if s.kind == "reward" then
        return string.format("Reward: %s%s", s.title or "?", s.need and (" (at " .. s.need .. ")") or "")
    end
    local during = {}
    for id in pairs(s.initiatives or {}) do during[#during + 1] = Hood.Decor.InitiativeTitle(id) end
    table.sort(during)
    local when = s.always and "always there"
        or (s.during and ("during " .. s.during))   -- a known endeavour vendor (Decor.KNOWN_VENDORS)
        or (#during > 0 and ("during " .. table.concat(during, ", ")) or "endeavour not known yet")
    local cost = (s.cost and s.cost ~= "") and Hood.Decor.NameCurrencies(s.cost) or nil
    return string.format("%s, %s%s", s.vendor or "Vendor", when, cost and ("\nCost: " .. cost) or "")
end

local function DecorMenu(owner, d)
    if not (d and MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(d.name or "Decor")
        root:CreateButton(d.wish and "Remove From Wishlist" or "Add To Wishlist", function()
            Hood.Decor.ToggleWish(d.decorID)
        end)
        if Hood.LinkInChat then root:CreateButton("Link in Chat", function() Hood.LinkInChat(d) end) end
        -- Correct the always-there guess, per vendor (Decor.IsPermanent).
        local db = Hood.DB()
        for _, s in ipairs(d.sources) do
            local v = s.kind == "vendor" and db and db.vendors and s.npcID and db.vendors[s.npcID]
            if v then
                local name = v.name or "Vendor"
                root:CreateDivider()
                root:CreateTitle(name .. (s.always and " (always there)" or " (endeavour only)"))
                if s.always then
                    root:CreateButton("Only During Its Endeavour", function() Hood.Decor.SetVendorAlways(s.npcID, false) end)
                else
                    root:CreateButton("Always There", function() Hood.Decor.SetVendorAlways(s.npcID, true) end)
                end
                if v.always ~= nil then
                    root:CreateButton("Let Squizzumables Guess", function() Hood.Decor.SetVendorAlways(s.npcID, nil) end)
                end
            end
        end
    end)
end

local function GroupMenu(owner, g)
    if not (g and MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(g.hoodName or "Neighbourhood")
        if Hood.ToggleFavourite then
            local hid = "hood:" .. g.guid
            root:CreateCheckbox("Favourite Neighbourhood", function() return Hood.IsFavourite(hid) end,
                function() Hood.ToggleFavourite(hid) end)
            for i, k in ipairs(g.keys) do
                if k ~= "me" and i <= 8 then
                    local db = Hood.DB()
                    local p = db and db.people[k]
                    root:CreateCheckbox("Favourite " .. ShortTag(p and p.label), function() return Hood.IsFavourite(k) end,
                        function() Hood.ToggleFavourite(k) end)
                end
            end
            root:CreateDivider()
        end
        if Hood.LinkInChat then root:CreateButton("Link in Chat", function() Hood.LinkInChat(g) end) end
        root:CreateButton("Read Endeavour Again", function()
            Hood.chatty = false
            Hood.ReadEndeavours({ g.guid })
        end)
        if g.keys[1] then
            root:CreateButton("Find Their Houses Again", function()
                for _, k in ipairs(g.keys) do Hood.FetchPerson(k) end
            end)
        end
    end)
end

-- The endeavour's description, tasks and your contribution, on the title.
local function EndeavourTooltip(owner, g)
    local e = g and g.e
    if not Running(e) then return end
    local db = Hood.DB()
    GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
    GameTooltip:SetText(e.title, 1, 0.82, 0)
    if e.description and e.description ~= "" then GameTooltip:AddLine(e.description, 0.9, 0.9, 0.9, true) end
    if e.progress and e.required then
        GameTooltip:AddDoubleLine("Progress", string.format("%.2f / %s", e.progress, tostring(e.required)), 1, 1, 1, 1, 1, 1)
    end
    if e.mine then GameTooltip:AddDoubleLine("Your contribution", tostring(e.mine), 1, 1, 1, 0.4, 0.9, 0.4) end
    -- The game only sends TASKS for your ACTIVE neighbourhood; another
    -- neighbourhood running the same endeavour may have them (labelled).
    local tasks, borrowed = e.tasks, false
    if not (tasks and #tasks > 0) and e.initiativeID and db then
        for _, other in pairs(db.endeavours) do
            if other.initiativeID == e.initiativeID and other.tasks and #other.tasks > 0 then
                tasks, borrowed = other.tasks, true
                break
            end
        end
    end
    if tasks and #tasks > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(borrowed and "Tasks (as listed in your active neighbourhood)" or "Tasks", 1, 0.82, 0)
        for i, t in ipairs(tasks) do
            if i > 12 then GameTooltip:AddLine(string.format("...and %d more", #tasks - 12), 0.6, 0.6, 0.6); break end
            GameTooltip:AddDoubleLine(t.name or "?", t.amount and ("+" .. t.amount) or "", 0.9, 0.9, 0.9, 0.6, 0.9, 0.6)
        end
    end
    GameTooltip:Show()
end

-- ============================================================================
-- Building blocks
-- ============================================================================

local function Fill(parent, c, layer, sub, a)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub)
    t:SetTexture(FLAT)
    t:SetVertexColor(c[1], c[2], c[3], a or 1)
    return t
end

local function Text(parent, style, size, c, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFontObject(T:Font(style, size))
    fs:SetJustifyH(justify or "LEFT")
    fs:SetJustifyV("MIDDLE")
    fs:SetWordWrap(false)
    c = c or COL.text
    fs:SetTextColor(c[1], c[2], c[3])
    return fs
end

local function Border(f, c, a)
    local e = {}
    for i, spec in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
                            { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }) do
        local t = Fill(f, c, "BORDER", nil, a)
        t:SetPoint(spec[1])
        t:SetPoint(spec[2])
        if spec[3] then t:SetHeight(1) else t:SetWidth(1) end
        e[i] = t
    end
    f.sqBorder = e
end

local function BorderColor(f, c, a)
    for _, t in ipairs(f.sqBorder or {}) do t:SetVertexColor(c[1], c[2], c[3], a or 1) end
end

-- Position from the window's top left (the spec's coordinates).
local function At(region, x, y, w, h)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -y)
    if w then region:SetWidth(w) end
    if h then region:SetHeight(h) end
end

-- A dark flat button (Scan tab, Scan all, Close, Wishlist).
local function DarkButton(parent, label, w, h)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h)
    b.bg = Fill(b, COL.list)
    b.bg:SetAllPoints()
    local hl = Fill(b, COL.text, "HIGHLIGHT", nil, 0.08)
    hl:SetAllPoints()
    if label then
        b.text = Text(b, "bold", 16, COL.text, "CENTER")
        b.text:SetPoint("CENTER")
        b.text:SetText(label)
    end
    function b:SetEnabledLook(on)
        self:SetEnabled(on)
        local a = on and 1 or 0.4
        if self.text then self.text:SetAlpha(a) end
        if self.icon then self.icon:SetAlpha(a) end
    end
    return b
end

-- A checkbox in the mockup's style: an outlined square with a tinted tick.
local function CheckBox(parent, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(20)
    b.box = CreateFrame("Frame", nil, b)
    b.box:SetSize(16, 16)
    b.box:SetPoint("LEFT")
    Fill(b.box, COL.list):SetAllPoints()
    Border(b.box, COL.muted)
    b.tick = b.box:CreateTexture(nil, "OVERLAY")
    b.tick:SetTexture(T.textures.check)
    b.tick:SetSize(14, 14)
    b.tick:SetPoint("CENTER")
    b.tick:SetVertexColor(COL.accent[1], COL.accent[2], COL.accent[3])
    b.text = Text(b, "body", 15, COL.text)
    b.text:SetPoint("LEFT", b.box, "RIGHT", 7, 0)
    function b:Set(label, on)
        self.text:SetText(label)
        self:SetWidth(23 + math.ceil(self.text:GetStringWidth()))
        self.tick:SetShown(on and true or false)
    end
    b:SetScript("OnClick", onClick)
    return b
end

-- ============================================================================
-- The right panel
-- ============================================================================

local MAX_NAMES = 5
local MAX_ICONS = 8

local function SetBarFill(fill, track, frac, c)
    local w = track:GetWidth()
    if frac > 0 and w > 0 then
        fill:SetWidth(math.max(1, w * frac))
        fill:SetVertexColor(c[1], c[2], c[3])
        fill:Show()
    else
        fill:Hide()
    end
end

-- The secure Visit button's target. Out of combat only (see the header).
local function SetVisit(entry)
    local v = frame.visit
    if InCombatLockdown() then return end
    local guid = entry and entry.guid
    local house
    if guid then
        for _, k in ipairs(entry.keys or {}) do
            house = Hood.HouseFor(guid, k)
            if house then break end
        end
        if not house and entry.public then house = Hood.HouseFor(guid, nil) end
    end
    local cd = Hood.VisitCooldownLeft()
    v.house, v.entry, v.cdWas = house, entry, cd > 0
    if house then
        v:SetAttribute("type", "visithouse")
        v:SetAttribute("house-neighborhood-guid", guid)
        v:SetAttribute("house-guid", house.houseGUID)
        v:SetAttribute("house-plot-id", tostring(house.plotID))
        v.mode = "visit"
    else
        v:SetAttribute("type", nil)
        -- A public neighbourhood without a known house: the finder's own visit.
        if entry and entry.public then v.mode = "tour"
        elseif entry and entry.keys and entry.keys[1] then v.mode = "find"
        else v.mode = nil end
    end
    local label = (v.mode == "find" and "Find") or (v.mode == "tour" and Hood.TourBusy() and "...") or "Visit"
    v.text:SetText(label)
    local usable = v.mode == "find" or ((v.mode == "visit" or v.mode == "tour") and cd <= 0)
    v:SetEnabled(usable)
    v.bg:SetAlpha(usable and 1 or 0.35)
    v.text:SetAlpha(usable and 1 or 0.6)
    v:SetShown(v.mode ~= nil)
end

-- The big name never cuts off: one line at the spec's size if it fits,
-- else two smaller lines, else three. Everything below hangs off it.
local NAME_W = 450
local NAME_FITS = { { 34, 1, 40 }, { 26, 2, 62 }, { 21, 3, 78 } }
local function FitName(fs, text)
    for i, fit in ipairs(NAME_FITS) do
        fs:SetFontObject(T:Font("heading", fit[1]))
        fs:SetWordWrap(fit[2] > 1)
        fs:SetMaxLines(fit[2])
        fs:SetSize(NAME_W, fit[3])
        fs:SetText(text or "")
        if i == #NAME_FITS or not fs:IsTruncated() then return end
    end
end

local function DrawPeopleDetail(g)
    local d = frame.detail
    local e = g.e
    local running = Running(e)
    local c = EColor(e)
    frame.tint:SetVertexColor(c[1], c[2], c[3])
    FitName(d.name, g.hoodName)
    d.dpane:Hide()
    if running then
        d.endeavour:SetText(e.title)
        d.endeavour:SetTextColor(c[1], c[2], c[3])
        local frac, pct = Frac(e)
        d.pct:SetText(frac >= 1 and "Complete" or string.format("%d%%", math.floor(pct)))
        d.pctLabel:SetText(frac >= 1 and "" or " complete")
        local secs = e.endsAt and e.endsAt - time()
        d.left:SetText((secs and secs > 0) and (Clock(secs) .. " left") or (e.endsAt and "Ended" or ""))
        SetBarFill(d.barFill, d.bar, frac, c)
        d.progress:Show()
    else
        d.endeavour:SetText(e and "No endeavour" or "Not read yet")
        d.endeavour:SetTextColor(COL.mutedOn[1], COL.mutedOn[2], COL.mutedOn[3])
        d.progress:Hide()
    end
    -- People.
    local tab
    for _, t in ipairs(TABS) do if t.key == UI().tab then tab = t end end
    local names = {}
    for _, n in ipairs(g.people) do if n ~= "You" then names[#names + 1] = n end end
    if #names > 0 then
        d.peopleHead:SetText(tab and tab.people or "People who live here")
        for i, fs in ipairs(d.names) do
            if #names > MAX_NAMES and i == MAX_NAMES then
                fs:SetText(string.format("+%d more", #names - (MAX_NAMES - 1)))
                fs:SetTextColor(COL.mutedOn[1], COL.mutedOn[2], COL.mutedOn[3])
            else
                fs:SetText(names[i] or "")
                fs:SetTextColor(COL.text[1], COL.text[2], COL.text[3])
            end
        end
        d.people:Show()
    elseif g.public and g.owner then
        d.peopleHead:SetText("Neighbourhood owner")
        for i, fs in ipairs(d.names) do
            fs:SetText(i == 1 and g.owner or "")
            fs:SetTextColor(COL.text[1], COL.text[2], COL.text[3])
        end
        d.people:Show()
    else
        d.people:Hide()
    end
    -- Decor rewards.
    local icons = {}
    if running then
        for _, r in ipairs(e.rewards or {}) do
            if r.decorID and #icons < MAX_ICONS then icons[#icons + 1] = r end
        end
    end
    if #icons > 0 then
        d.decorHead:SetText("Decor rewards")
        for i, slot in ipairs(d.icons) do
            local r = icons[i]
            if r then
                local owned, info = nil, nil
                if Hood.Decor then owned, info = Hood.Decor.Owned(r.decorID) end
                slot.decorID, slot.itemID = r.decorID, info and info.itemID
                slot.title = Hood.DecorName(r.decorID) or r.title
                slot.need = r.need
                if info and info.iconAtlas then slot.icon:SetAtlas(info.iconAtlas); slot.icon:Show()
                elseif info and info.iconTexture then slot.icon:SetTexture(info.iconTexture); slot.icon:Show()
                else slot.icon:Hide() end
                BorderColor(slot, slot.icon:IsShown() and COL.border or COL.dashed)
                slot.owned:SetShown(owned and owned > 0 or false)
                slot:Show()
            else
                slot:Hide()
            end
        end
        d.decor:Show()
    else
        d.decor:Hide()
    end
    d.read:SetText(e and e.checked and ("Read " .. Hood.Ago(e.checked)) or "")
    SetVisit(g)
end

local function ShowDecorIcon(slot, decorID, info, title, owned)
    slot.decorID, slot.itemID, slot.title, slot.need = decorID, info and info.itemID, title, nil
    if info and info.iconAtlas then slot.icon:SetAtlas(info.iconAtlas); slot.icon:Show()
    elseif info and info.iconTexture then slot.icon:SetTexture(info.iconTexture); slot.icon:Show()
    else slot.icon:Hide() end
    slot.owned:SetShown(owned and owned > 0 or false)
end

local function DrawDecorDetail(dd)
    local d = frame.detail
    local p = d.dpane
    local first = dd.where[1]
    local title = first and first.title
    if not title then
        for _, s in ipairs(dd.sources) do if s.title then title = s.title; break end end
    end
    local c = title and T:GetEndeavourColor(title) or T.noEndeavour
    frame.tint:SetVertexColor(c[1], c[2], c[3])
    FitName(d.name, dd.name or "?")
    local s = dd.sources[1]
    local line
    if s and s.kind == "reward" then line = "Reward: " .. (s.title or "?")
    elseif s then line = (s.vendor or "Vendor") .. (s.during and (", during " .. s.during) or (s.always and ", always there" or ""))
    elseif dd.catalog and dd.catalog.lines[1] then
        local l = dd.catalog.lines[1]
        line = (l.label and (l.label .. ": ") or "") .. Hood.Decor.NameCurrencies(l.value or "")
    end
    d.endeavour:SetText(line or "Source unknown")
    d.endeavour:SetTextColor(c[1], c[2], c[3])
    -- Owned / where now, in the progress row (no bar).
    d.progress:Show()
    d.bar:Hide()
    d.barFill:Hide()
    if dd.owned and dd.owned > 0 then d.pct:SetText("Owned " .. dd.owned) else d.pct:SetText("Not owned") end
    d.pctLabel:SetText("")
    d.left:SetText(#dd.where > 0 and string.format("%d place%s now", #dd.where, #dd.where == 1 and "" or "s")
        or (dd.always and "Always available" or ""))
    d.people:Hide()
    d.decor:Hide()
    d.read:SetText("")

    -- Where it comes from: what we learned at the vendor, else the catalog.
    local lines = {}
    for _, src in ipairs(dd.sources) do lines[#lines + 1] = SourceLine(src) end
    if #lines == 0 and dd.catalog then
        for _, l in ipairs(dd.catalog.lines) do
            lines[#lines + 1] = (l.label and (l.label .. ": ") or "") .. Hood.Decor.NameCurrencies(l.value or "")
        end
    end
    p.srcText:SetText(#lines > 0 and table.concat(lines, "\n") or "Not known yet")
    -- Running it now.
    if #dd.where > 0 then
        local run = {}
        for i, w in ipairs(dd.where) do
            if #dd.where > 4 and i == 4 then
                run[#run + 1] = string.format("|cffb5d1c9+%d more|r", #dd.where - 3)
                break
            end
            run[#run + 1] = (w.who or "?") .. (w.hoodName and ("  |cffb5d1c9" .. w.hoodName .. "|r") or "")
        end
        p.runText:SetText(table.concat(run, "\n"))
        p.runHead:Show()
        p.runText:Show()
    else
        p.runHead:Hide()
        p.runText:Hide()
    end
    -- The decor, big, with the wishlist under it.
    local _, info = Hood.Decor.Owned(dd.decorID)
    ShowDecorIcon(p.icon, dd.decorID, info, dd.name, dd.owned)
    local wc = dd.wish and COL.accent or COL.text
    p.wish.text:SetText(dd.wish and "On your wishlist" or "Add to wishlist")
    p.wish.text:SetTextColor(wc[1], wc[2], wc[3])
    BorderColor(p.wish, dd.wish and COL.accent or COL.border)
    p:Show()
    -- Visit the first neighbourhood running it.
    SetVisit(first and { guid = first.guid, keys = { first.key }, public = first.public } or nil)
end

local function DrawDetail(entry)
    local d = frame.detail
    d.bar:Show()
    if not entry then
        d:Hide()
        frame.tint:SetVertexColor(T.noEndeavour[1], T.noEndeavour[2], T.noEndeavour[3])
        SetVisit(nil)
        return
    end
    d:Show()
    if entry.decorID then DrawDecorDetail(entry) else DrawPeopleDetail(entry) end
end

-- ============================================================================
-- Drawing
-- ============================================================================

local function Pages() return math.max(0, #list - (ROWS - 1)) end

local function SelectedEntry()
    local id = selected[UI().tab]
    for _, entry in ipairs(list) do
        if EntryID(entry) == id then return entry end
    end
    return nil
end

local function PaintRow(row)
    local on = row.entry and EntryID(row.entry) == selected[UI().tab]
    row.bg:SetShown(on or row:IsMouseOver())
end

local function DrawRow(row, entry)
    row.entry = entry
    if entry.decorID then
        row.line1:SetText(entry.name or "?")
        local s = entry.sources[1]
        local sub
        if s and s.kind == "reward" then sub = "Reward: " .. (s.title or "?")
        elseif s then sub = s.vendor or "Vendor"
        elseif entry.catalog and entry.catalog.lines[1] then sub = entry.catalog.lines[1].value
        end
        row.line2:SetText(sub or "")
        row.star:SetShown(entry.wish and true or false)
        if #entry.where > 0 then
            row.pct:SetText(#entry.where .. " now")
            local c = T:GetEndeavourColor(entry.where[1].title or "?")
            row.pct:SetTextColor(c[1], c[2], c[3])
        elseif entry.owned and entry.owned > 0 then
            row.pct:SetText("Owned")
            row.pct:SetTextColor(COL.muted[1], COL.muted[2], COL.muted[3])
        else
            row.pct:SetText("")
        end
        row.barTrack:Hide()
    else
        row.line1:SetText(entry.hoodName)
        local sub = table.concat(entry.people, ", ")
        if sub == "" then sub = entry.owner or "" end
        -- The running endeavour leads the second line, in its colour, so it
        -- shows without selecting the row; the people follow in muted.
        if Running(entry.e) then
            local c = EColor(entry.e)
            local title = string.format("|cff%02x%02x%02x%s|r", c[1] * 255, c[2] * 255, c[3] * 255, entry.e.title)
            sub = sub ~= "" and (title .. "  \194\183  " .. sub) or title
        end
        row.line2:SetText(sub)
        row.star:SetShown(entry.fav and true or false)
        local e = entry.e
        row.pct:SetTextColor(COL.text[1], COL.text[2], COL.text[3])
        if Running(e) then
            local frac, pct = Frac(e)
            row.pct:SetText(string.format("%d%%", math.floor(pct)))
            row.barTrack:Show()
            SetBarFill(row.barFill, row.barTrack, frac, EColor(e))
        else
            row.pct:SetText("")
            row.barTrack:Hide()
        end
    end
    -- Name width leaves room for the star.
    row.star:ClearAllPoints()
    row.star:SetPoint("LEFT", row.line1, "LEFT", math.min(row.line1:GetStringWidth(), row.line1:GetWidth()) + 4, 0)
    PaintRow(row)
    row:Show()
end

local Draw   -- forward

function Draw()
    if not (frame and frame:IsShown()) or InCombatLockdown() then return end
    Collect()
    local u = UI()
    local decorTab = IsDecorTab(u)
    -- Keep the selection when it is still listed, else the first row.
    local id = selected[u.tab]
    local still = false
    for _, entry in ipairs(list) do if EntryID(entry) == id then still = true; break end end
    if not still then selected[u.tab] = EntryID(list[1]) end
    offset = math.max(0, math.min(offset, Pages()))
    for i = 1, ROWS do
        local entry = list[offset + i]
        if entry then DrawRow(rows[i], entry) else rows[i].entry = nil; rows[i]:Hide() end
    end
    DrawDetail(SelectedEntry())

    -- Tabs.
    for _, tab in ipairs(frame.tabs) do
        local on = tab.key == u.tab
        tab.text:SetFontObject(T:Font(on and "bold" or "body", 17))
        local c = on and COL.text or COL.muted
        tab.text:SetTextColor(c[1], c[2], c[3])
        tab:SetWidth(math.ceil(tab.text:GetStringWidth()))
        tab.line:SetShown(on)
    end
    frame.LayoutTabs()
    -- Filters and sort.
    local f = FILTERS[decorTab and "decor" or "people"]
    for n, box in ipairs(frame.filters) do
        box:Set(f[n].label, u[f[n].flag])
    end
    frame.filters[2]:ClearAllPoints()
    frame.filters[2]:SetPoint("LEFT", frame.filters[1], "RIGHT", 18, 0)
    local sorts, current = decorTab and DECOR_SORTS or SORTS, decorTab and (u.decorSort or "name") or u.sort
    for _, s in ipairs(sorts) do
        if s.key == current then frame.sort.text:SetText("Sort: " .. s.label) end
    end
    frame.sort:SetWidth(math.ceil(frame.sort.text:GetStringWidth()) + 22)
    frame.searchHint:SetText(decorTab and "Search decor, vendors or endeavours" or "Search names, endeavours or decor")
    -- The whole catalog is read the first time the Decor tab is shown.
    if decorTab and Hood.Decor and Hood.Decor.CatalogState() == "none" then Hood.Decor.LoadCatalog() end

    -- Empty states.
    frame.clear:Hide()
    if #list == 0 then
        local text
        if Hood.Busy() then
            text = "Looking..."
        elseif decorTab and Hood.Decor and Hood.Decor.CatalogState() == "loading" then
            text = "Reading the housing catalog..."
        elseif totalBeforeFilter == 0 then
            text = decorTab and "No decor known yet" or "Scan this tab to see endeavours"
        else
            text = decorTab and "No decor matches" or "No neighbourhoods match"
            frame.clear:Show()
        end
        frame.empty:SetText(text)
        frame.empty:Show()
    else
        frame.empty:Hide()
    end
    -- Scroll thumb.
    if #list > ROWS - 1 then
        local h = LIST_H
        local th = math.max(30, h * (ROWS - 1) / #list)
        frame.thumb:SetHeight(th)
        frame.thumb:ClearAllPoints()
        frame.thumb:SetPoint("TOPRIGHT", frame.listClip, "TOPRIGHT", -2, -(h - th) * offset / math.max(1, Pages()))
        frame.thumb:Show()
    else
        frame.thumb:Hide()
    end
    -- Footer count.
    local n = #list
    frame.count:SetText(decorTab and string.format("%d decor", n)
        or string.format("%d neighbourhood%s", n, n == 1 and "" or "s"))
    -- Scan buttons: Scan all waits; Scan tab becomes Stop while busy.
    local busy = Hood.Busy()
    frame.scanAll:SetEnabledLook(not busy)
    frame.scanTab.text:SetText(busy and "Stop" or "Scan tab")
end

-- Footer status and visit cooldown: cheap, ticked while the window is open.
local function Tick()
    if not frame then return end
    local status = Hood.Status()
    if not status and Hood.Decor and Hood.Decor.CatalogState() == "loading" then
        status = "Reading the housing catalog..."
    end
    frame.status:SetText(status or "")
    frame.count:SetShown(status == nil)
    local cd = Hood.VisitCooldownLeft()
    frame.visitState:SetText(cd > 0 and ("Visit in " .. (Clock(cd) or "")) or "Visit ready")
    -- The Visit button follows the cooldown (out of combat only).
    local v = frame.visit
    if not InCombatLockdown() and v.mode and (cd > 0) ~= (v.cdWas or false) then
        v.cdWas = cd > 0
        SetVisit(v.entry)
    end
end

-- ============================================================================
-- Building
-- ============================================================================

local function NewRow(i)
    local row = CreateFrame("Button", nil, frame.listClip)
    row:SetSize(LEFT_W, ROW_H)
    ---@type table|nil
    row.entry = nil   -- the group or decor shown (DrawRow)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.bg = Fill(row, COL.detail)
    row.bg:SetAllPoints()
    row.bg:Hide()
    row.line1 = Text(row, "bold", 17)
    row.line1:SetPoint("TOPLEFT", 20, -8)
    row.line1:SetWidth(LEFT_W - 20 - 20 - 74 - 22)
    row.line1:SetHeight(20)
    row.star = row:CreateTexture(nil, "OVERLAY")
    row.star:SetSize(13, 13)
    row.star:SetAtlas("auctionhouse-icon-favorite")
    row.star:Hide()
    row.line2 = Text(row, "body", 15, COL.muted)
    row.line2:SetPoint("TOPLEFT", 20, -29)
    row.line2:SetWidth(LEFT_W - 20 - 20 - 74 - 12)
    row.line2:SetHeight(18)
    row.pct = Text(row, "bold", 16, COL.text, "RIGHT")
    row.pct:SetPoint("TOPRIGHT", -20, -9)
    row.pct:SetSize(74, 18)
    row.barTrack = Fill(row, COL.border, "ARTWORK")
    row.barTrack:SetSize(74, 5)
    row.barTrack:SetPoint("TOPRIGHT", -20, -33)
    row.barFill = Fill(row, COL.accent, "ARTWORK", 1)
    row.barFill:SetHeight(5)
    row.barFill:SetPoint("TOPLEFT", row.barTrack, "TOPLEFT")
    row:SetScript("OnEnter", function(self) PaintRow(self) end)
    row:SetScript("OnLeave", function(self) PaintRow(self) end)
    row:SetScript("OnClick", function(self, mouse)
        local entry = row.entry
        if not entry then return end
        if mouse == "RightButton" then
            if entry.decorID then DecorMenu(self, entry) else GroupMenu(self, entry) end
            return
        end
        if IsShiftKeyDown() and Hood.LinkInChat then Hood.LinkInChat(entry) return end
        selected[UI().tab] = EntryID(entry)
        for _, r in ipairs(rows) do if r:IsShown() then PaintRow(r) end end
        DrawDetail(entry)
    end)
    row:Hide()
    return row
end

local function IconSlot(parent, size)
    local slot = CreateFrame("Frame", nil, parent)
    slot:SetSize(size, size)
    slot:EnableMouse(true)
    Fill(slot, COL.list, "BACKGROUND", nil, 0.6):SetAllPoints()
    Border(slot, COL.border)
    slot.icon = slot:CreateTexture(nil, "ARTWORK")
    local pad = size > 80 and 8 or 3
    slot.icon:SetPoint("TOPLEFT", pad, -pad)
    slot.icon:SetPoint("BOTTOMRIGHT", -pad, pad)
    slot.owned = slot:CreateTexture(nil, "OVERLAY")
    slot.owned:SetTexture(T.textures.check)
    local tick = size > 80 and 24 or 16
    slot.owned:SetSize(tick, tick)
    slot.owned:SetPoint("BOTTOMRIGHT", -2, 2)
    slot.owned:SetVertexColor(COL.accent[1], COL.accent[2], COL.accent[3])
    slot:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.itemID then GameTooltip:SetItemByID(self.itemID) else GameTooltip:SetText(self.title or "Decor") end
        if self.need then GameTooltip:AddLine("Endeavour reward at " .. self.need, 1, 0.82, 0) end
        GameTooltip:Show()
    end)
    slot:SetScript("OnLeave", GameTooltip_Hide)
    return slot
end

local function BuildDetail()
    local d = CreateFrame("Frame", nil, frame)
    d:SetPoint("TOPLEFT", LEFT_W, -272)
    d:SetPoint("BOTTOMRIGHT")
    frame.detail = d
    local X = LEFT_W + 28   -- 412

    -- The name wraps when long (FitName); the lines below hang off it, so a
    -- two-line name moves them down instead of running into them.
    d.name = Text(d, "heading", 34)
    d.name:SetJustifyV("TOP")
    At(d.name, X, 292, NAME_W, 40)
    d.endeavour = Text(d, "bold", 19)
    d.endeavour:SetPoint("TOPLEFT", d.name, "BOTTOMLEFT", 0, -2)
    d.endeavour:SetSize(NAME_W, 26)
    local eHit = CreateFrame("Frame", nil, d)
    eHit:SetAllPoints(d.endeavour)
    eHit:EnableMouse(true)
    eHit:SetScript("OnEnter", function(self)
        local entry = SelectedEntry()
        if entry and not entry.decorID then EndeavourTooltip(self, entry) end
    end)
    eHit:SetScript("OnLeave", GameTooltip_Hide)

    -- Progress row.
    d.progress = CreateFrame("Frame", nil, d)
    d.progress:SetAllPoints()
    d.pct = Text(d.progress, "bold", 17)
    d.pct:SetPoint("TOPLEFT", d.endeavour, "BOTTOMLEFT", 0, -16)
    d.pct:SetHeight(24)
    d.pctLabel = Text(d.progress, "body", 17)
    d.pctLabel:SetPoint("LEFT", d.pct, "RIGHT", 0, 0)
    d.left = Text(d.progress, "body", 17, COL.text, "RIGHT")
    d.left:SetPoint("TOP", d.pct, "TOP")
    d.left:SetPoint("RIGHT", frame, "LEFT", 972, 0)
    d.left:SetSize(250, 24)
    d.bar = Fill(d.progress, COL.list, "ARTWORK")
    d.bar:SetPoint("TOPLEFT", d.pct, "BOTTOMLEFT", 0, -6)
    d.bar:SetSize(560, 14)
    d.barFill = Fill(d.progress, COL.accent, "ARTWORK", 1)
    d.barFill:SetHeight(14)
    d.barFill:SetPoint("TOPLEFT", d.bar, "TOPLEFT")

    -- The two columns start under the bar.
    local colL = CreateFrame("Frame", nil, d)
    colL:SetSize(1, 1)
    colL:SetPoint("TOPLEFT", d.bar, "BOTTOMLEFT", 0, -22)
    local colR = CreateFrame("Frame", nil, d)
    colR:SetSize(1, 1)
    colR:SetPoint("TOPLEFT", colL, "TOPLEFT", 300, 0)

    -- People.
    d.people = CreateFrame("Frame", nil, d)
    d.people:SetAllPoints()
    d.peopleHead = Text(d.people, "body", 16, COL.mutedOn)
    d.peopleHead:SetPoint("TOPLEFT", colL)
    d.peopleHead:SetSize(260, 22)
    d.names = {}
    for i = 1, MAX_NAMES do
        local fs = Text(d.people, "body", 18)
        fs:SetPoint("TOPLEFT", colL, "TOPLEFT", 0, -26 - (i - 1) * 25)
        fs:SetSize(280, 24)
        d.names[i] = fs
    end

    -- Decor rewards.
    d.decor = CreateFrame("Frame", nil, d)
    d.decor:SetAllPoints()
    d.decorHead = Text(d.decor, "body", 16, COL.mutedOn)
    d.decorHead:SetPoint("TOPLEFT", colR)
    d.decorHead:SetSize(260, 22)
    d.icons = {}
    for i = 1, MAX_ICONS do
        local slot = IconSlot(d.decor, 58)
        local col, line = (i - 1) % 4, math.floor((i - 1) / 4)
        slot:SetPoint("TOPLEFT", colR, "TOPLEFT", col * 66, -28 - line * 66)
        slot:Hide()
        d.icons[i] = slot
    end

    -- The Decor tab's own pane: sources and who runs it on the left, the
    -- decor big on the right with the wishlist button under it.
    local p = CreateFrame("Frame", nil, d)
    p:SetAllPoints()
    d.dpane = p
    p.srcHead = Text(p, "body", 16, COL.mutedOn)
    p.srcHead:SetPoint("TOPLEFT", colL)
    p.srcHead:SetSize(270, 22)
    p.srcHead:SetText("Where it comes from")
    p.srcText = Text(p, "body", 16, COL.text)
    p.srcText:SetWordWrap(true)
    p.srcText:SetMaxLines(7)
    p.srcText:SetJustifyV("TOP")
    p.srcText:SetSpacing(3)
    p.srcText:SetPoint("TOPLEFT", p.srcHead, "BOTTOMLEFT", 0, -6)
    p.srcText:SetWidth(280)
    p.runHead = Text(p, "body", 16, COL.mutedOn)
    p.runHead:SetPoint("TOPLEFT", p.srcText, "BOTTOMLEFT", 0, -16)
    p.runHead:SetSize(270, 22)
    p.runHead:SetText("Running it now")
    p.runText = Text(p, "body", 16, COL.text)
    p.runText:SetWordWrap(false)
    p.runText:SetMaxLines(4)
    p.runText:SetJustifyV("TOP")
    p.runText:SetSpacing(4)
    p.runText:SetPoint("TOPLEFT", p.runHead, "BOTTOMLEFT", 0, -4)
    p.runText:SetWidth(280)
    p.icon = IconSlot(p, 150)
    p.icon:SetPoint("TOPLEFT", colR, "TOPLEFT", 50, 4)
    p.wish = DarkButton(p, nil, 150, 34)
    p.wish:SetPoint("TOPLEFT", p.icon, "BOTTOMLEFT", 0, -10)
    Border(p.wish, COL.border)
    p.wish.text = Text(p.wish, "bold", 15, COL.text, "CENTER")
    p.wish.text:SetPoint("CENTER")
    p.wish:SetScript("OnClick", function()
        local entry = SelectedEntry()
        if entry and entry.decorID then Hood.Decor.ToggleWish(entry.decorID) end
    end)
    p:Hide()

    d.read = Text(d, "body", 15, COL.mutedOn)
    At(d.read, X, 622, 300, 18)
end

local function BuildVisit()
    -- The secure visit button (see the file header). Parented to the window,
    -- not the detail panel, so hiding the panel never touches it.
    local v = CreateFrame("Button", nil, frame, "SecureActionButtonTemplate")
    v:SetSize(98, 44)
    v:SetPoint("TOPRIGHT", frame, "TOPLEFT", 972, -294)
    v.bg = Fill(v, COL.accent)
    v.bg:SetAllPoints()
    local hl = Fill(v, COL.text, "HIGHLIGHT", nil, 0.18)
    hl:SetAllPoints()
    v.text = Text(v, "bold", 19, COL.onAccent, "CENTER")
    v.text:SetPoint("CENTER")
    v.text:SetText("Visit")
    v:RegisterForClicks("AnyUp", "AnyDown")
    v:HookScript("OnClick", function(self, _, down)
        if down then return end
        local entry = self.entry
        if self.mode == "find" and entry and entry.keys then
            self.text:SetText("...")
            for _, k in ipairs(entry.keys) do Hood.FetchPerson(k) end
        elseif self.mode == "tour" and entry then
            self.text:SetText("...")
            Hood.TourPublic(entry.guid, function(ok)
                if ok and frame:IsShown() and not InCombatLockdown() then frame:Hide() end
            end)
        elseif self.mode == "visit" and not InCombatLockdown() then
            frame:Hide()
        end
    end)
    v:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        local cd = Hood.VisitCooldownLeft()
        if self.mode == "visit" and self.house then
            GameTooltip:SetText("Visit " .. tostring(self.house.owner or "this house"))
            if self.house.houseName then GameTooltip:AddLine(self.house.houseName, 1, 1, 1) end
        elseif self.mode == "find" then
            GameTooltip:SetText("Find their houses")
            GameTooltip:AddLine("House details only last one session. This asks again, then the button becomes Visit.", 1, 1, 1, true)
        elseif self.mode == "tour" then
            GameTooltip:SetText("Visit this neighbourhood")
            GameTooltip:AddLine("Does what Visit does in Blizzard's house finder: takes you to a free plot there to look around.", 1, 1, 1, true)
        end
        if cd > 0 and self.mode ~= "find" then GameTooltip:AddLine("Visit cooldown: " .. (Clock(cd) or ""), 1, 0.4, 0.4) end
        GameTooltip:Show()
    end)
    v:HookScript("OnLeave", GameTooltip_Hide)
    v:Hide()
    frame.visit = v
end

local function SavePoint()
    local u = UI()
    local point, _, rel, x, y = frame:GetPoint(1)
    u.point = { point, rel, x, y }
end

local function ApplyScale()
    frame:SetScale(math.min(1, 0.8 * UIParent:GetHeight() / H))
end

local function Build()
    if frame then return end
    frame = CreateFrame("Frame", "SquizzumablesNeighbourhoods", UIParent)
    frame:SetSize(W, H)
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); SavePoint() end)
    ApplyScale()
    local u = UI()
    if u.point then
        frame:SetPoint(u.point[1], UIParent, u.point[2], u.point[3], u.point[4])
    else
        frame:SetPoint("CENTER")
    end
    frame:Hide()
    tinsert(UISpecialFrames, "SquizzumablesNeighbourhoods")

    -- Panels.
    local left = Fill(frame, COL.list)
    At(left, 0, 0, LEFT_W, H)
    local right = Fill(frame, COL.detail)
    At(right, LEFT_W, 0, W - LEFT_W, H)
    local filterBlock = Fill(frame, COL.inset, "BACKGROUND", 1)
    At(filterBlock, 0, 94, LEFT_W, 86)
    local footer = Fill(frame, COL.inset, "BACKGROUND", 1)
    At(footer, 0, 628, LEFT_W, 36)

    -- Scene: the village, roofs and flag tinted in the endeavour's colour.
    local tc = T.sceneTexCoord
    local base = frame:CreateTexture(nil, "BACKGROUND", nil, 2)
    base:SetTexture(T.textures.sceneBase)
    base:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
    At(base, LEFT_W, 0, W - LEFT_W, 272)
    frame.tint = frame:CreateTexture(nil, "BACKGROUND", nil, 3)
    frame.tint:SetTexture(T.textures.sceneTint)
    frame.tint:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
    At(frame.tint, LEFT_W, 0, W - LEFT_W, 272)

    -- Title.
    local title = Text(frame, "heading", 25)
    At(title, 20, 18, 340, 32)
    title:SetText("Neighbourhood Endeavours")

    -- Tabs.
    frame.tabs = {}
    for i, t in ipairs(TABS) do
        local tab = CreateFrame("Button", nil, frame)
        tab:SetHeight(36)
        tab.key = t.key
        tab.text = Text(tab, "body", 17, COL.muted)
        tab.text:SetPoint("LEFT")
        tab.text:SetText(t.label)
        tab.line = Fill(tab, COL.accent, "ARTWORK")
        tab.line:SetHeight(2)
        tab.line:SetPoint("BOTTOMLEFT")
        tab.line:SetPoint("BOTTOMRIGHT")
        tab:SetScript("OnClick", function()
            UI().tab = t.key
            offset = 0
            Draw()
            if t.key == "public" then frame.RefreshPublicTab() end
        end)
        frame.tabs[i] = tab
    end
    function frame.LayoutTabs()
        local x = 20
        for _, tab in ipairs(frame.tabs) do
            At(tab, x, 58)
            x = x + tab:GetWidth() + 22
        end
    end

    -- Search.
    local sb = CreateFrame("EditBox", nil, frame)
    At(sb, 20, 106, 344, 34)
    sb:SetAutoFocus(false)
    sb:SetFontObject(T:Font("body", 15))
    sb:SetTextColor(COL.text[1], COL.text[2], COL.text[3])
    sb:SetTextInsets(12, 12, 0, 0)
    Fill(sb, COL.list):SetAllPoints()
    Border(sb, COL.border)
    frame.searchHint = Text(sb, "body", 15, COL.muted)
    frame.searchHint:SetPoint("LEFT", 12, 0)
    sb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    sb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    sb:SetScript("OnEditFocusGained", function(self) BorderColor(self, COL.muted) end)
    sb:SetScript("OnEditFocusLost", function(self) BorderColor(self, COL.border) end)
    sb:SetScript("OnTextChanged", function(self)
        search = self:GetText() or ""
        frame.searchHint:SetShown(search == "")
        offset = 0
        Draw()
    end)
    frame.searchBox = sb

    -- Filters and sort.
    frame.filters = {}
    for n = 1, 2 do
        local box = CheckBox(frame, function()
            local u2 = UI()
            local spec = FILTERS[IsDecorTab(u2) and "decor" or "people"][n]
            u2[spec.flag] = (not u2[spec.flag]) and true or nil
            offset = 0
            Draw()
        end)
        frame.filters[n] = box
    end
    At(frame.filters[1], 20, 150)
    frame.sort = CreateFrame("Button", nil, frame)
    frame.sort:SetHeight(20)
    frame.sort:SetPoint("TOPRIGHT", frame, "TOPLEFT", LEFT_W - 20, -150)
    frame.sort.text = Text(frame.sort, "body", 15, COL.text)
    frame.sort.text:SetPoint("LEFT")
    local chev = frame.sort:CreateTexture(nil, "OVERLAY")
    chev:SetTexture(T.textures.chevron)
    chev:SetSize(14, 14)
    chev:SetPoint("RIGHT")
    chev:SetVertexColor(COL.text[1], COL.text[2], COL.text[3])
    frame.sort:SetScript("OnClick", function()
        local u2 = UI()
        local decorTab = IsDecorTab(u2)
        local sorts = decorTab and DECOR_SORTS or SORTS
        local current = decorTab and (u2.decorSort or "name") or u2.sort
        local idx = 1
        for i, s in ipairs(sorts) do if s.key == current then idx = i end end
        local nextKey = sorts[idx % #sorts + 1].key
        if decorTab then u2.decorSort = nextKey else u2.sort = nextKey end
        Draw()
    end)

    -- List.
    frame.listClip = CreateFrame("Frame", nil, frame)
    At(frame.listClip, 0, LIST_Y, LEFT_W, LIST_H)
    frame.listClip:SetClipsChildren(true)
    frame.listClip:EnableMouseWheel(true)
    frame.listClip:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - delta
        Draw()
    end)
    for i = 1, ROWS do rows[i] = NewRow(i) end
    frame.thumb = Fill(frame.listClip, COL.border, "OVERLAY")
    frame.thumb:SetWidth(3)
    frame.thumb:Hide()
    frame.empty = Text(frame.listClip, "body", 16, COL.muted, "CENTER")
    frame.empty:SetPoint("TOP", 0, -60)
    frame.empty:SetWidth(LEFT_W - 40)
    frame.clear = DarkButton(frame.listClip, nil, 200, 34)
    frame.clear.bg:SetVertexColor(COL.inset[1], COL.inset[2], COL.inset[3])
    Border(frame.clear, COL.border)
    frame.clear.text = Text(frame.clear, "bold", 15, COL.text, "CENTER")
    frame.clear.text:SetPoint("CENTER")
    frame.clear.text:SetText("Clear search and filters")
    frame.clear:SetPoint("TOP", frame.empty, "BOTTOM", 0, -16)
    frame.clear:SetScript("OnClick", function()
        local u2 = UI()
        for _, set in pairs(FILTERS) do for _, f in ipairs(set) do u2[f.flag] = nil end end
        frame.searchBox:SetText("")
        frame.searchBox:ClearFocus()
        Draw()
    end)
    frame.clear:Hide()

    -- Footer.
    frame.count = Text(frame, "body", 14, COL.muted)
    At(frame.count, 20, 628, 200, 36)
    frame.status = Text(frame, "body", 14, COL.muted)
    At(frame.status, 20, 628, 230, 36)
    frame.visitState = Text(frame, "body", 14, COL.text, "RIGHT")
    frame.visitState:SetPoint("TOPRIGHT", frame, "TOPLEFT", LEFT_W - 20, -628)
    frame.visitState:SetSize(130, 36)

    -- Top-right buttons.
    local close = DarkButton(frame, nil, 34, 34)
    close:SetPoint("TOPRIGHT", frame, "TOPLEFT", 986, -14)
    close.icon = close:CreateTexture(nil, "ARTWORK")
    close.icon:SetTexture(T.textures.close)
    close.icon:SetSize(18, 18)
    close.icon:SetPoint("CENTER")
    close.icon:SetVertexColor(COL.text[1], COL.text[2], COL.text[3])
    close:SetScript("OnClick", function() if not InCombatLockdown() then frame:Hide() end end)
    frame.scanAll = DarkButton(frame, "Scan all", 0, 34)
    frame.scanAll:SetWidth(math.ceil(frame.scanAll.text:GetStringWidth()) + 28)
    frame.scanAll:SetPoint("RIGHT", close, "LEFT", -8, 0)
    frame.scanAll:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    frame.scanAll:SetScript("OnClick", function(self, mouse)
        if mouse == "RightButton" and Hood.SetAutoScan and MenuUtil then
            MenuUtil.CreateContextMenu(self, function(_, root)
                root:CreateTitle("Scanning")
                root:CreateCheckbox("Scan All every 30 minutes", Hood.AutoScanEnabled,
                    function() Hood.SetAutoScan(not Hood.AutoScanEnabled()) end)
            end)
            return
        end
        Hood.Scan("all")
    end)
    frame.scanAll:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Scan all")
        GameTooltip:AddLine("Your houses, the house finder, every Battle.net friend and guild member, then every endeavour. A big friends list takes a minute or two.", 1, 1, 1, true)
        GameTooltip:AddLine("Right-click: background scans every 30 minutes" .. ((Hood.AutoScanEnabled and Hood.AutoScanEnabled()) and " (on)." or " (off)."), 0.6, 0.6, 0.6, true)
        local other = Hood.StandAsideFor and Hood.StandAsideFor()
        if other then GameTooltip:AddLine(other .. " is loaded, so background scans are paused.", 1, 0.5, 0.3, true) end
        GameTooltip:Show()
    end)
    frame.scanAll:SetScript("OnLeave", GameTooltip_Hide)
    frame.scanTab = DarkButton(frame, "Scan tab", 0, 34)
    frame.scanTab:SetWidth(math.ceil(frame.scanTab.text:GetStringWidth()) + 28)
    frame.scanTab:SetPoint("RIGHT", frame.scanAll, "LEFT", -8, 0)
    frame.scanTab:SetScript("OnClick", function()
        if Hood.Busy() then Hood.Stop() return end
        for _, t in ipairs(TABS) do if t.key == UI().tab then Hood.Scan(t.scan) end end
    end)

    BuildDetail()
    BuildVisit()

    -- The house finder offers a new set each time and only the latest can be
    -- visited, so the Public tab asks for a fresh one whenever it is opened
    -- (not more than once per 10 seconds, and not over a running scan).
    local publicAskedAt = 0
    function frame.RefreshPublicTab()
        if Hood.Busy() or Hood.PauseReason() or GetTime() - publicAskedAt < 10 then return end
        publicAskedAt = GetTime()
        Hood.Scan("public", false)
    end

    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.5 then return end
        elapsed = 0
        Tick()
    end)
    frame:SetScript("OnShow", function()
        ApplyScale()
        offset = 0
        selected[UI().tab] = nil   -- open on the first row
        Draw()
        Tick()
        if UI().tab == "public" then frame.RefreshPublicTab(); return end
        -- Top up whatever is stale (cheap when nothing is): never a full scan.
        local db = Hood.DB()
        if db and next(db.hoods) and not Hood.Busy() then
            Hood.chatty = false
            Hood.ReadEndeavours(false)
        end
    end)
    frame:SetScript("OnHide", function()
        GameTooltip_Hide()
    end)

    frame:RegisterEvent("PLAYER_REGEN_DISABLED")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:SetScript("OnEvent", function(self, event)
        if event == "PLAYER_REGEN_DISABLED" then
            -- Last moment a frame holding secure buttons may be hidden.
            if self:IsShown() then reopenAfterCombat = true; self:Hide() end
        elseif reopenAfterCombat then
            reopenAfterCombat = false
            self:Show()
        end
    end)
end

function Hood.ToggleWindow()
    if InCombatLockdown() then
        print("|cff33cc99Squizzumables:|r the neighbourhood window opens after combat.")
        return
    end
    Build()
    frame:SetShown(not frame:IsShown())
end

Hood.OnChange(function() Draw() end)

-- ============================================================================
-- Blizzard's house finder: the endeavour on each neighbourhood row
-- ============================================================================

local function DecorateFinderButton(btn, info)
    local guid = type(info) == "table" and info.neighborhoodGUID
    local db = Hood.DB()
    local e = guid and db and db.endeavours[guid]
    if not btn.sqEndeavour then
        local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -12, 6)
        fs:SetJustifyH("RIGHT")
        btn.sqEndeavour = fs
    end
    if e and not e.empty and e.title then
        btn.sqEndeavour:SetText(string.format("|cffffd100%s|r %s%%", e.title, tostring(e.pct or "?")))
    else
        btn.sqEndeavour:SetText("")
    end
end

local finderHooked = false
local function HookFinder()
    if finderHooked or not _G.HouseFinderNeighborhoodButtonMixin then return end
    finderHooked = true
    -- Pool buttons copy the mixin when created, which happens on first
    -- Acquire, after this addon loads; so hooking the mixin reaches them all.
    hooksecurefunc(_G.HouseFinderNeighborhoodButtonMixin, "Init", DecorateFinderButton)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(self, _, name)
    if name == "Blizzard_HousingHouseFinder" then
        HookFinder()
        self:UnregisterEvent("ADDON_LOADED")
    end
end)
