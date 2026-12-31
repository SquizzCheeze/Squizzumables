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

local W = 760
local ROWS = 12
local ROW_H = 28
-- List top (116) + the rows + a 34px footer strip, so the status line never
-- sits on the last row (it did at a fixed 476).
local H = 116 + ROWS * (ROW_H + 2) + 34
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
local HEADINGS = {
    people = { who = "Who", hood = "Neighbourhood", title = "Endeavour", bar = "Progress", left = "Time left", checked = "Read" },
    decor  = { who = "Decor", hood = "Owned", title = "Source", bar = "", left = "Places now", checked = "Wish" },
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
-- Drawing
-- ============================================================================

local function SetVisit(row, entry)
    local v = row.visit
    local house = entry and Hood.HouseFor(entry.guid, entry.key)
    if house then
        v:SetAttribute("type", "visithouse")
        v:SetAttribute("house-neighborhood-guid", entry.guid)
        v:SetAttribute("house-guid", house.houseGUID)
        v:SetAttribute("house-plot-id", tostring(house.plotID))
        v.mode = "visit"
        v.house = house
        v.label:SetText("Visit")
        v.label:SetTextColor(Accent())
        v:Enable()
    else
        v:SetAttribute("type", nil)
        v.house = nil
        if entry and entry.key then
            v.mode = "find"
            v.label:SetText("Find")
            v.label:SetTextColor(C("text")[1], C("text")[2], C("text")[3])
            v:Enable()
        elseif entry and entry.public and Hood.InFinderList(entry.guid) == false then
            -- Seen in an earlier house-finder list, not the latest one: the
            -- finder only lets you visit what it offered last.
            v.mode = "gone"
            v.label:SetText("gone")
            v.label:SetTextColor(C("textDim")[1], C("textDim")[2], C("textDim")[3])
            v:Enable()
        elseif entry and entry.public then
            -- The house finder's own Visit: a free plot there (Hood.TourPublic).
            v.mode = "tour"
            v.label:SetText(Hood.TourBusy() and "..." or "Visit")
            v.label:SetTextColor(Accent())
            v:Enable()
        else
            v.mode = nil
            v.label:SetText("-")
            v.label:SetTextColor(C("textDim")[1], C("textDim")[2], C("textDim")[3])
            v:Disable()
        end
    end
end

local function DrawRow(row, entry)
    row.entry = entry
    local e = entry.e
    row.who:SetText((entry.fav and "|A:auctionhouse-icon-favorite:12:12|a " or "") .. (entry.who or "?"))
    row.hood:SetText(entry.hoodName or "?")
    if not e then
        row.title:SetText("|cff888888not read yet|r")
        row.bar:Hide()
        row.left:SetText("")
    elseif e.empty then
        row.title:SetText("|cff888888no endeavour|r")
        row.bar:Hide()
        row.left:SetText("")
    else
        row.title:SetText(e.title or "?")
        row.bar:SetValue(math.min(100, e.pct or 0))
        row.bar.text:SetText((e.pct or "?") .. "%")
        row.bar:Show()
        local left = e.endsAt and Clock(e.endsAt - time())
        row.left:SetText(left or (e.endsAt and "|cffff6060ended|r" or ""))
    end
    row.checked:SetText(e and e.checked and Hood.Ago(e.checked) or "")
    row.decor:SetShown(HasDecor(e))
    row.star:Hide()
    SetVisit(row, entry)
    row:Show()
end

local function DrawDecorRow(row, d)
    row.entry = d
    row.who:SetText(d.name or "?")
    if d.owned == nil then
        row.hood:SetText("|cff888888?|r")
    elseif d.owned > 0 then
        row.hood:SetText("|cff66dd66" .. d.owned .. "|r")
    else
        row.hood:SetText("|cffff6666none|r")
    end
    local s = d.sources[1]
    local more = #d.sources > 1 and string.format(" |cff888888+%d|r", #d.sources - 1) or ""
    if s and s.kind == "reward" then
        row.title:SetText((s.title or "?") .. more)
    elseif s then
        row.title:SetText("|cff66ccff" .. (s.vendor or "Vendor") .. "|r" .. more)
    elseif d.catalog and d.catalog.lines[1] then
        -- Catalog-only decor: the game's first source line, e.g. "Vendor: Ribbit".
        local l = d.catalog.lines[1]
        row.title:SetText("|cff999999" .. (l.label and (l.label .. ": ") or "") .. (l.value or "") .. "|r")
    else
        row.title:SetText("")
    end
    row.bar:Hide()
    row.left:SetText(#d.where > 0 and tostring(#d.where) or (d.always and "always" or "|cff888888-|r"))
    row.checked:SetText("")
    row.decor:Hide()
    row.star:SetShown(d.wish)
    SetVisit(row, d.where[1])
    row:Show()
end

local function Pages()
    return math.max(0, #list - ROWS)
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
    local mode = decorTab and "decor" or "people"
    for key, fs in pairs(frame.heads) do fs:SetText(HEADINGS[mode][key] or "") end
    local f = FILTERS[mode]
    frame.onlyActive.text:SetText(f[1].label)
    frame.onlyDecor.text:SetText(f[2].label)
    frame.onlyActive:SetChecked(u[f[1].flag])
    frame.onlyDecor:SetChecked(u[f[2].flag])
    frame.onlyThird:SetShown(f[3] ~= nil)
    frame.onlyThird.text:SetShown(f[3] ~= nil)
    if f[3] then
        frame.onlyThird.text:SetText(f[3].label)
        frame.onlyThird:SetChecked(u[f[3].flag])
    end
    -- The whole catalog is read the first time the Decor tab is shown.
    if decorTab and Hood.Decor and Hood.Decor.CatalogState() == "none" then Hood.Decor.LoadCatalog() end
    local sorts, current = decorTab and DECOR_SORTS or SORTS, decorTab and (u.decorSort or "name") or u.sort
    for _, s in ipairs(sorts) do
        if s.key == current then frame.sort:SetText("Sort: " .. s.label) end
    end
    for _, tab in ipairs(frame.tabs) do
        local on = tab.key == u.tab
        if on then tab.text:SetTextColor(Accent()) else
            tab.text:SetTextColor(C("textDim")[1], C("textDim")[2], C("textDim")[3])
        end
        tab.line:SetShown(on)
    end
    if #list == 0 then
        local db = Hood.DB()
        local anyone = db and next(db.hoods)
        local text = Hood.Busy() and "Looking..." or anyone and "Nothing matches on this tab."
            or "Nothing known yet. Press Scan All."
        if decorTab and Hood.Decor and Hood.Decor.CatalogState() == "loading" then
            text = "Reading the housing catalog..."
        elseif decorTab and not Hood.Busy() then
            text = "No decor matches."
        end
        frame.empty:SetText(text)
        frame.empty:Show()
    else
        frame.empty:Hide()
    end
    frame.count:SetText(#list == 0 and "" or string.format("%d-%d of %d", offset + 1,
        math.min(offset + ROWS, #list), #list))
    frame.stop:SetShown(Hood.Busy())
end

-- Status line and visit cooldown: cheap, ticked while the window is open.
local function Tick()
    if not frame then return end
    local status = Hood.Status()
    local cd = Hood.VisitCooldownLeft()
    local cdText = cd > 0 and ("Visit cooldown: " .. (Clock(cd) or "")) or "Visit: ready"
    if not status and Hood.Decor and Hood.Decor.CatalogState() == "loading" then
        status = "Reading the housing catalog..."
    end
    frame.status:SetText(status or "")
    frame.cooldown:SetText(cdText)
end

-- ============================================================================
-- Building
-- ============================================================================

local function Text(parent, template, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

local function Backdrop(f, bg, border)
    ns.ApplySQBackdrop(f, bg, border)
end

local function Check(parent, label, onClick)
    local b = CreateFrame("CheckButton", nil, parent, "BackdropTemplate")
    b:SetSize(14, 14)
    Backdrop(b, C("control"), C("border"))
    local tick = b:CreateTexture(nil, "OVERLAY")
    tick:SetPoint("TOPLEFT", 3, -3)
    tick:SetPoint("BOTTOMRIGHT", -3, 3)
    tick:SetColorTexture(Accent())
    b:SetCheckedTexture(tick)
    b.text = Text(parent, "GameFontHighlightSmall")
    b.text:SetPoint("LEFT", b, "RIGHT", 6, 0)
    b.text:SetText(label)
    b:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or nil) end)
    return b
end

local function FlatButton(parent, label, w, h)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(w, h or 20)
    Backdrop(b, C("control"), C("border"))
    b.text = Text(b, "GameFontHighlightSmall", "CENTER")
    b.text:SetPoint("CENTER")
    b.text:SetText(label)
    b.SetText = function(self, t) self.text:SetText(t) end
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.08)
    return b
end

local COLS = {   -- x, width
    who = { 10, 120 }, hood = { 136, 140 }, title = { 282, 168 }, bar = { 456, 86 },
    left = { 550, 74 }, checked = { 628, 52 }, visit = { 688, 56 },
}

local function NewRow(i)
    local row = CreateFrame("Button", nil, frame.list)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * (ROW_H + 2))
    row:SetPoint("TOPRIGHT", 0, -(i - 1) * (ROW_H + 2))
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.03 or 0.05)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.08)

    local function Col(key, template, justify)
        local fs = Text(row, template, justify)
        fs:SetPoint("LEFT", row, "LEFT", COLS[key][1], 0)
        fs:SetWidth(COLS[key][2])
        return fs
    end
    row.who = Col("who", "GameFontHighlight")
    row.hood = Col("hood")
    row.title = Col("title", "GameFontNormalSmall")
    row.left = Col("left")
    row.checked = Col("checked", "GameFontDisableSmall")

    row.decor = row:CreateTexture(nil, "OVERLAY")
    row.decor:SetSize(14, 14)
    row.decor:SetPoint("RIGHT", row, "LEFT", COLS.bar[1] - 2, 0)
    row.decor:SetAtlas("house-decor-budget-icon")   -- Blizzard's decor icon (house editor)

    -- Wishlist star (Decor tab), in the "Wish" column.
    row.star = row:CreateTexture(nil, "OVERLAY")
    row.star:SetSize(16, 16)
    row.star:SetPoint("LEFT", row, "LEFT", COLS.checked[1] + 6, 0)
    row.star:SetAtlas("auctionhouse-icon-favorite")
    row.star:Hide()

    local bar = CreateFrame("StatusBar", nil, row, "BackdropTemplate")
    bar:SetSize(COLS.bar[2], 14)
    bar:SetPoint("LEFT", row, "LEFT", COLS.bar[1], 0)
    bar:SetStatusBarTexture(WHITE)
    bar:SetStatusBarColor(Accent())
    bar:SetMinMaxValues(0, 100)
    Backdrop(bar, C("control"), C("border"))
    bar.text = Text(bar, "GameFontHighlightSmall", "CENTER")
    bar.text:SetPoint("CENTER")
    row.bar = bar

    -- The secure visit button (see the file header).
    local v = CreateFrame("Button", nil, row, "SecureActionButtonTemplate, BackdropTemplate")
    v:SetSize(COLS.visit[2], 20)
    v:SetPoint("LEFT", row, "LEFT", COLS.visit[1], 0)
    Backdrop(v, C("control"), C("border"))
    v.label = Text(v, "GameFontHighlightSmall", "CENTER")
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
            GameTooltip:AddLine("The house finder offers a different set of neighbourhoods each time it is asked, and only lets you visit the ones it offered last. This one was in an earlier set.", 1, 1, 1, true)
            GameTooltip:AddLine("Scan this tab for a fresh set. Neighbourhoods missing from it for 3 days are dropped.", 0.6, 0.6, 0.6, true)
        else
            GameTooltip:SetText("No house known here")
            GameTooltip:AddLine("Public neighbourhoods can be visited through Blizzard's house finder, or through a friend who lives there.", 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    v:HookScript("OnLeave", GameTooltip_Hide)
    row.visit = v

    row:SetScript("OnEnter", function(self)
        if self.entry and self.entry.decorID then DecorTooltip(self) else RowTooltip(self) end
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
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
    frame = CreateFrame("Frame", "SquizzumablesNeighbourhoods", UIParent, "BackdropTemplate")
    frame:SetSize(W, H)
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); SavePoint() end)
    Backdrop(frame, C("bg"), C("border"))
    local u = UI()
    if u.point then
        frame:SetPoint(u.point[1], UIParent, u.point[2], u.point[3], u.point[4])
    else
        frame:SetPoint("CENTER")
    end
    frame:Hide()
    tinsert(UISpecialFrames, "SquizzumablesNeighbourhoods")

    local title = Text(frame, "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText("Neighbourhood Endeavours")
    title:SetTextColor(Accent())

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)

    -- Tabs
    frame.tabs = {}
    for i, t in ipairs(TABS) do
        local tab = CreateFrame("Button", nil, frame)
        tab:SetSize(80, 22)
        tab:SetPoint("TOPLEFT", 10 + (i - 1) * 84, -36)
        tab.key = t.key
        tab.text = Text(tab, "GameFontNormal", "CENTER")
        tab.text:SetPoint("CENTER")
        tab.text:SetText(t.label)
        tab.line = tab:CreateTexture(nil, "OVERLAY")
        tab.line:SetHeight(2)
        tab.line:SetPoint("BOTTOMLEFT")
        tab.line:SetPoint("BOTTOMRIGHT")
        tab.line:SetColorTexture(Accent())
        local hl = tab:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.06)
        tab:SetScript("OnClick", function()
            UI().tab = t.key
            offset = 0
            Draw()
            if t.key == "public" then frame.RefreshPublicTab() end
        end)
        frame.tabs[i] = tab
    end

    -- Scan buttons
    local scanAll = FlatButton(frame, "Scan All", 80, 22)
    scanAll:SetPoint("TOPRIGHT", -36, -36)
    scanAll:SetScript("OnClick", function() Hood.Scan("all") end)
    scanAll:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Scan All")
        GameTooltip:AddLine("Your houses, the house finder, every Battle.net friend and guild member, then every endeavour. A big friends list takes a minute or two.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    scanAll:SetScript("OnLeave", GameTooltip_Hide)
    local scanTab = FlatButton(frame, "Scan Tab", 80, 22)
    scanTab:SetPoint("RIGHT", scanAll, "LEFT", -6, 0)
    scanTab:SetScript("OnClick", function()
        for _, t in ipairs(TABS) do if t.key == UI().tab then Hood.Scan(t.scan) end end
    end)
    frame.stop = FlatButton(frame, "Stop", 50, 22)
    frame.stop:SetPoint("RIGHT", scanTab, "LEFT", -6, 0)
    frame.stop:SetScript("OnClick", function() Hood.Stop() end)

    -- Filters
    local box = ns.CreateSQEditBox(frame, 210, 20)
    box:SetPoint("TOPLEFT", 14, -68)
    local hint = Text(box, "GameFontDisableSmall")
    hint:SetPoint("LEFT", 6, 0)
    hint:SetText("Search names, endeavours or decor")
    box:HookScript("OnTextChanged", function(self)
        search = self:GetText() or ""
        hint:SetShown(search == "")
        offset = 0
        Draw()
    end)
    frame.searchBox = box
    -- Each checkbox writes whichever flag it means on the current tab (FILTERS).
    local function Filter(n)
        return function(v)
            local u2 = UI()
            local spec = FILTERS[IsDecorTab(u2) and "decor" or "people"][n]
            if not spec then return end
            u2[spec.flag] = v
            offset = 0
            Draw()
        end
    end
    frame.onlyActive = Check(frame, "Active endeavours only", Filter(1))
    frame.onlyActive:SetPoint("LEFT", box, "RIGHT", 16, 0)
    frame.onlyDecor = Check(frame, "Decor rewards only", Filter(2))
    -- Each box follows the previous one's label, so relabelling per tab reflows.
    frame.onlyDecor:SetPoint("LEFT", frame.onlyActive.text, "RIGHT", 16, 0)
    frame.onlyThird = Check(frame, "", Filter(3))
    frame.onlyThird:SetPoint("LEFT", frame.onlyDecor.text, "RIGHT", 16, 0)
    frame.sort = FlatButton(frame, "Sort", 150, 20)
    frame.sort:SetPoint("TOPRIGHT", -14, -68)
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

    -- Column headings
    local head = CreateFrame("Frame", nil, frame)
    head:SetPoint("TOPLEFT", 8, -98)
    head:SetPoint("TOPRIGHT", -8, -98)
    head:SetHeight(16)
    frame.heads = {}   -- relabelled per tab in Draw (HEADINGS)
    for key in pairs(HEADINGS.people) do
        local fs = Text(head, "GameFontDisableSmall")
        fs:SetPoint("LEFT", head, "LEFT", COLS[key][1], 0)
        fs:SetText(HEADINGS.people[key])
        frame.heads[key] = fs
    end

    frame.list = CreateFrame("Frame", nil, frame)
    frame.list:SetPoint("TOPLEFT", 8, -116)
    frame.list:SetPoint("TOPRIGHT", -8, -116)
    frame.list:SetHeight(ROWS * (ROW_H + 2))
    frame.list:EnableMouseWheel(true)
    frame.list:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - delta * 3
        Draw()
    end)
    for i = 1, ROWS do rows[i] = NewRow(i) end

    frame.empty = Text(frame.list, "GameFontDisable", "CENTER")
    frame.empty:SetPoint("CENTER")

    -- Footer
    frame.status = Text(frame, "GameFontHighlightSmall")
    frame.status:SetPoint("BOTTOMLEFT", 14, 12)
    frame.status:SetWidth(300)   -- keeps a long "waiting: ..." clear of the row count
    frame.count = Text(frame, "GameFontDisableSmall", "CENTER")
    frame.count:SetPoint("BOTTOM", 0, 12)
    frame.cooldown = Text(frame, "GameFontHighlightSmall", "RIGHT")
    frame.cooldown:SetPoint("BOTTOMRIGHT", -14, 12)
    frame.cooldown:SetWidth(150)
    -- Background scans (Housing/NeighbourhoodsExtras.lua).
    if Hood.SetAutoScan then
        local auto = Check(frame, "Scan every 30 min", function(v) Hood.SetAutoScan(v) end)
        auto:SetPoint("BOTTOMRIGHT", -290, 12)
        auto:SetChecked(Hood.AutoScanEnabled())
        auto:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Background scans")
            GameTooltip:AddLine("Scan All every 30 minutes, out of combat and outside instances, window open or not.", 1, 1, 1, true)
            local other = Hood.StandAsideFor and Hood.StandAsideFor()
            if other then
                GameTooltip:AddLine(other .. " is loaded, so background scans are paused: both read through the same shared view and would mix up each other's answers.", 1, 0.5, 0.3, true)
            end
            GameTooltip:Show()
        end)
        auto:SetScript("OnLeave", GameTooltip_Hide)
        frame.auto = auto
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

    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.5 then return end
        elapsed = 0
        Tick()
    end)
    frame:SetScript("OnShow", function()
        offset = 0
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
