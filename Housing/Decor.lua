-- Housing/Decor.lua
-- Phase 3 of the neighbourhood directory: DECOR. Builds on Housing/Neighbourhoods.lua.
--
--   * The decor list: every decor an endeavour rewards, plus every decor a
--     neighbourhood vendor was seen selling, with how many you own (housing
--     catalog) and which neighbourhoods are running that endeavour NOW, so you
--     know where to go ("who can get me this").
--   * Vendors are LEARNED, not typed in: opening a merchant inside a
--     neighbourhood records its decor stock and links it to the endeavour that
--     neighbourhood is running. Generic vendors are always there: see
--     Decor.IsPermanent for how they are told apart (the player can correct it).
--   * A wishlist (account-wide): when a scan finds a neighbourhood running an
--     endeavour that gives a wished-for decor, one chat line per decor says
--     where, with a sound. Each (decor, neighbourhood, endeavour cycle) is
--     announced once.
--
-- Storage, all in SquizzumablesDB.hood:
--   vendors[npcID] = { name, seen, hoods = {guid=true}, initiatives = {id=true},
--                      items = { [itemID] = {decorID, name, cost} }, pendingHood }
--   initiatives[initiativeID] = title     (names for vendor links)
--   wishlist[decorID] = true
--   alerted["decorID:guid:cycle"] = time()

local addonName, ns = ...
local Hood = ns.Hood
if not (Hood and Hood.Available and Hood.Available()) then return end

local Decor = {}
Hood.Decor = Decor

local PREFIX = "|cff33cc99Squizzumables:|r "
local function Say(fmt, ...) print(PREFIX .. string.format(fmt, ...)) end

-- Endeavour vendors by name -> the endeavour they come with (English names).
-- From housing.wowdb.com/endeavors (all 14 endeavour pages, read 2026-12-31);
-- the endeavours with no vendor there (Community Pool, Relic Replication,
-- Riders of the Storm, Study Abroad) are simply absent. This overrides the
-- description guess in IsPermanent, and links a vendor (learned, or named on a
-- catalog entry) to its endeavour by TITLE once that endeavour has been read.
local KNOWN_VENDORS = {
    ["Hesta Forlath"]     = "Artistic Aid",
    ["Timicky"]           = "Candle Culture",
    ["Aeeshna"]           = "Consortium Consternation",
    ["Roshai Lightstep"]  = "Every Bakar Has Its Day",
    ["Brother Dovetail"]  = "Friend of the Grummles",
    ["Cursed Keepsake"]   = "Friend of the Grummles",
    ["Griftah"]           = "Knock-off Amani",
    ["Pascal-K1N6"]       = "Moderate Mechanization",
    ["Hordranin"]         = "Reaching Beyond the Possible",
    ["Harlowe Marl"]      = "Smell Sensation",
    ["Taifa"]             = "Vacation Season",
}
Decor.KNOWN_VENDORS = KNOWN_VENDORS

local PERMANENT_AFTER = 2    -- different endeavours a vendor was seen during
local ALERT_KEEP = 30 * 86400

local function D()
    local db = Hood.DB()
    if not db then return nil end
    db.vendors = db.vendors or {}
    db.initiatives = db.initiatives or {}
    db.wishlist = db.wishlist or {}
    db.alerted = db.alerted or {}
    return db
end

-- ============================================================================
-- The housing catalog
-- ============================================================================

local DECOR_TYPE = Enum.HousingCatalogEntryType and Enum.HousingCatalogEntryType.Decor

local function EntryByRecord(decorID)
    if not (decorID and DECOR_TYPE and C_HousingCatalog and C_HousingCatalog.GetCatalogEntryInfoByRecordID) then return nil end
    local ok, info = pcall(C_HousingCatalog.GetCatalogEntryInfoByRecordID, DECOR_TYPE, decorID)
    return ok and info or nil
end

local function DecorFromItem(itemID)
    if not (itemID and C_HousingCatalog and C_HousingCatalog.GetCatalogEntryInfoByItem) then return nil end
    local ok, info = pcall(C_HousingCatalog.GetCatalogEntryInfoByItem, itemID)
    if ok and info and info.recordID and (not DECOR_TYPE or info.entryType == DECOR_TYPE) then return info end
    return nil
end

-- stored + placed + not yet redeemed (see HousingCatalogEntryInfo's field docs).
function Decor.Owned(decorID)
    local info = EntryByRecord(decorID)
    if not info then return nil end
    return (info.totalNumStored or 0) + (info.totalNumPlaced or 0) + (info.remainingRedeemable or 0), info
end

function Decor.Name(decorID, fallback)
    local info = EntryByRecord(decorID)
    return info and info.name or fallback or ("Decor " .. tostring(decorID))
end

-- ============================================================================
-- Vendors: learned when you open one inside a neighbourhood
-- ============================================================================

local function NpcID(unit)
    local guid = UnitGUID(unit)
    if not guid or not canaccessvalue(guid) then return nil end
    local kind, _, _, _, _, id = strsplit("-", guid)
    if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
    return tonumber(id)
end

local function CostText(i)
    local parts = {}
    local info = C_MerchantFrame and C_MerchantFrame.GetItemInfo and C_MerchantFrame.GetItemInfo(i)
    if info and info.price and info.price > 0 then parts[#parts + 1] = GetMoneyString(info.price) end
    for j = 1, GetMerchantItemCostInfo(i) or 0 do
        local tex, value, link, currencyName = GetMerchantItemCostItem(i, j)
        local name = currencyName
        if not name and type(link) == "string" then name = link:match("|h%[(.-)%]|h") end
        if tex and value then
            parts[#parts + 1] = value .. " |T" .. tex .. ":0|t" .. (name and (" " .. name) or "")
        end
    end
    return table.concat(parts, " ")
end

-- Title + description per endeavour, lower-cased: what IsPermanent searches
-- for the vendor's name.
local function NoteInitiative(db, e)
    if not (e and e.initiativeID) then return end
    if e.title then db.initiatives[e.initiativeID] = e.title end
    db.initiativeText = db.initiativeText or {}
    if e.title or e.description then
        db.initiativeText[e.initiativeID] = ((e.title or "") .. " " .. (e.description or "")):lower()
    end
end

local function Link(db, v, e)
    v.initiatives[e.initiativeID] = true
    NoteInitiative(db, e)
end

local function LearnVendor()
    local here = C_Housing.GetCurrentNeighborhoodGUID and C_Housing.GetCurrentNeighborhoodGUID()
    if not here then return end
    local id = NpcID("npc")
    local db = D()
    if not (id and db) then return end
    local items, n = {}, 0
    for i = 1, GetMerchantNumItems() or 0 do
        local itemID = GetMerchantItemID(i)
        local entry = DecorFromItem(itemID)
        if entry then
            items[itemID] = { decorID = entry.recordID, name = entry.name, cost = CostText(i) }
            n = n + 1
        end
    end
    if n == 0 and not db.vendors[id] then return end   -- not a decor vendor
    local v = db.vendors[id] or { initiatives = {}, hoods = {}, items = {} }
    db.vendors[id] = v
    local name = UnitName("npc")
    if name and canaccessvalue(name) then v.name = name end
    v.seen = time()
    v.hoods[here] = true
    for itemID, it in pairs(items) do v.items[itemID] = it end
    local e = db.endeavours[here]
    if e and not e.empty and e.initiativeID and (not e.endsAt or e.endsAt > time()) then
        Link(db, v, e)
    else
        -- Not read (or stale): read it, and link when the answer is stored.
        v.pendingHood = here
        Hood.chatty = false
        Hood.ReadEndeavours({ here })
    end
    if Hood.verbose then Say("vendor %s: %d decor item(s) recorded.", tostring(v.name), n) end
    Hood.Changed()
end

-- Is this vendor always there, rather than visiting for one endeavour?
--   1. the player said so (right-click on a decor row): v.always true/false;
--   2. seen during PERMANENT_AFTER or more different endeavours: always;
--   3. an endeavour's own vendor is NAMED in its description ("Griftah and his
--      traveling troupe of traders..."), so a vendor whose name appears in none
--      of the endeavours it was seen during is a generic one: always.
--      (User report 2026-12-31: generic vendors read "only during Friend of
--      the Grummies" after one sighting.)
-- Unknown (no endeavour linked yet) counts as not always.
local function NameWords(name)
    local words = {}
    for w in tostring(name or ""):lower():gmatch("[%a']+") do
        if #w >= 4 then words[#words + 1] = w end
    end
    return words
end

function Decor.IsPermanent(v)
    if v.always ~= nil then return v.always end
    if v.name and KNOWN_VENDORS[v.name] then return false end
    local n, mentioned, known = 0, false, false
    local db = D()
    local texts = db and db.initiativeText or {}
    local words = NameWords(v.name)
    for id in pairs(v.initiatives or {}) do
        n = n + 1
        local text = texts[id]
        if text then
            known = true
            for _, w in ipairs(words) do
                if text:find(w, 1, true) then mentioned = true end
            end
        end
    end
    if n >= PERMANENT_AFTER then return true end
    if known and #words > 0 and not mentioned then return true end
    return false
end

-- The player's own answer, from the Decor tab's right-click menu (nil = guess).
function Decor.SetVendorAlways(npcID, value)
    local db = D()
    local v = db and db.vendors[npcID]
    if not v then return end
    v.always = value
    Hood.Changed()
end

-- ============================================================================
-- The whole housing catalog (C_HousingCatalog searcher), once per session
-- ============================================================================
-- Same set-up as Blizzard's dashboard catalog (Blizzard_HousingDashboardCatalog.lua):
-- a searcher with collected AND uncollected entries, base variants only, run
-- by hand. Results are variant IDs {recordID, entryType, variantIdentifier};
-- each decor's details are read in slices of CATALOG_SLICE per frame, since a
-- catalog of a few thousand entries would hitch read in one go. Kept for the
-- session only (names, owned counts and source text all come from the client).
--
-- Each decor's sourceText ("Vendor: Griftah", the catalog preview's text) is
-- split into "Label: value" lines. A VENDOR line whose name appears in an
-- endeavour's description links that decor to the endeavour without anyone
-- having opened the vendor (Decor.CatalogInitiatives).

local CATALOG_SLICE = 150
local catalog = nil            -- [decorID] = { name, owned, sourceText, lines, vendor }
local catalogState = "none"    -- none | loading | ready | failed
local searcher

local VENDOR_LABELS = { vendor = true }
if type(_G.BATTLE_PET_SOURCE_3) == "string" then VENDOR_LABELS[_G.BATTLE_PET_SOURCE_3:lower()] = true end

local function Plain(s)
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", "")
    s = s:gsub("|H.-|h(.-)|h", "%1"):gsub("|n", "\n")
    return s
end

-- Plain, but keeping |T icons: a cost reads "5000" and an icon, and without
-- the icon nobody can tell what it is paid in.
local function Display(s)
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|A.-|a", "")
    s = s:gsub("|H.-|h(.-)|h", "%1"):gsub("|n", "\n")
    return s
end

local function ParseSource(text)
    local lines, vendor = {}, nil
    if type(text) ~= "string" or text == "" then return lines, nil end
    for line in Display(text):gmatch("[^\n]+") do
        local label, value = line:match("^%s*([^:|]+):%s*(.-)%s*$")
        if label then
            lines[#lines + 1] = { label = label, value = value }
            local plain = Plain(value):match("^%s*(.-)%s*$")
            if not vendor and VENDOR_LABELS[label:lower()] and plain ~= "" then vendor = plain end
        else
            local t = line:match("^%s*(.-)%s*$")
            if t ~= "" then lines[#lines + 1] = { value = t } end
        end
    end
    return lines, vendor
end

local COST_LABELS = { cost = true }
if type(_G.COSTS_LABEL) == "string" then COST_LABELS[_G.COSTS_LABEL:gsub(":%s*$", ""):lower()] = true end

local function CacheEntry(info)
    local lines, vendor = ParseSource(info.sourceText)
    local cost
    for _, l in ipairs(lines) do
        if l.label and COST_LABELS[l.label:lower()] and l.value ~= "" then cost = l.value; break end
    end
    return { name = info.name,
        owned = (info.totalNumStored or 0) + (info.totalNumPlaced or 0) + (info.remainingRedeemable or 0),
        sourceText = info.sourceText, lines = lines, vendor = vendor, cost = cost }
end

-- A currency's name from its icon, for costs that carry only "5000" and the
-- icon (the catalog's source text). Built once, the first time it is needed.
-- Icons are shared now and then, so a currency you have seen wins.
local currencyByIcon
local function CurrencyByIcon()
    if currencyByIcon then return currencyByIcon end
    currencyByIcon = {}
    local seen = {}
    local get = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo
    if not get then return currencyByIcon end
    for id = 1, 5000 do
        local ok, info = pcall(get, id)
        if ok and type(info) == "table" and info.iconFileID and type(info.name) == "string" and info.name ~= "" then
            local icon = info.iconFileID
            local discovered = info.discovered or (info.quantity or 0) > 0
            if not currencyByIcon[icon] or (discovered and not seen[icon]) then
                currencyByIcon[icon] = info.name
                seen[icon] = discovered or nil
            end
        end
    end
    return currencyByIcon
end

-- Adds the currency's name after each icon in a cost that has none.
function Decor.NameCurrencies(s)
    if type(s) ~= "string" or not s:find("|T", 1, true) then return s end
    if s:find("|t%s*%a") then return s end   -- already named (learned at the vendor)
    local map = CurrencyByIcon()
    return (s:gsub("(|T([^:|]+)[^|]*|t)", function(esc, tex)
        local name = map[tonumber(tex) or tex]
        return name and (esc .. " " .. name) or esc
    end))
end

local function ReadResults()
    local ok, ids = pcall(searcher.GetCatalogSearchResults, searcher)
    if not ok or type(ids) ~= "table" then catalogState = "failed"; return end   -- no retry loop from Draw
    local fresh, i = {}, 0
    local function Slice()
        for _ = 1, CATALOG_SLICE do
            i = i + 1
            local id = ids[i]
            if not id then
                catalog = fresh
                catalogState = "ready"
                Hood.Changed()
                return
            end
            if id.recordID and (not DECOR_TYPE or id.entryType == DECOR_TYPE) and not fresh[id.recordID] then
                local info = EntryByRecord(id.recordID)
                if info then fresh[id.recordID] = CacheEntry(info) end
            end
        end
        C_Timer.After(0, Slice)
    end
    Slice()
end

function Decor.LoadCatalog()
    if catalogState == "loading" then return end
    if not (C_HousingCatalog and C_HousingCatalog.CreateCatalogSearcher) then return end
    catalogState = "loading"
    if not searcher then
        searcher = C_HousingCatalog.CreateCatalogSearcher()
        local function Try(method, ...)
            if searcher[method] then pcall(searcher[method], searcher, ...) end
        end
        Try("SetAutoUpdateOnParamChanges", false)
        Try("SetStoredOnly", false)
        Try("SetBaseVariantOnly", true)
        Try("SetCollected", true)
        Try("SetUncollected", true)
        searcher:SetResultsUpdatedCallback(function()
            if searcher.IsSearchInProgress and searcher:IsSearchInProgress() then return end
            ReadResults()
        end)
    end
    searcher:RunSearch()
    C_Timer.After(30, function()
        if catalogState == "loading" then catalogState = "failed"; Hood.Changed() end
    end)
    Hood.Changed()
end

function Decor.CatalogState() return catalogState, catalog end

-- Endeavours whose title or description names this decor's catalog vendor.
-- Memoised per vendor name; cleared when a new endeavour text arrives.
local linkMemo, linkMemoTexts = {}, 0
local function CatalogInitiatives(db, vendor)
    if not vendor then return nil end
    local texts = db.initiativeText or {}
    local n = 0
    for _ in pairs(texts) do n = n + 1 end
    if n ~= linkMemoTexts then wipe(linkMemo); linkMemoTexts = n end
    local hit = linkMemo[vendor]
    if hit == nil then
        hit = false
        -- A known endeavour vendor links by its endeavour's title, not by text.
        local known = KNOWN_VENDORS[vendor]
        if known then
            known = known:lower()
            for id, title in pairs(db.initiatives) do
                if type(title) == "string" and title:lower() == known then
                    hit = hit or {}
                    hit[id] = true
                end
            end
            linkMemo[vendor] = hit
            return hit or nil
        end
        local words = NameWords(vendor)
        if #words > 0 then
            for id, text in pairs(texts) do
                local all = true
                for _, w in ipairs(words) do
                    if not text:find(w, 1, true) then all = false; break end
                end
                if all then
                    hit = hit or {}
                    hit[id] = true
                end
            end
        end
        linkMemo[vendor] = hit
    end
    return hit or nil
end

-- A learned vendor of this name that is always there (so the catalog's vendor
-- line must not tie the decor to an endeavour).
local function LearnedPermanent(db, vendorName)
    for _, v in pairs(db.vendors) do
        if v.name == vendorName and Decor.IsPermanent(v) then return true end
    end
    return false
end

function Decor.CatalogInitiativesFor(decorID)
    local db = D()
    local c = catalog and catalog[decorID]
    if not (db and c and c.vendor) or LearnedPermanent(db, c.vendor) then return nil end
    return CatalogInitiatives(db, c.vendor), c.vendor
end

-- ============================================================================
-- The decor list
-- ============================================================================

-- Who to show for a neighbourhood: a Battle.net friend there, else a guild
-- member, else you, else the public owner.
local function PeopleIndex(db)
    local byGuid = {}
    local rank = { bnet = 1, guild = 2, me = 3 }
    for key, p in pairs(db.people) do
        for guid in pairs(p.hoods or {}) do
            local cur = byGuid[guid]
            if not cur or (rank[p.kind] or 9) < (rank[cur.kind] or 9) then
                byGuid[guid] = { key = key, kind = p.kind,
                    who = p.kind == "me" and "You" or (p.label and p.label:match("^(.-)#%d+$")) or p.label }
            end
        end
    end
    return byGuid
end

-- initiativeID -> { guid, ... } running it now.
local function RunningNow(db)
    local out, now = {}, time()
    for guid, e in pairs(db.endeavours) do
        if not e.empty and e.initiativeID and (not e.endsAt or e.endsAt > now) then
            local l = out[e.initiativeID] or {}
            out[e.initiativeID] = l
            l[#l + 1] = guid
        end
    end
    return out
end

-- Every decor we know a source for. Each entry:
--   { decorID, name, owned, wish, sources = {...}, initiatives = {id=true},
--     where = { {guid, who, key, hoodName, public, pct}, ... }, always = bool }
function Decor.List()
    local db = D()
    if not db then return {} end
    local byID = {}
    local function Get(decorID, name)
        local d = byID[decorID]
        if not d then
            d = { decorID = decorID, sources = {}, initiatives = {}, seenSource = {} }
            byID[decorID] = d
        end
        d.fallbackName = d.fallbackName or name
        return d
    end
    for _, e in pairs(db.endeavours) do
        if not e.empty and e.initiativeID then
            NoteInitiative(db, e)
            for _, r in ipairs(e.rewards or {}) do
                if r.decorID then
                    local d = Get(r.decorID, r.title)
                    local tag = "r" .. e.initiativeID .. ":" .. tostring(r.milestone)
                    if not d.seenSource[tag] then
                        d.seenSource[tag] = true
                        d.sources[#d.sources + 1] = { kind = "reward", initiativeID = e.initiativeID,
                            title = e.title, need = r.need, milestone = r.milestone }
                    end
                    d.initiatives[e.initiativeID] = true
                end
            end
        end
    end
    for npcID, v in pairs(db.vendors) do
        local always = Decor.IsPermanent(v)
        for _, it in pairs(v.items or {}) do
            if it.decorID then
                local d = Get(it.decorID, it.name)
                local tag = "v" .. npcID
                if not d.seenSource[tag] then
                    d.seenSource[tag] = true
                    d.sources[#d.sources + 1] = { kind = "vendor", npcID = npcID, vendor = v.name,
                        cost = it.cost, always = always, initiatives = v.initiatives,
                        during = v.name and KNOWN_VENDORS[v.name] }
                end
                if always then d.always = true end
                if not always then
                    for id in pairs(v.initiatives or {}) do d.initiatives[id] = true end
                    -- A known endeavour vendor: also every endeavour of that title.
                    local known = v.name and KNOWN_VENDORS[v.name]
                    if known then
                        d.knownEndeavour = known
                        for id in pairs(CatalogInitiatives(db, v.name) or {}) do d.initiatives[id] = true end
                    end
                end
            end
        end
    end
    -- The whole catalog: every decor, linked to an endeavour where its catalog
    -- vendor is named in one (CatalogInitiatives).
    if catalog then
        local permanent = {}
        for _, v in pairs(db.vendors) do
            if v.name and Decor.IsPermanent(v) then permanent[v.name] = true end
        end
        for decorID, c in pairs(catalog) do
            local d = Get(decorID, c.name)
            d.catalog = c
            local known = c.vendor and KNOWN_VENDORS[c.vendor]
            local ids = c.vendor and (known or not permanent[c.vendor]) and CatalogInitiatives(db, c.vendor)
            if ids or known then
                local merged = false
                for _, s in ipairs(d.sources) do
                    if s.kind == "vendor" and s.vendor == c.vendor then merged = true end
                end
                if not merged then
                    d.sources[#d.sources + 1] = { kind = "vendor", vendor = c.vendor, fromCatalog = true,
                        always = false, initiatives = ids or {}, during = known, cost = c.cost }
                end
                for id in pairs(ids or {}) do d.initiatives[id] = true end
                if known then d.knownEndeavour = known end
            end
        end
    end
    local people = PeopleIndex(db)
    local running = RunningNow(db)
    local out = {}
    for decorID, d in pairs(byID) do
        d.seenSource = nil
        if d.catalog then
            d.owned, d.name = d.catalog.owned, d.catalog.name or d.fallbackName
        else
            d.owned = Decor.Owned(decorID)
            d.name = Decor.Name(decorID, d.fallbackName)
        end
        d.fromEndeavour = next(d.initiatives) ~= nil or d.knownEndeavour ~= nil
        d.wish = db.wishlist[decorID] and true or false
        d.where = {}
        local seen = {}
        for id in pairs(d.initiatives) do
            for _, guid in ipairs(running[id] or {}) do
                if not seen[guid] then
                    seen[guid] = true
                    local p = people[guid]
                    local hood = db.hoods[guid]
                    local e = db.endeavours[guid]
                    d.where[#d.where + 1] = { guid = guid, key = p and p.key, kind = p and p.kind,
                        who = p and p.who or (hood and hood.owner) or "-", hoodName = hood and hood.name,
                        public = not p and hood and hood.public or nil, pct = e and e.pct, title = e and e.title }
                end
            end
        end
        -- Friends first, then guild, you, public.
        local rank = { bnet = 1, guild = 2, me = 3 }
        table.sort(d.where, function(a, b)
            local ra, rb = rank[a.kind] or 9, rank[b.kind] or 9
            if ra ~= rb then return ra < rb end
            return (a.who or "") < (b.who or "")
        end)
        out[#out + 1] = d
    end
    return out
end

function Decor.InitiativeTitle(id)
    local db = D()
    return db and db.initiatives[id] or ("endeavour " .. tostring(id))
end

-- ============================================================================
-- Wishlist and alerts
-- ============================================================================

function Decor.IsWished(decorID)
    local db = D()
    return db and db.wishlist[decorID] and true or false
end

function Decor.ToggleWish(decorID)
    local db = D()
    if not db then return end
    if db.wishlist[decorID] then
        db.wishlist[decorID] = nil
        Say("%s removed from your wishlist.", Decor.Name(decorID))
    else
        db.wishlist[decorID] = true
        local d
        for _, x in ipairs(Decor.List()) do if x.decorID == decorID then d = x end end
        local n = d and #d.where or 0
        Say("%s added to your wishlist%s", Decor.Name(decorID),
            n > 0 and string.format(": available now in %d neighbourhood(s).", n)
            or ". You'll hear when a scan finds it.")
    end
    Hood.Changed()
end

-- Does endeavour e give this decor (as a reward, or through a vendor seen
-- during it)?
local function Gives(db, e, decorID)
    for _, r in ipairs(e.rewards or {}) do
        if r.decorID == decorID then return "reward" end
    end
    for _, v in pairs(db.vendors) do
        if v.initiatives and v.initiatives[e.initiativeID] and not Decor.IsPermanent(v) then
            for _, it in pairs(v.items or {}) do
                if it.decorID == decorID then return "vendor", v end
            end
        end
    end
    -- Not opened, but the catalog names a vendor this endeavour mentions.
    local ids, vendorName = Decor.CatalogInitiativesFor(decorID)
    if ids and ids[e.initiativeID] then return "vendor", { name = vendorName } end
    return nil
end

local pending = {}      -- [decorID] = { {guid, how, vendor}, ... }
local flushTimer

local function Flush()
    flushTimer = nil
    local db = D()
    if not db then return end
    local people = PeopleIndex(db)
    local any = false
    for decorID, list in pairs(pending) do
        any = true
        local names = {}
        for i, a in ipairs(list) do
            if i > 4 then names[#names + 1] = string.format("and %d more", #list - 4); break end
            local p = people[a.guid]
            local hood = db.hoods[a.guid]
            names[#names + 1] = string.format("%s (%s)", hood and hood.name or "?", p and p.who or "public")
        end
        local first = list[1]
        local how = first.how == "vendor" and ("sold by " .. tostring(first.vendor and first.vendor.name or "a vendor"))
            or "an endeavour reward"
        Say("|cffffd100wishlist:|r %s is %s in %s. Open /sqhood, Decor tab.", Decor.Name(decorID), how,
            table.concat(names, ", "))
    end
    wipe(pending)
    if any then PlaySound(SOUNDKIT.TELL_MESSAGE) end
end

Hood.OnStored(function(guid, e)
    local db = D()
    if not (db and e) or e.empty or not e.initiativeID then return end
    NoteInitiative(db, e)
    -- Link vendors that were waiting for this neighbourhood's endeavour.
    for _, v in pairs(db.vendors) do
        if v.pendingHood == guid then
            v.pendingHood = nil
            Link(db, v, e)
        end
    end
    if e.endsAt and e.endsAt <= time() then return end
    for decorID in pairs(db.wishlist) do
        local how, v = Gives(db, e, decorID)
        if how then
            local key = decorID .. ":" .. guid .. ":" .. tostring(e.cycleID or e.initiativeID)
            if not db.alerted[key] then
                db.alerted[key] = time()
                local l = pending[decorID] or {}
                pending[decorID] = l
                l[#l + 1] = { guid = guid, how = how, vendor = v }
                if flushTimer then flushTimer:Cancel() end
                flushTimer = C_Timer.NewTimer(2, Flush)
            end
        end
    end
end)

-- ============================================================================
-- Events
-- ============================================================================

local learnTimer
local function LearnSoon()
    if learnTimer then learnTimer:Cancel() end
    learnTimer = C_Timer.NewTimer(0.5, function() learnTimer = nil; LearnVendor() end)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("MERCHANT_SHOW")
ev:RegisterEvent("MERCHANT_UPDATE")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("HOUSING_STORAGE_UPDATED")
local storageTimer
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        local db = D()
        if not db then return end
        local now = time()
        for k, t in pairs(db.alerted) do
            if now - t > ALERT_KEEP then db.alerted[k] = nil end
        end
        -- Wishlist alerts can come from catalog links, so have the catalog
        -- ready before a scan can run (after login settles).
        if next(db.wishlist) then C_Timer.After(15, Decor.LoadCatalog) end
        return
    elseif event == "HOUSING_STORAGE_UPDATED" then
        -- Owned counts changed (bought, placed, destroyed): re-read, debounced.
        if catalogState ~= "ready" then return end
        if storageTimer then storageTimer:Cancel() end
        storageTimer = C_Timer.NewTimer(2, function() storageTimer = nil; Decor.LoadCatalog() end)
        return
    end
    LearnSoon()
end)
