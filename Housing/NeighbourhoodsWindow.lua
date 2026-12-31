-- Housing/NeighbourhoodsWindow.lua
-- Phase 2 of the neighbourhood directory: the WINDOW over Housing/Neighbourhoods.lua.
-- /sqhood opens it. Tabs for Battle.net friends, guild, public (house finder)
-- neighbourhoods and your own; each row is one person's neighbourhood with its
-- active endeavour, progress, time left and when it was last read. A Visit
-- button on the row takes you there.
--
-- Also writes the endeavour (when we have read it) onto the rows of Blizzard's
-- own house finder.
--
-- THE VISIT BUTTONS ARE SECURE. C_Housing.VisitHouse is protected; the only
-- addon route is the secure action type "visithouse" on a real click
-- (CONFIRMED in game 2026-12-31). So:
--   * their attributes are written in Draw, and Draw never runs in combat;
--   * a frame holding secure children cannot be shown or hidden in combat, so
--     the window closes on PLAYER_REGEN_DISABLED (still allowed then) and comes
--     back on PLAYER_REGEN_ENABLED, and refuses to open mid-fight;
--   * the action runs on the mouse RELEASE: nothing may hide the button on the
--     down half (the first test button did, and nothing happened).
-- House GUIDs only last a session, so after a /reload a row's button reads
-- "Find" first: it re-asks that person for their houses, then becomes Visit.

local addonName, ns = ...
local Hood = ns.Hood
if not (Hood and Hood.Available and Hood.Available()) then return end

local W = 840
local ROWS = 9
local ROW_H = 46
-- List top (150) + the cards (4px apart) + 10px air + the 40px footer, so the
-- status line never sits on the last card.
local H = 150 + ROWS * (ROW_H + 4) - 4 + 10 + 40
local WHITE = "Interface\\Buttons\\WHITE8X8"

local TABS = {
    { key = "friends", label = "Friends", kind = "bnet",  scan = "friends" },
    { key = "guild",   label = "Guild",   kind = "guild", scan = "guild" },
    { key = "public",  label = "Public",  kind = nil,     scan = "public" },
    { key = "mine",    label = "Mine",    kind = "me",    scan = "mine" },
    { key = "decor",   label = "Decor",   kind = nil,     scan = "all" },   -- Housing/Decor.lua
}
local SORTS = {
    { key = "name",     label = "Name" },
    { key = "progress", label = "Progress" },
    { key = "ends",     label = "Ending soonest" },
    { key = "checked",  label = "Last read" },
}
local DECOR_SORTS = {
    { key = "name",    label = "Name" },
    { key = "missing", label = "Not owned first" },
    { key = "places",  label = "Most places" },
}
-- The two filter checkboxes mean different things on the Decor tab.
local FILTERS = {
    people = { { flag = "onlyActive", label = "Active endeavours only" }, { flag = "onlyDecor", label = "Decor rewards only" },
               { flag = "onlyFav", label = "Favourites only" } },
    decor  = { { flag = "decorAvail", label = "Available now" }, { flag = "decorWish", label = "Wishlist" },
               { flag = "decorEndeavour", label = "Endeavour decor only" } },
}
local function IsDecorTab(u) return u.tab == "decor" end

local frame
local rows = {}
local list = {}
local offset = 0
local search = ""
local reopenAfterCombat = false

local function C(key) return ns.SQ_COLORS[key] end
local function Accent() return ns.GetAccentColor() end

local function UI()
    local db = Hood.DB()
    if not db then return {} end
    db.ui = db.ui or {}
    local u = db.ui
    u.tab = u.tab or "friends"
    u.sort = u.sort or "name"
    return u
end

-- ============================================================================
-- The list
-- ============================================================================

local function ShortTag(label)
    if type(label) ~= "string" then return "?" end
    return label:match("^(.-)#%d+$") or label
end

local function HasDecor(e)
    for _, r in ipairs(e and e.rewards or {}) do
        if r.decorID then return true end
    end
    return false
end

local function Matches(entry, needle)
    if needle == "" then return true end
    local function has(s) return type(s) == "string" and s:lower():find(needle, 1, true) end
    if has(entry.who) or has(entry.full) or has(entry.hoodName) then return true end
    local e = entry.e
    if e and not e.empty then
        if has(e.title) then return true end
        for _, r in ipairs(e.rewards or {}) do
            if has(r.title) or has(Hood.DecorName(r.decorID)) then return true end
        end
    end
    return false
end

local SORTERS = {
    name = function(a, b)
        if a.who ~= b.who then return (a.who or ""):lower() < (b.who or ""):lower() end
        return (a.hoodName or "") < (b.hoodName or "")
    end,
    progress = function(a, b)
        local pa = a.e and not a.e.empty and a.e.pct or -1
        local pb = b.e and not b.e.empty and b.e.pct or -1
        if pa ~= pb then return pa > pb end
        return (a.who or "") < (b.who or "")
    end,
    ends = function(a, b)
        local ea = a.e and a.e.endsAt or math.huge
        local eb = b.e and b.e.endsAt or math.huge
        if ea ~= eb then return ea < eb end
        return (a.who or "") < (b.who or "")
    end,
    checked = function(a, b)
        local ca = a.e and a.e.checked or 0
        local cb = b.e and b.e.checked or 0
        if ca ~= cb then return ca > cb end
        return (a.who or "") < (b.who or "")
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
    for _, d in ipairs(Hood.Decor.List()) do
        if (not u.decorAvail or #d.where > 0 or d.always) and (not u.decorWish or d.wish)
            and (not u.decorEndeavour or d.fromEndeavour)
            and DecorMatches(d, needle) then
            list[#list + 1] = d
        end
    end
    table.sort(list, DECOR_SORTERS[u.decorSort or "name"] or DECOR_SORTERS.name)
end

local function Collect()
    wipe(list)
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
    if tab.key == "public" then
        for guid, hood in pairs(db.hoods) do
            -- Only the house finder's latest set: the rest cannot be visited.
            if hood.public and Hood.InFinderList(guid) ~= false then
                list[#list + 1] = { guid = guid, who = hood.owner or "-", hoodName = hood.name, public = true }
            end
        end
    else
        for key, p in pairs(db.people) do
            if p.kind == tab.kind and p.hoods then
                for guid in pairs(p.hoods) do
                    local hood = db.hoods[guid]
                    list[#list + 1] = { guid = guid, key = key, full = p.label,
                        who = tab.kind == "me" and "You" or ShortTag(p.label),
                        hoodName = hood and hood.name }
                end
            end
        end
    end
    local needle = search:lower()
    local out = {}
    for _, entry in ipairs(list) do
        entry.e = db.endeavours[entry.guid]
        local active = entry.e and not entry.e.empty and entry.e.title
        if (not u.onlyActive or active) and (not u.onlyDecor or HasDecor(entry.e))
            and (not u.onlyFav or Hood.IsFavourite(Hood.FavouriteID(entry)))
            and Matches(entry, needle) then
            out[#out + 1] = entry
        end
    end
    wipe(list)
    for i, entry in ipairs(out) do list[i] = entry end
    -- Favourites first, then the chosen order.
    local base = SORTERS[u.sort] or SORTERS.name
    for _, entry in ipairs(list) do entry.fav = Hood.IsFavourite(Hood.FavouriteID(entry)) end
    table.sort(list, function(a, b)
        if a.fav ~= b.fav then return a.fav end
        if (a.gone or false) ~= (b.gone or false) then return not a.gone end   -- visitable public ones first
        return base(a, b)
    end)
end

-- ============================================================================
-- Tooltip and menu
-- ============================================================================

local function Clock(s)
    if not s or s <= 0 then return nil end
    return SecondsToTime(s, true, false, 1)
end

local function RowTooltip(row)
    local entry = row.entry
    if not entry then return end
    local db = Hood.DB()
    local e = entry.e
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(entry.hoodName or "Neighbourhood")
    if entry.full and entry.full ~= entry.who then
        GameTooltip:AddDoubleLine("Battle.net", entry.full, 1, 1, 1, 0.51, 0.77, 1)
    elseif entry.who then
        GameTooltip:AddDoubleLine("Owner", entry.who, 1, 1, 1, 1, 1, 1)
    end
    if not e then
        GameTooltip:AddLine("Endeavour not read yet.", 0.6, 0.6, 0.6)
    elseif e.empty then
        GameTooltip:AddLine("No endeavour running (read " .. Hood.Ago(e.checked) .. ").", 0.6, 0.6, 0.6)
    else
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(e.title or "?", 1, 0.82, 0)
        if e.description and e.description ~= "" then
            GameTooltip:AddLine(e.description, 0.9, 0.9, 0.9, true)
        end
        if e.progress and e.required then
            -- Progress comes back fractional (621.03369140625): two decimals,
            -- or none for a whole number.
            local function Num(x)
                if type(x) ~= "number" then return tostring(x) end
                if x == math.floor(x) then return tostring(x) end
                return string.format("%.2f", x)
            end
            GameTooltip:AddDoubleLine("Progress", string.format("%s / %s (%s%%)", Num(e.progress), Num(e.required),
                tostring(e.pct or "?")), 1, 1, 1, 1, 1, 1)
        end
        if e.mine then
            GameTooltip:AddDoubleLine("Your contribution", tostring(e.mine), 1, 1, 1, 0.4, 0.9, 0.4)
        end
        local left = e.endsAt and Clock(e.endsAt - time())
        GameTooltip:AddDoubleLine("Ends", left and (left .. " left") or (e.endsAt and "ended" or "?"), 1, 1, 1, 1, 1, 1)
        -- The game only sends TASKS for your ACTIVE neighbourhood (Blizzard's
        -- dashboard hides them for any other). Another neighbourhood running the
        -- same endeavour (same initiativeID) has been read with them, so borrow
        -- those, labelled: tasks are presumed to belong to the endeavour, not
        -- the neighbourhood (unverified).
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
        if e.rewards and #e.rewards > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Rewards", 1, 0.82, 0)
            for _, r in ipairs(e.rewards) do
                local name = Hood.DecorName(r.decorID) or r.title or "?"
                local reached = e.progress and r.need and e.progress >= r.need
                local cr, cg, cb = 0.9, 0.9, 0.9
                if r.decorID then cr, cg, cb = 0.4, 0.85, 1 end
                GameTooltip:AddDoubleLine(name, r.need and ((reached and "reached " or "at ") .. r.need) or "",
                    cr, cg, cb, reached and 0.4 or 0.6, reached and 0.9 or 0.6, reached and 0.4 or 0.6)
            end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Read " .. Hood.Ago(e.checked) .. ".", 0.6, 0.6, 0.6)
    end
    local hood = db and db.hoods[entry.guid]
    local houses = 0
    for _ in pairs(hood and hood.houses or {}) do houses = houses + 1 end
    if houses > 0 then GameTooltip:AddLine(string.format("%d house(s) known here.", houses), 0.6, 0.6, 0.6) end
    GameTooltip:AddLine("Right-click: favourite, read again, find houses.", 0.5, 0.5, 0.5)
    GameTooltip:AddLine("Shift-click: put this line in chat.", 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

-- Decor rows ------------------------------------------------------------------

local function SourceLine(s)
    if s.kind == "reward" then
        return string.format("Reward: %s%s", s.title or "?", s.need and (" (at " .. s.need .. ")") or "")
    end
    local during = {}
    for id in pairs(s.initiatives or {}) do during[#during + 1] = Hood.Decor.InitiativeTitle(id) end
    table.sort(during)
    local when = s.always and "seems to be always there"
        or (s.during and ("during " .. s.during))   -- a known endeavour vendor (Decor.KNOWN_VENDORS)
        or (#during > 0 and ("during " .. table.concat(during, ", ")) or "endeavour not known yet")
    return string.format("Vendor: %s, %s%s", s.vendor or "?", when, (s.cost and s.cost ~= "") and (" - " .. s.cost) or "")
end

local function DecorTooltip(row)
    local d = row.entry
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(d.name or "?")
    local owned, info = Hood.Decor.Owned(d.decorID)
    if owned then
        GameTooltip:AddDoubleLine("Owned", string.format("%d (%d stored, %d placed)", owned,
            (info.totalNumStored or 0) + (info.remainingRedeemable or 0), info.totalNumPlaced or 0),
            1, 1, 1, owned > 0 and 0.4 or 1, owned > 0 and 0.9 or 0.4, owned > 0 and 0.4 or 0.4)
    end
    if d.wish then GameTooltip:AddLine("On your wishlist", 1, 0.82, 0) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Where it comes from", 1, 0.82, 0)
    for _, s in ipairs(d.sources) do GameTooltip:AddLine(SourceLine(s), 0.9, 0.9, 0.9, true) end
    -- The game's own source text (HousingCatalogEntryInfo.sourceText, what the
    -- catalog's preview shows): vendor, zone and cost for most decor.
    if info and type(info.sourceText) == "string" and info.sourceText ~= "" then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("The game says", 1, 0.82, 0)
        GameTooltip:AddLine(info.sourceText, 0.8, 0.8, 0.8, true)
    end
    local hasReward = false
    for _, s in ipairs(d.sources) do if s.kind == "reward" then hasReward = true end end
    if hasReward then
        GameTooltip:AddLine("Endeavour rewards go to those who take part in that neighbourhood.", 0.6, 0.6, 0.6, true)
    end
    GameTooltip:AddLine(" ")
    if #d.where == 0 then
        GameTooltip:AddLine(d.always and "Its vendor seems to be in every neighbourhood." or "Nobody we know is running it right now.",
            0.6, 0.6, 0.6, true)
    else
        GameTooltip:AddLine("Running now", 1, 0.82, 0)
        for i, w in ipairs(d.where) do
            if i > 10 then GameTooltip:AddLine(string.format("...and %d more", #d.where - 10), 0.6, 0.6, 0.6); break end
            GameTooltip:AddDoubleLine(string.format("%s - %s", w.who or "?", w.hoodName or "?"),
                w.pct and (w.pct .. "%") or "", 0.9, 0.9, 0.9, 0.7, 0.7, 0.7)
        end
        GameTooltip:AddLine("Visit goes to the first of these.", 0.6, 0.6, 0.6)
    end
    GameTooltip:AddLine("Left-click: list those neighbourhoods. Right-click: wishlist.", 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

local function DecorMenu(row)
    local d = row.entry
    if not (d and MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(row, function(_, root)
        root:CreateTitle(d.name or "Decor")
        root:CreateButton(d.wish and "Remove From Wishlist" or "Add To Wishlist", function()
            Hood.Decor.ToggleWish(d.decorID)
        end)
        -- Correct the always-there guess, per vendor (Decor.IsPermanent).
        local db = Hood.DB()
        for _, s in ipairs(d.sources) do
            local v = s.kind == "vendor" and db and db.vendors and db.vendors[s.npcID]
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

local Draw   -- forward: DecorJump redraws

-- Left-click on a decor row: switch to the tab with the most neighbourhoods
-- running it, searching for its endeavour.
local function DecorJump(d)
    local title
    for _, w in ipairs(d.where) do if w.title then title = w.title; break end end
    if not title then
        for _, s in ipairs(d.sources) do if s.title then title = s.title; break end end
    end
    if not title then return end
    local counts = { bnet = 0, guild = 0, me = 0, public = 0 }
    for _, w in ipairs(d.where) do
        local k = w.kind or (w.public and "public")
        if k then counts[k] = (counts[k] or 0) + 1 end
    end
    local best, bestTab = -1, "friends"
    for kind, tab in pairs({ bnet = "friends", guild = "guild", me = "mine", public = "public" }) do
        if counts[kind] > best then best, bestTab = counts[kind], tab end
    end
    UI().tab = bestTab
    search = title:lower()
    frame.searchBox:SetText(title)
    offset = 0
    Draw()
end

local function RowMenu(row)
    local entry = row.entry
    if entry and entry.decorID then DecorMenu(row); return end
    if not (entry and MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(row, function(_, root)
        root:CreateTitle(entry.hoodName or "Neighbourhood")
        local favID = Hood.FavouriteID and Hood.FavouriteID(entry)
        if favID then
            root:CreateButton(Hood.IsFavourite(favID) and "Remove Favourite" or "Favourite",
                function() Hood.ToggleFavourite(favID) end)
        end
        if Hood.LinkInChat then
            root:CreateButton("Link in Chat", function() Hood.LinkInChat(entry) end)
        end
        root:CreateButton("Read Endeavour Again", function()
            Hood.chatty = false
            Hood.ReadEndeavours({ entry.guid })
        end)
        if entry.key then
            root:CreateButton("Find Their Houses Again", function() Hood.FetchPerson(entry.key) end)
        end
    end)
end

-- ============================================================================
-- Look (2.x redesign, 2026-12-31)
-- ============================================================================
-- Flat, card-based and theme-coloured: a header band with live stats, a
-- segmented tab control with counts, chip filters, two-line cards with an
-- avatar, a gradient progress bar carrying milestone ticks, a coloured
-- time-left pill and a filled Visit button. Everything is plain textures on
-- WHITE8X8, coloured from the theme accent (ns.GetAccentColor), so a theme
-- change only needs a /reload, like the rest of the addon.

local FONT = STANDARD_TEXT_FONT
local fontTitle = CreateFont("SquizzHoodTitleFont")
fontTitle:SetFont(FONT, 19, "")
fontTitle:SetShadowOffset(1, -1)
fontTitle:SetShadowColor(0, 0, 0, 0.8)
local fontStat = CreateFont("SquizzHoodStatFont")
fontStat:SetFont(FONT, 17, "")
fontStat:SetShadowOffset(1, -1)
fontStat:SetShadowColor(0, 0, 0, 0.8)
local fontName = CreateFont("SquizzHoodNameFont")
fontName:SetFont(FONT, 13, "")
fontName:SetShadowOffset(1, -1)
fontName:SetShadowColor(0, 0, 0, 0.6)
local fontSmall = CreateFont("SquizzHoodSmallFont")
fontSmall:SetFont(FONT, 11, "")
fontSmall:SetShadowOffset(1, -1)
fontSmall:SetShadowColor(0, 0, 0, 0.6)
local fontTiny = CreateFont("SquizzHoodTinyFont")
fontTiny:SetFont(FONT, 10, "")
fontTiny:SetShadowOffset(1, -1)
fontTiny:SetShadowColor(0, 0, 0, 0.5)

local CARD_GAP = 4
local LIST_TOP = 150
local FOOTER = 40

local DIM = { 0.62, 0.64, 0.70 }
local FAINT = { 0.42, 0.44, 0.50 }
local GOOD = { 0.35, 0.85, 0.50 }
local WARN = { 1.00, 0.70, 0.25 }
local BAD = { 1.00, 0.38, 0.38 }

local function Tex(parent, layer, r, g, b, a, sub)
    local t = parent:CreateTexture(nil, layer or "ARTWORK", nil, sub)
    t:SetTexture(WHITE)
    t:SetVertexColor(r or 1, g or 1, b or 1, a or 1)
    return t
end

local function Text(parent, font, justify, r, g, b)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFontObject(font or fontSmall)
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    fs:SetTextColor(r or 1, g or 1, b or 1)
    return fs
end

-- 1px border drawn inside a frame, as four textures (recolourable).
local function Border(f, r, g, b, a)
    local e = {}
    for i, spec in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
                            { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }) do
        local t = Tex(f, "BORDER", r, g, b, a)
        t:SetPoint(spec[1])
        t:SetPoint(spec[2])
        if spec[3] then t:SetHeight(1) else t:SetWidth(1) end
        e[i] = t
    end
    f.sqBorder = e
    return e
end

local function BorderColor(f, r, g, b, a)
    for _, t in ipairs(f.sqBorder or {}) do t:SetVertexColor(r, g, b, a) end
end

-- A soft shadow around a frame: four gradient strips fading outwards.
local function Shadow(f, size)
    size = size or 14
    local dark, clear = CreateColor(0, 0, 0, 0.55), CreateColor(0, 0, 0, 0)
    local function Strip(p1, p2, x1, y1, x2, y2, dir, from, to)
        local t = f:CreateTexture(nil, "BACKGROUND", nil, -8)
        t:SetTexture(WHITE)
        t:SetPoint(p1, f, p1, x1, y1)
        t:SetPoint(p2, f, p2, x2, y2)
        t:SetGradient(dir, from, to)
    end
    Strip("TOPLEFT", "BOTTOMLEFT", -size, 0, 0, 0, "HORIZONTAL", clear, dark)
    Strip("TOPRIGHT", "BOTTOMRIGHT", 0, 0, size, 0, "HORIZONTAL", dark, clear)
    Strip("TOPLEFT", "TOPRIGHT", 0, size, 0, 0, "VERTICAL", dark, clear)
    Strip("BOTTOMLEFT", "BOTTOMRIGHT", 0, 0, 0, -size, "VERTICAL", clear, dark)
end

-- A pill-shaped clickable chip (filters, sort, tabs, buttons).
local function Chip(parent, label, opts)
    opts = opts or {}
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(opts.h or 24)
    b.bg = Tex(b, "BACKGROUND", 1, 1, 1, 0.05)
    b.bg:SetAllPoints()
    Border(b, 1, 1, 1, 0.08)
    b.hl = Tex(b, "HIGHLIGHT", 1, 1, 1, 0.06)
    b.hl:SetAllPoints()
    b.text = Text(b, opts.font or fontSmall, "CENTER", DIM[1], DIM[2], DIM[3])
    b.text:SetPoint("CENTER", opts.icon and 7 or 0, 0)
    if opts.icon then
        b.icon = b:CreateTexture(nil, "OVERLAY")
        b.icon:SetSize(12, 12)
        b.icon:SetPoint("RIGHT", b.text, "LEFT", -5, 0)
        b.icon:SetAtlas(opts.icon)
    end
    function b:SetLabel(t)
        self.text:SetText(t)
        if not opts.w then self:SetWidth(math.ceil(self.text:GetStringWidth()) + (opts.icon and 36 or 22)) end
    end
    function b:SetOn(on)
        self.on = on
        local r, g, bl = Accent()
        if opts.primary or on then
            self.bg:SetVertexColor(r, g, bl, opts.primary and 0.9 or 0.22)
            BorderColor(self, r, g, bl, opts.primary and 1 or 0.55)
            if opts.primary then self.text:SetTextColor(0.06, 0.06, 0.08) else self.text:SetTextColor(1, 1, 1) end
        else
            self.bg:SetVertexColor(1, 1, 1, 0.05)
            BorderColor(self, 1, 1, 1, 0.08)
            self.text:SetTextColor(DIM[1], DIM[2], DIM[3])
        end
    end
    if opts.w then b:SetWidth(opts.w) end
    b:SetLabel(label or "")
    b:SetOn(false)
    return b
end

local function Tip(owner, title, body, anchor)
    owner:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, anchor or "ANCHOR_BOTTOM")
        GameTooltip:SetText(title)
        if body then GameTooltip:AddLine(body, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    owner:SetScript("OnLeave", GameTooltip_Hide)
end

-- A stable soft colour per name, for avatars.
local function NameColor(s)
    local h = 0
    for i = 1, #(s or "") do h = (h * 31 + s:byte(i)) % 360 end
    local hue = h / 60
    local c, x = 0.42, 0.42 * (1 - math.abs(hue % 2 - 1))
    local r, g, b
    if hue < 1 then r, g, b = c, x, 0 elseif hue < 2 then r, g, b = x, c, 0
    elseif hue < 3 then r, g, b = 0, c, x elseif hue < 4 then r, g, b = 0, x, c
    elseif hue < 5 then r, g, b = x, 0, c else r, g, b = c, 0, x end
    return r + 0.22, g + 0.22, b + 0.22
end

local function LeftColor(secs)
    if not secs or secs <= 0 then return FAINT end
    if secs < 12 * 3600 then return BAD end
    if secs < 48 * 3600 then return WARN end
    return GOOD
end

local function PctOf(e)
    if e and type(e.progress) == "number" and type(e.required) == "number" and e.required > 0 then
        return math.min(1, e.progress / e.required), e.progress / e.required * 100
    end
    local p = e and e.pct or 0
    return math.min(1, p / 100), p
end

-- ============================================================================
-- Visit button states (secure; see the file header)
-- ============================================================================

local function StyleVisit(v, mode, label)
    v.mode = mode
    local r, g, b = Accent()
    v.label:SetText(label)
    if mode == "visit" or mode == "tour" then
        v.bg:SetVertexColor(r, g, b, 0.9)
        BorderColor(v, r, g, b, 1)
        v.label:SetTextColor(0.06, 0.06, 0.08)
        v:Enable()
    elseif mode == "find" or mode == "gone" then
        v.bg:SetVertexColor(1, 1, 1, 0.04)
        BorderColor(v, r, g, b, 0.6)
        v.label:SetTextColor(r, g, b)
        v:Enable()
    else
        v.bg:SetVertexColor(1, 1, 1, 0.02)
        BorderColor(v, 1, 1, 1, 0.06)
        v.label:SetTextColor(FAINT[1], FAINT[2], FAINT[3])
        v:Disable()
    end
end

local function SetVisit(row, entry)
    local v = row.visit
    local house = entry and Hood.HouseFor(entry.guid, entry.key)
    if house then
        v:SetAttribute("type", "visithouse")
        v:SetAttribute("house-neighborhood-guid", entry.guid)
        v:SetAttribute("house-guid", house.houseGUID)
        v:SetAttribute("house-plot-id", tostring(house.plotID))
        v.house = house
        StyleVisit(v, "visit", "Visit")
        return
    end
    v:SetAttribute("type", nil)
    v.house = nil
    if entry and entry.key then
        StyleVisit(v, "find", "Find")
    elseif entry and entry.public and Hood.InFinderList(entry.guid) == false then
        StyleVisit(v, "gone", "Gone")
    elseif entry and entry.public then
        StyleVisit(v, "tour", Hood.TourBusy() and "..." or "Visit")
    else
        StyleVisit(v, nil, "-")
    end
end

-- ============================================================================
-- Cards
-- ============================================================================

local MAX_TICKS = 5

local function SetBar(row, frac, ticks, required)
    local bar = row.bar
    local w = bar:GetWidth()
    if w <= 0 then w = 150 end
    if frac > 0 then
        bar.fill:SetWidth(math.max(2, w * frac))
        bar.fill:Show()
        bar.glow:Show()
    else
        bar.fill:Hide()
        bar.glow:Hide()
    end
    local r, g, b = Accent()
    if frac >= 1 then r, g, b = GOOD[1], GOOD[2], GOOD[3] end
    bar.fill:SetGradient("HORIZONTAL", CreateColor(r * 0.55, g * 0.55, b * 0.55, 1), CreateColor(r, g, b, 1))
    bar.glow:SetVertexColor(r, g, b, 0.9)
    for i = 1, MAX_TICKS do
        local t = bar.ticks[i]
        local need = ticks and ticks[i]
        if need and required and required > 0 and need < required then
            t:ClearAllPoints()
            t:SetPoint("CENTER", bar, "LEFT", w * need / required, 0)
            local reached = frac * required >= need
            t:SetVertexColor(reached and 1 or 0.55, reached and 1 or 0.57, reached and 1 or 0.62, reached and 0.95 or 0.7)
            t:Show()
        else
            t:Hide()
        end
    end
end

local function SetPill(pill, text, color)
    if not text or text == "" then pill:Hide() return end
    pill.text:SetText(text)
    pill.text:SetTextColor(color[1], color[2], color[3])
    pill.bg:SetVertexColor(color[1], color[2], color[3], 0.13)
    BorderColor(pill, color[1], color[2], color[3], 0.35)
    pill:SetWidth(math.ceil(pill.text:GetStringWidth()) + 16)
    pill:Show()
end

local function SetAvatar(row, name, iconTexture, iconAtlas)
    local a = row.avatar
    if iconTexture or iconAtlas then
        a.circle:Hide()
        a.letter:SetText("")
        if iconAtlas then a.icon:SetAtlas(iconAtlas) else a.icon:SetTexture(iconTexture) end
        a.icon:Show()
        a.frame:Show()
        return
    end
    a.icon:Hide()
    a.frame:Hide()
    local r, g, b = NameColor(name or "?")
    a.circle:SetVertexColor(r, g, b, 1)
    a.circle:Show()
    local first = (name or "?"):match("^[%z\1-\127\194-\244][\128-\191]*") or "?"
    a.letter:SetText(first:upper())
end

local function DrawRow(row, entry)
    row.entry = entry
    local e = entry.e
    local r, g, b = Accent()
    SetAvatar(row, entry.who)
    row.avatar.star:SetShown(entry.fav and true or false)
    row.line1:SetText(entry.who or "?")
    row.line2:SetText(entry.hoodName or "Unknown neighbourhood")
    row.read:SetText(e and e.checked and ("read " .. Hood.Ago(e.checked)) or "")
    local running = e and not e.empty and e.title
    if not e then
        row.title:SetText("Not read yet")
        row.title:SetTextColor(FAINT[1], FAINT[2], FAINT[3])
        row.sub:SetText("Scan to read its endeavour")
        row.bar:Hide(); row.pct:SetText(""); row.pill:Hide()
    elseif not running then
        row.title:SetText("No endeavour running")
        row.title:SetTextColor(FAINT[1], FAINT[2], FAINT[3])
        row.sub:SetText("")
        row.bar:Hide(); row.pct:SetText(""); row.pill:Hide()
    else
        row.title:SetText(e.title)
        row.title:SetTextColor(1, 1, 1)
        local decor = 0
        local ticks, seenNeed = {}, {}
        for _, rw in ipairs(e.rewards or {}) do
            if rw.decorID then decor = decor + 1 end
            if rw.need and not seenNeed[rw.need] and #ticks < MAX_TICKS then
                seenNeed[rw.need] = true
                ticks[#ticks + 1] = rw.need
            end
        end
        table.sort(ticks)
        local bits = {}
        if decor > 0 then bits[#bits + 1] = string.format("|A:house-decor-budget-icon:12:12|a %d decor", decor) end
        if e.mine then bits[#bits + 1] = string.format("|cff59d980you +%s|r", tostring(math.floor(e.mine))) end
        row.sub:SetText(table.concat(bits, "   "))
        local frac, pct = PctOf(e)
        row.bar:Show()
        SetBar(row, frac, ticks, e.required)
        row.pct:SetText(frac >= 1 and "|cff59d980Complete|r" or string.format("%.1f%%", pct))
        local secs = e.endsAt and (e.endsAt - time())
        local left = secs and secs > 0 and Clock(secs)
        SetPill(row.pill, left or (e.endsAt and "Ended" or ""), LeftColor(secs))
    end
    -- Left accent stripe: running endeavours glow in the accent.
    if running then row.stripe:SetVertexColor(r, g, b, 0.9) else row.stripe:SetVertexColor(1, 1, 1, 0.08) end
    SetVisit(row, entry)
    row:Show()
end

local function DrawDecorRow(row, d)
    row.entry = d
    local r, g, b = Accent()
    local _, info = Hood.Decor.Owned(d.decorID)
    local iconTexture, iconAtlas = info and info.iconTexture, info and info.iconAtlas
    if not (iconTexture or iconAtlas) then iconAtlas = "house-decor-budget-icon" end
    SetAvatar(row, d.name, iconTexture, iconAtlas)
    row.avatar.star:SetShown(d.wish and true or false)   -- wishlist
    row.line1:SetText(d.name or "?")
    if d.owned == nil then
        row.line2:SetText("")
    elseif d.owned > 0 then
        row.line2:SetText(string.format("|cff59d980Owned %d|r", d.owned))
    else
        row.line2:SetText("|cffff6262Not owned|r")
    end
    row.read:SetText("")
    local s = d.sources[1]
    local more = #d.sources > 1 and string.format("  |cff8a8f9a+%d more|r", #d.sources - 1) or ""
    if s and s.kind == "reward" then
        row.title:SetText("Reward: " .. (s.title or "?"))
        row.sub:SetText((s.need and ("at " .. s.need) or "") .. more)
    elseif s then
        row.title:SetText(s.vendor or "Vendor")
        local during = s.during
        if not during then
            for id in pairs(s.initiatives or {}) do during = Hood.Decor.InitiativeTitle(id); break end
        end
        local when = s.always and "Always there" or (during and ("During " .. during)) or ""
        row.sub:SetText(when .. more)
    elseif d.catalog and d.catalog.lines[1] then
        local l = d.catalog.lines[1]
        row.title:SetText(l.value or "")
        row.sub:SetText(l.label or "")
    else
        row.title:SetText("Source unknown")
        row.sub:SetText("")
    end
    row.title:SetTextColor(1, 1, 1)
    row.bar:Hide()
    row.pct:SetText("")
    if #d.where > 0 then
        SetPill(row.pill, string.format("%d place%s now", #d.where, #d.where == 1 and "" or "s"), GOOD)
    elseif d.always then
        SetPill(row.pill, "Always", { r, g, b })
    else
        row.pill:Hide()
    end
    if #d.where > 0 or d.fromEndeavour then row.stripe:SetVertexColor(r, g, b, 0.9) else row.stripe:SetVertexColor(1, 1, 1, 0.08) end
    SetVisit(row, d.where[1])
    row:Show()
end

local function Pages()
    return math.max(0, #list - ROWS)
end

-- Header numbers, across every neighbourhood we know.
local function Stats()
    local db = Hood.DB()
    local known, running, soon = 0, 0, 0
    if not db then return 0, 0, 0 end
    local now = time()
    for guid in pairs(db.hoods) do
        known = known + 1
        local e = db.endeavours[guid]
        if e and not e.empty and e.title and (not e.endsAt or e.endsAt > now) then
            running = running + 1
            if e.endsAt and e.endsAt - now < 24 * 3600 then soon = soon + 1 end
        end
    end
    return known, running, soon
end

local function TabCounts()
    local db = Hood.DB()
    local c = { friends = 0, guild = 0, public = 0, mine = 0 }
    if not db then return c end
    local byKind = { bnet = "friends", guild = "guild", me = "mine" }
    for _, p in pairs(db.people) do
        local t = byKind[p.kind]
        if t then for _ in pairs(p.hoods or {}) do c[t] = c[t] + 1 end end
    end
    for guid, h in pairs(db.hoods) do
        if h.public and Hood.InFinderList(guid) ~= false then c.public = c.public + 1 end
    end
    return c
end

function Draw()
    if not (frame and frame:IsShown()) or InCombatLockdown() then return end
    Collect()
    local u = UI()
    local decorTab = IsDecorTab(u)
    offset = math.max(0, math.min(offset, Pages()))
    for i = 1, ROWS do
        local entry = list[offset + i]
        if entry then
            if decorTab then DrawDecorRow(rows[i], entry) else DrawRow(rows[i], entry) end
        else
            rows[i].entry = nil
            rows[i]:Hide()
        end
    end
    -- Filter chips, relabelled per tab.
    local f = FILTERS[decorTab and "decor" or "people"]
    for n, chip in ipairs(frame.filters) do
        local spec = f[n]
        chip:SetShown(spec ~= nil)
        if spec then
            chip:SetLabel(spec.label)
            chip:SetOn(u[spec.flag] and true or false)
        end
    end
    -- The whole catalog is read the first time the Decor tab is shown.
    if decorTab and Hood.Decor and Hood.Decor.CatalogState() == "none" then Hood.Decor.LoadCatalog() end
    local sorts, current = decorTab and DECOR_SORTS or SORTS, decorTab and (u.decorSort or "name") or u.sort
    for _, s in ipairs(sorts) do
        if s.key == current then frame.sort:SetLabel("Sort: " .. s.label) end
    end
    -- Tabs, with counts.
    local counts = TabCounts()
    for _, tab in ipairs(frame.tabs) do
        local on = tab.key == u.tab
        local n = counts[tab.key]
        tab:SetLabel(tab.base .. (n and n > 0 and ("  |cff8a8f9a" .. n .. "|r") or ""))
        tab:SetOn(on)
    end
    frame.LayoutTabs()
    -- Header stats.
    local known, running, soon = Stats()
    frame.stats[1].num:SetText(known)
    frame.stats[2].num:SetText(running)
    frame.stats[3].num:SetText(soon)
    frame.stats[3].num:SetTextColor(soon > 0 and WARN[1] or 1, soon > 0 and WARN[2] or 1, soon > 0 and WARN[3] or 1)
    -- Empty state.
    if #list == 0 then
        local db = Hood.DB()
        local anyone = db and next(db.hoods)
        local head, body = "Nothing here yet", "Press Scan All to find your friends' and guild's neighbourhoods."
        if Hood.Busy() then
            head, body = "Looking...", "Asking around. This fills in as answers arrive."
        elseif decorTab and Hood.Decor and Hood.Decor.CatalogState() == "loading" then
            head, body = "Reading the housing catalog...", "Every decor in the game, a moment."
        elseif decorTab then
            head, body = "No decor matches", "Try clearing the search or a filter."
        elseif anyone then
            head, body = "Nothing matches on this tab", "Try clearing the search or a filter, or scan this tab."
        end
        frame.empty.head:SetText(head)
        frame.empty.body:SetText(body)
        frame.empty:Show()
    else
        frame.empty:Hide()
    end
    -- Scroll thumb.
    local total = #list
    if total > ROWS then
        local track = frame.track
        local h = track:GetHeight()
        local th = math.max(24, h * ROWS / total)
        frame.thumb:SetHeight(th)
        frame.thumb:ClearAllPoints()
        frame.thumb:SetPoint("TOP", track, "TOP", 0, -(h - th) * offset / (total - ROWS))
        track:Show()
        frame.thumb:Show()
    else
        frame.track:Hide()
        frame.thumb:Hide()
    end
    frame.count:SetText(total == 0 and "" or string.format("%d-%d of %d", offset + 1, math.min(offset + ROWS, total), total))
    frame.stop:SetShown(Hood.Busy())
    frame.subtitle:SetText(decorTab and "Every decor in the game, and where an endeavour offers it"
        or "Endeavours running in your friends', guild and public neighbourhoods")
end

-- Status line and visit cooldown: cheap, ticked while the window is open.
local function Tick()
    if not frame then return end
    local status = Hood.Status()
    if not status and Hood.Decor and Hood.Decor.CatalogState() == "loading" then
        status = "Reading the housing catalog..."
    end
    frame.status:SetText(status or (Hood.Busy() and "Working..." or "Ready"))
    frame.dots:SetShown(status ~= nil or Hood.Busy())
    local cd = Hood.VisitCooldownLeft()
    if cd > 0 then
        frame.cdDot:SetVertexColor(WARN[1], WARN[2], WARN[3])
        frame.cooldown:SetText("Visit cooldown " .. (Clock(cd) or ""))
    else
        frame.cdDot:SetVertexColor(GOOD[1], GOOD[2], GOOD[3])
        frame.cooldown:SetText("Visit ready")
    end
end

-- ============================================================================
-- Building
-- ============================================================================

local function NewRow(i)
    local row = CreateFrame("Button", nil, frame.list)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * (ROW_H + CARD_GAP))
    row:SetPoint("TOPRIGHT", -10, -(i - 1) * (ROW_H + CARD_GAP))
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.bg = Tex(row, "BACKGROUND", 1, 1, 1, 0.035)
    row.bg:SetAllPoints()
    Border(row, 1, 1, 1, 0.06)
    row.stripe = Tex(row, "ARTWORK", 1, 1, 1, 0.1)
    row.stripe:SetPoint("TOPLEFT", 1, -1)
    row.stripe:SetPoint("BOTTOMLEFT", 1, 1)
    row.stripe:SetWidth(3)

    -- Avatar: a coloured circle with the initial, or the decor's own icon.
    local a = {}
    a.circle = row:CreateTexture(nil, "ARTWORK")
    a.circle:SetTexture(WHITE)
    a.circle:SetSize(30, 30)
    a.circle:SetPoint("LEFT", 14, 0)
    local mask = row:CreateMaskTexture()
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(a.circle)
    a.circle:AddMaskTexture(mask)
    a.letter = Text(row, fontName, "CENTER", 0.08, 0.08, 0.1)
    a.letter:SetShadowOffset(0, 0)
    a.letter:SetPoint("CENTER", a.circle, "CENTER", 0, 0)
    a.icon = row:CreateTexture(nil, "ARTWORK")
    a.icon:SetSize(30, 30)
    a.icon:SetPoint("LEFT", 14, 0)
    a.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    a.frame = CreateFrame("Frame", nil, row)
    a.frame:SetPoint("TOPLEFT", a.icon, -1, 1)
    a.frame:SetPoint("BOTTOMRIGHT", a.icon, 1, -1)
    Border(a.frame, 1, 1, 1, 0.15)
    a.star = row:CreateTexture(nil, "OVERLAY")
    a.star:SetSize(14, 14)
    a.star:SetPoint("CENTER", a.circle, "TOPRIGHT", -2, -2)
    a.star:SetAtlas("auctionhouse-icon-favorite")
    a.star:Hide()
    row.avatar = a

    -- Who / where.
    row.line1 = Text(row, fontName)
    row.line1:SetPoint("TOPLEFT", 54, -8)
    row.line1:SetWidth(170)
    row.line2 = Text(row, fontSmall, "LEFT", DIM[1], DIM[2], DIM[3])
    row.line2:SetPoint("TOPLEFT", row.line1, "BOTTOMLEFT", 0, -3)
    row.line2:SetWidth(170)

    -- Endeavour.
    row.title = Text(row, fontName)
    row.title:SetPoint("TOPLEFT", 236, -8)
    row.title:SetWidth(230)
    row.sub = Text(row, fontSmall, "LEFT", DIM[1], DIM[2], DIM[3])
    row.sub:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -3)
    row.sub:SetWidth(230)

    -- Progress: a slim track, a gradient fill, a bright leading edge and
    -- ticks at each milestone.
    local bar = CreateFrame("Frame", nil, row)
    bar:SetSize(150, 6)
    bar:SetPoint("LEFT", 480, -6)
    bar.track = Tex(bar, "BACKGROUND", 1, 1, 1, 0.07)
    bar.track:SetAllPoints()
    bar.fill = bar:CreateTexture(nil, "ARTWORK")
    bar.fill:SetTexture(WHITE)
    bar.fill:SetPoint("TOPLEFT")
    bar.fill:SetPoint("BOTTOMLEFT")
    bar.glow = Tex(bar, "OVERLAY", 1, 1, 1, 0.9)
    bar.glow:SetSize(2, 10)
    bar.glow:SetPoint("CENTER", bar.fill, "RIGHT", 0, 0)
    bar.ticks = {}
    for t = 1, MAX_TICKS do
        local tick = Tex(bar, "OVERLAY", 1, 1, 1, 0.7)
        tick:SetSize(2, 10)
        tick:Hide()
        bar.ticks[t] = tick
    end
    row.bar = bar
    row.pct = Text(row, fontSmall, "LEFT", 0.92, 0.92, 0.95)
    row.pct:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, 5)

    -- Time-left pill (or "N places now" on decor).
    local pill = CreateFrame("Frame", nil, row)
    pill:SetHeight(20)
    pill:SetPoint("LEFT", 646, 6)
    pill.bg = Tex(pill, "BACKGROUND", 1, 1, 1, 0.1)
    pill.bg:SetAllPoints()
    Border(pill, 1, 1, 1, 0.2)
    pill.text = Text(pill, fontTiny, "CENTER")
    pill.text:SetPoint("CENTER")
    pill:Hide()
    row.pill = pill
    row.read = Text(row, fontTiny, "LEFT", FAINT[1], FAINT[2], FAINT[3])
    row.read:SetPoint("TOPLEFT", pill, "BOTTOMLEFT", 1, -3)

    -- The secure visit button (see the file header).
    local v = CreateFrame("Button", nil, row, "SecureActionButtonTemplate")
    v:SetSize(64, 26)
    v:SetPoint("RIGHT", -10, 0)
    v.bg = Tex(v, "BACKGROUND", 1, 1, 1, 0.05)
    v.bg:SetAllPoints()
    Border(v, 1, 1, 1, 0.1)
    local vhl = Tex(v, "HIGHLIGHT", 1, 1, 1, 0.12)
    vhl:SetAllPoints()
    v.label = Text(v, fontSmall, "CENTER")
    v.label:SetPoint("CENTER")
    v:RegisterForClicks("AnyUp", "AnyDown")
    v:HookScript("OnClick", function(self, _, down)
        if down then return end
        if self.mode == "find" and row.entry and row.entry.key then
            self.label:SetText("...")
            Hood.FetchPerson(row.entry.key)
        elseif self.mode == "tour" and row.entry then
            self.label:SetText("...")
            Hood.TourPublic(row.entry.guid, function(ok)
                if ok and frame:IsShown() and not InCombatLockdown() then frame:Hide() end
            end)
        elseif self.mode == "visit" and not InCombatLockdown() then
            frame:Hide()
        end
    end)
    v:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.mode == "visit" and self.house then
            GameTooltip:SetText("Visit " .. tostring(self.house.owner or "this house"))
            if self.house.houseName then GameTooltip:AddLine(self.house.houseName, 1, 1, 1) end
            local cd = Hood.VisitCooldownLeft()
            if cd > 0 then GameTooltip:AddLine("On cooldown: " .. (Clock(cd) or ""), 1, 0.4, 0.4) end
        elseif self.mode == "find" then
            GameTooltip:SetText("Find their houses")
            GameTooltip:AddLine("House details only last one session. This asks again, then the button becomes Visit.", 1, 1, 1, true)
        elseif self.mode == "tour" then
            GameTooltip:SetText("Visit this neighbourhood")
            GameTooltip:AddLine("Does what Visit does in Blizzard's house finder: takes you to a free plot there to look around. It uses the visit cooldown.", 1, 1, 1, true)
            local cd = Hood.VisitCooldownLeft()
            if cd > 0 then GameTooltip:AddLine("On cooldown: " .. (Clock(cd) or ""), 1, 0.4, 0.4) end
        elseif self.mode == "gone" then
            GameTooltip:SetText("Not in the house finder's list now")
            GameTooltip:AddLine("The house finder offers a different set of neighbourhoods each time it is asked, and only lets you visit the ones it offered last.", 1, 1, 1, true)
        else
            GameTooltip:SetText("No house known here")
            GameTooltip:AddLine("Public neighbourhoods can be visited through Blizzard's house finder, or through a friend who lives there.", 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    v:HookScript("OnLeave", GameTooltip_Hide)
    row.visit = v

    -- Hover: lift the card and light its border in the accent.
    row:SetScript("OnEnter", function(self)
        local r, g, b = Accent()
        self.bg:SetVertexColor(1, 1, 1, 0.07)
        BorderColor(self, r, g, b, 0.45)
        if self.entry and self.entry.decorID then DecorTooltip(self) else RowTooltip(self) end
    end)
    row:SetScript("OnLeave", function(self)
        self.bg:SetVertexColor(1, 1, 1, 0.035)
        BorderColor(self, 1, 1, 1, 0.06)
        GameTooltip_Hide()
    end)
    row:SetScript("OnClick", function(self, mouse)
        if mouse == "RightButton" then
            RowMenu(self)
        elseif IsShiftKeyDown() and self.entry and Hood.LinkInChat then
            Hood.LinkInChat(self.entry)
        elseif self.entry and self.entry.decorID then
            DecorJump(self.entry)
        end
    end)
    row:Hide()
    return row
end

local function SavePoint()
    local u = UI()
    local point, _, rel, x, y = frame:GetPoint(1)
    u.point = { point, rel, x, y }
end

local function Build()
    if frame then return end
    local r, g, b = Accent()
    frame = CreateFrame("Frame", "SquizzumablesNeighbourhoods", UIParent)
    frame:SetSize(W, H)
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); SavePoint() end)
    local u = UI()
    if u.point then
        frame:SetPoint(u.point[1], UIParent, u.point[2], u.point[3], u.point[4])
    else
        frame:SetPoint("CENTER")
    end
    frame:Hide()
    tinsert(UISpecialFrames, "SquizzumablesNeighbourhoods")

    -- Body: a deep base, a faint vertical sheen, a hairline border, a shadow.
    local base = Tex(frame, "BACKGROUND", 0.055, 0.058, 0.07, 0.97, -7)
    base:SetAllPoints()
    local sheen = frame:CreateTexture(nil, "BACKGROUND", nil, -6)
    sheen:SetTexture(WHITE)
    sheen:SetAllPoints()
    sheen:SetGradient("VERTICAL", CreateColor(1, 1, 1, 0), CreateColor(1, 1, 1, 0.025))
    Border(frame, 1, 1, 1, 0.09)
    Shadow(frame, 16)

    -- Header band: the accent washing in from the top left.
    local band = frame:CreateTexture(nil, "BACKGROUND", nil, -5)
    band:SetTexture(WHITE)
    band:SetPoint("TOPLEFT", 1, -1)
    band:SetPoint("TOPRIGHT", -1, -1)
    band:SetHeight(64)
    band:SetGradient("VERTICAL", CreateColor(r, g, b, 0), CreateColor(r, g, b, 0.16))
    local band2 = frame:CreateTexture(nil, "BACKGROUND", nil, -4)
    band2:SetTexture(WHITE)
    band2:SetPoint("TOPLEFT", 1, -1)
    band2:SetSize(W * 0.55, 64)
    band2:SetGradient("HORIZONTAL", CreateColor(r, g, b, 0.12), CreateColor(r, g, b, 0))
    local hair = frame:CreateTexture(nil, "ARTWORK")
    hair:SetTexture(WHITE)
    hair:SetPoint("TOPLEFT", 1, -65)
    hair:SetPoint("TOPRIGHT", -1, -65)
    hair:SetHeight(1)
    hair:SetGradient("HORIZONTAL", CreateColor(r, g, b, 0.9), CreateColor(r, g, b, 0))

    local logo = frame:CreateTexture(nil, "ARTWORK")
    logo:SetSize(30, 30)
    logo:SetPoint("TOPLEFT", 18, -17)
    logo:SetAtlas("house-decor-budget-icon")
    logo:SetVertexColor(r, g, b)
    local title = Text(frame, fontTitle)
    title:SetPoint("TOPLEFT", 58, -15)
    title:SetText("Neighbourhood Endeavours")
    frame.subtitle = Text(frame, fontSmall, "LEFT", DIM[1], DIM[2], DIM[3])
    frame.subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)

    -- Stats, right of the title.
    frame.stats = {}
    local statSpecs = { { "Neighbourhoods" }, { "Running now" }, { "End within a day" } }
    local prev
    for i = #statSpecs, 1, -1 do
        local s = CreateFrame("Frame", nil, frame)
        s:SetSize(104, 40)
        if prev then s:SetPoint("RIGHT", prev, "LEFT", -6, 0) else s:SetPoint("TOPRIGHT", -46, -12) end
        s.bg = Tex(s, "BACKGROUND", 1, 1, 1, 0.04)
        s.bg:SetAllPoints()
        Border(s, 1, 1, 1, 0.07)
        s.num = Text(s, fontStat, "LEFT")
        s.num:SetPoint("TOPLEFT", 10, -4)
        s.label = Text(s, fontTiny, "LEFT", DIM[1], DIM[2], DIM[3])
        s.label:SetPoint("BOTTOMLEFT", 10, 5)
        s.label:SetText(statSpecs[i][1])
        frame.stats[i] = s
        prev = s
    end

    -- Close: a drawn X.
    local close = CreateFrame("Button", nil, frame)
    close:SetSize(26, 26)
    close:SetPoint("TOPRIGHT", -10, -10)
    local x1 = Tex(close, "ARTWORK", DIM[1], DIM[2], DIM[3], 1)
    x1:SetSize(14, 2); x1:SetPoint("CENTER"); x1:SetRotation(math.rad(45))
    local x2 = Tex(close, "ARTWORK", DIM[1], DIM[2], DIM[3], 1)
    x2:SetSize(14, 2); x2:SetPoint("CENTER"); x2:SetRotation(math.rad(-45))
    local chl = Tex(close, "HIGHLIGHT", 1, 1, 1, 0.08)
    chl:SetAllPoints()
    close:SetScript("OnEnter", function() x1:SetVertexColor(1, 1, 1); x2:SetVertexColor(1, 1, 1) end)
    close:SetScript("OnLeave", function() x1:SetVertexColor(DIM[1], DIM[2], DIM[3]); x2:SetVertexColor(DIM[1], DIM[2], DIM[3]) end)
    close:SetScript("OnClick", function() if not InCombatLockdown() then frame:Hide() end end)

    -- Tabs: a segmented control.
    local seg = CreateFrame("Frame", nil, frame)
    seg:SetPoint("TOPLEFT", 16, -78)
    seg:SetHeight(30)
    seg.bg = Tex(seg, "BACKGROUND", 0, 0, 0, 0.35)
    seg.bg:SetAllPoints()
    Border(seg, 1, 1, 1, 0.06)
    frame.tabs = {}
    for i, t in ipairs(TABS) do
        local tab = Chip(seg, t.label, { h = 24, font = fontName })
        tab.key, tab.base = t.key, t.label
        tab:SetScript("OnClick", function()
            UI().tab = t.key
            offset = 0
            Draw()
            if t.key == "public" then frame.RefreshPublicTab() end
        end)
        frame.tabs[i] = tab
    end
    function frame.LayoutTabs()
        local x = 3
        for _, tab in ipairs(frame.tabs) do
            tab:ClearAllPoints()
            tab:SetPoint("LEFT", seg, "LEFT", x, 0)
            x = x + tab:GetWidth() + 3
        end
        seg:SetWidth(x)
    end

    -- Scan buttons.
    local scanAll = Chip(frame, "Scan All", { primary = true, h = 28, font = fontName })
    scanAll:SetPoint("TOPRIGHT", -16, -79)
    scanAll:SetScript("OnClick", function() Hood.Scan("all") end)
    Tip(scanAll, "Scan All", "Your houses, the house finder, every Battle.net friend and guild member, then every endeavour. A big friends list takes a minute or two.")
    local scanTab = Chip(frame, "Scan Tab", { h = 28, font = fontName })
    scanTab:SetPoint("RIGHT", scanAll, "LEFT", -6, 0)
    scanTab:SetScript("OnClick", function()
        for _, t in ipairs(TABS) do if t.key == UI().tab then Hood.Scan(t.scan) end end
    end)
    Tip(scanTab, "Scan this tab", "Only this tab's people or neighbourhoods, then their endeavours.")
    frame.stop = Chip(frame, "Stop", { h = 28, font = fontName })
    frame.stop:SetPoint("RIGHT", scanTab, "LEFT", -6, 0)
    frame.stop:SetScript("OnClick", function() Hood.Stop() end)

    -- Search.
    local sb = CreateFrame("EditBox", nil, frame)
    sb:SetSize(250, 26)
    sb:SetPoint("TOPLEFT", 16, -116)
    sb:SetAutoFocus(false)
    sb:SetFontObject(fontSmall)
    sb:SetTextInsets(26, 8, 0, 0)
    sb.bg = Tex(sb, "BACKGROUND", 0, 0, 0, 0.35)
    sb.bg:SetAllPoints()
    Border(sb, 1, 1, 1, 0.08)
    local mag = sb:CreateTexture(nil, "OVERLAY")
    mag:SetSize(12, 12)
    mag:SetPoint("LEFT", 9, 0)
    mag:SetAtlas("common-search-magnifyingglass")
    mag:SetVertexColor(DIM[1], DIM[2], DIM[3])
    local hint = Text(sb, fontSmall, "LEFT", FAINT[1], FAINT[2], FAINT[3])
    hint:SetPoint("LEFT", 26, 0)
    hint:SetText("Search people, endeavours or decor")
    sb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    sb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    sb:SetScript("OnEditFocusGained", function(self) BorderColor(self, r, g, b, 0.6) end)
    sb:SetScript("OnEditFocusLost", function(self) BorderColor(self, 1, 1, 1, 0.08) end)
    sb:SetScript("OnTextChanged", function(self)
        search = self:GetText() or ""
        hint:SetShown(search == "")
        offset = 0
        Draw()
    end)
    frame.searchBox = sb

    -- Filter chips: each writes whichever flag it means on the current tab.
    frame.filters = {}
    local prevChip = sb
    for n = 1, 3 do
        local chip = Chip(frame, "", { h = 26 })
        chip:SetPoint("LEFT", prevChip, "RIGHT", n == 1 and 10 or 6, 0)
        chip:SetScript("OnClick", function()
            local u2 = UI()
            local spec = FILTERS[IsDecorTab(u2) and "decor" or "people"][n]
            if not spec then return end
            u2[spec.flag] = (not u2[spec.flag]) and true or nil
            offset = 0
            Draw()
        end)
        frame.filters[n] = chip
        prevChip = chip
    end
    frame.sort = Chip(frame, "Sort", { h = 26 })
    frame.sort:SetPoint("TOPRIGHT", -16, -116)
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
    Tip(frame.sort, "Sort", "Click for the next order. Favourites always come first.")

    -- The list of cards, plus a slim scroll indicator.
    frame.list = CreateFrame("Frame", nil, frame)
    frame.list:SetPoint("TOPLEFT", 16, -LIST_TOP)
    frame.list:SetPoint("TOPRIGHT", -16, -LIST_TOP)
    frame.list:SetHeight(ROWS * (ROW_H + CARD_GAP) - CARD_GAP)
    frame.list:EnableMouseWheel(true)
    frame.list:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - delta * 2
        Draw()
    end)
    for i = 1, ROWS do rows[i] = NewRow(i) end
    frame.track = Tex(frame.list, "BACKGROUND", 1, 1, 1, 0.05)
    frame.track:SetWidth(4)
    frame.track:SetPoint("TOPRIGHT", 0, 0)
    frame.track:SetPoint("BOTTOMRIGHT", 0, 0)
    frame.thumb = Tex(frame.list, "ARTWORK", r, g, b, 0.75)
    frame.thumb:SetWidth(4)

    -- Empty state.
    frame.empty = CreateFrame("Frame", nil, frame.list)
    frame.empty:SetSize(400, 120)
    frame.empty:SetPoint("CENTER")
    local eIcon = frame.empty:CreateTexture(nil, "ARTWORK")
    eIcon:SetSize(48, 48)
    eIcon:SetPoint("TOP")
    eIcon:SetAtlas("house-decor-budget-icon")
    eIcon:SetVertexColor(r, g, b, 0.5)
    frame.empty.head = Text(frame.empty, fontName, "CENTER")
    frame.empty.head:SetPoint("TOP", eIcon, "BOTTOM", 0, -10)
    frame.empty.body = Text(frame.empty, fontSmall, "CENTER", DIM[1], DIM[2], DIM[3])
    frame.empty.body:SetPoint("TOP", frame.empty.head, "BOTTOM", 0, -6)

    -- Footer: status with working dots, page count, auto-scan, cooldown.
    local foot = frame:CreateTexture(nil, "BACKGROUND", nil, -5)
    foot:SetTexture(WHITE)
    foot:SetPoint("BOTTOMLEFT", 1, 1)
    foot:SetPoint("BOTTOMRIGHT", -1, 1)
    foot:SetHeight(FOOTER - 6)
    foot:SetVertexColor(0, 0, 0, 0.25)
    local footLine = Tex(frame, "ARTWORK", 1, 1, 1, 0.06)
    footLine:SetPoint("BOTTOMLEFT", foot, "TOPLEFT")
    footLine:SetPoint("BOTTOMRIGHT", foot, "TOPRIGHT")
    footLine:SetHeight(1)

    frame.dots = CreateFrame("Frame", nil, frame)
    frame.dots:SetSize(22, 6)
    frame.dots:SetPoint("BOTTOMLEFT", 18, 14)
    for d = 1, 3 do
        local dot = Tex(frame.dots, "ARTWORK", r, g, b, 1)
        dot:SetSize(4, 4)
        dot:SetPoint("LEFT", (d - 1) * 7, 0)
        local ag = dot:CreateAnimationGroup()
        ag:SetLooping("REPEAT")
        local a1 = ag:CreateAnimation("Alpha")
        a1:SetFromAlpha(0.25); a1:SetToAlpha(1); a1:SetDuration(0.35); a1:SetStartDelay((d - 1) * 0.15); a1:SetOrder(1)
        local a2 = ag:CreateAnimation("Alpha")
        a2:SetFromAlpha(1); a2:SetToAlpha(0.25); a2:SetDuration(0.35); a2:SetOrder(2)
        ag:Play()
    end
    frame.status = Text(frame, fontSmall, "LEFT", DIM[1], DIM[2], DIM[3])
    frame.status:SetPoint("BOTTOMLEFT", 46, 12)
    frame.status:SetWidth(290)
    frame.count = Text(frame, fontTiny, "CENTER", FAINT[1], FAINT[2], FAINT[3])
    frame.count:SetPoint("BOTTOM", 0, 13)
    frame.cooldown = Text(frame, fontSmall, "RIGHT", DIM[1], DIM[2], DIM[3])
    frame.cooldown:SetPoint("BOTTOMRIGHT", -18, 12)
    frame.cdDot = Tex(frame, "ARTWORK", GOOD[1], GOOD[2], GOOD[3], 1)
    frame.cdDot:SetSize(6, 6)
    frame.cdDot:SetPoint("RIGHT", frame.cooldown, "LEFT", -6, 0)

    -- Background scans (Housing/NeighbourhoodsExtras.lua): a small switch.
    if Hood.SetAutoScan then
        local sw = CreateFrame("Button", nil, frame)
        sw:SetSize(150, 18)
        sw:SetPoint("BOTTOMRIGHT", -190, 10)
        local track = Tex(sw, "BACKGROUND", 1, 1, 1, 0.1)
        track:SetSize(26, 14)
        track:SetPoint("LEFT")
        local knob = Tex(sw, "ARTWORK", 1, 1, 1, 1)
        knob:SetSize(10, 10)
        local label = Text(sw, fontSmall, "LEFT", DIM[1], DIM[2], DIM[3])
        label:SetPoint("LEFT", track, "RIGHT", 7, 0)
        label:SetText("Scan every 30 min")
        local function Refresh()
            local on = Hood.AutoScanEnabled()
            knob:ClearAllPoints()
            knob:SetPoint("CENTER", track, on and "RIGHT" or "LEFT", on and -7 or 7, 0)
            if on then track:SetVertexColor(r, g, b, 0.85) else track:SetVertexColor(1, 1, 1, 0.12) end
            knob:SetVertexColor(on and 0.06 or 0.75, on and 0.06 or 0.75, on and 0.08 or 0.78)
        end
        sw:SetScript("OnClick", function() Hood.SetAutoScan(not Hood.AutoScanEnabled()); Refresh() end)
        sw:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Background scans")
            GameTooltip:AddLine("Scan All every 30 minutes, out of combat and outside instances, window open or not.", 1, 1, 1, true)
            local other = Hood.StandAsideFor and Hood.StandAsideFor()
            if other then
                GameTooltip:AddLine(other .. " is loaded, so background scans are paused: both read through the same shared view and would mix up each other's answers.", 1, 0.5, 0.3, true)
            end
            GameTooltip:Show()
        end)
        sw:SetScript("OnLeave", GameTooltip_Hide)
        Refresh()
        frame.auto = sw
    end

    -- The house finder offers a new set each time and only the latest can be
    -- visited, so the Public tab asks for a fresh one whenever it is opened
    -- (not more than once per 10 seconds, and not over a running scan).
    local publicAskedAt = 0
    function frame.RefreshPublicTab()
        if Hood.Busy() or Hood.PauseReason() or GetTime() - publicAskedAt < 10 then return end
        publicAskedAt = GetTime()
        Hood.Scan("public", false)
    end

    -- Opening: a quick fade while rising 10px into place (an instant 10px
    -- drop first, then the lift; translations add up while playing and the
    -- frame is back on its own point when the group ends).
    local open = frame:CreateAnimationGroup()
    local drop = open:CreateAnimation("Translation")
    drop:SetOffset(0, -10); drop:SetDuration(0.001); drop:SetOrder(1)
    local fade = open:CreateAnimation("Alpha")
    fade:SetFromAlpha(0); fade:SetToAlpha(1); fade:SetDuration(0.18); fade:SetSmoothing("OUT"); fade:SetOrder(2)
    local lift = open:CreateAnimation("Translation")
    lift:SetOffset(0, 10); lift:SetDuration(0.18); lift:SetSmoothing("OUT"); lift:SetOrder(2)

    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.5 then return end
        elapsed = 0
        Tick()
    end)
    frame:SetScript("OnShow", function()
        offset = 0
        open:Stop()
        open:Play()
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

Hood.OnChange(Draw)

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
if C_AddOns.IsAddOnLoaded("Blizzard_HousingHouseFinder") then HookFinder() end
