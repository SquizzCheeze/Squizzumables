-- Housing/Neighbourhoods.lua
-- The neighbourhood directory ENGINE. Housing/NeighbourhoodsWindow.lua draws it.
-- Finds neighbourhoods (your own houses, Battle.net friends' and guild
-- members' houses, the public house finder) and reads each one's active
-- endeavour, keeping the answers account-wide in SquizzumablesDB.hood.
--
-- Nothing runs on its own: every scan starts from /sqhood or the window (which
-- also tops up stale endeavours when opened). Decor search and alerts are later phases.
--
-- Written from how the game's API behaves (Blizzard's own source, plus what
-- Vamoose's Neighbors shows is possible), never from that addon's code: it
-- is All Rights Reserved.
--
-- HOW IT WORKS, and the three rules that shape it:
--   * ONE VIEWING CONTEXT. The endeavour API answers for whichever
--     neighbourhood C_NeighborhoodInitiative.SetViewingNeighborhood last named,
--     and that one setting is shared with Blizzard's housing dashboard and the
--     objective tracker's endeavour tasks. So neighbourhoods are read ONE AT A
--     TIME, an answer is believed only if it names the neighbourhood asked for,
--     and the context is handed back (to the neighbourhood underfoot, else the
--     active one) when a pass ends.
--   * REPLIES NAME NO REQUESTER. VIEW_HOUSES_LIST_RECIEVED (Blizzard's
--     spelling) does not say whose houses it lists, so one person is asked at a
--     time and a reply is filed under whoever is outstanding. Blizzard's own
--     House List window listens to the same event while shown, so we pause
--     while it, the house finder or the dashboard is open.
--   * NEVER WHILE BUSY. No asking in combat or in an instance.

local addonName, ns = ...
local BH = ns.BH

local Hood = {}
ns.Hood = Hood

local PREFIX = "|cff33cc99Squizzumables:|r "
local function Say(fmt, ...) print(PREFIX .. string.format(fmt, ...)) end
-- Progress lines: printed for scans started from /sqhood (Hood.chatty), kept
-- out of chat when the window started them (it shows Hood.Status instead).
local function Note(fmt, ...) if Hood.chatty or Hood.verbose then Say(fmt, ...) end end

-- The window (and anything else) listens here; called whenever stored data or
-- the scan state changes. Coalesced to one call per frame.
local listeners, changePending = {}, false
function Hood.OnChange(fn) listeners[#listeners + 1] = fn end
local function Changed()
    if changePending then return end
    changePending = true
    C_Timer.After(0, function()
        changePending = false
        for _, fn in ipairs(listeners) do
            local ok, err = pcall(fn)
            if not ok then geterrorhandler()(err) end
        end
    end)
end

-- Timings (seconds).
local ASK_GAP = 0.4          -- between two requests to the server
local ANSWER_TIMEOUT = 6     -- give up on one reply and move on
local WAIT_POLL = 2          -- re-check a pause
local EMPTY_RETRY_AFTER = 3600

local function Available()
    return not BH.IS_FOREVER and C_Housing and C_NeighborhoodInitiative
        and C_NeighborhoodInitiative.SetViewingNeighborhood and true or false
end

-- ============================================================================
-- Storage: SquizzumablesDB.hood
--   people[key]   = { kind = "bnet"|"guild"|"me", label, checked, hoods = {guid=true} }
--   hoods[guid]   = { name, owner, public, houses = { [plotID] = {owner, houseName} } }
--   endeavours[guid] = { title, description, progress, required, pct, endsAt,
--                        initiativeID, cycleID, tasks = {...}, rewards = {...}, checked }
-- Keys: "bt:<BattleTag>" (an account ID does not survive a restart),
-- "g:<Name-Realm>", "me". House GUIDs die with the client, so they are kept
-- for this session only (sessionHouses), never saved.
-- ============================================================================

local function DB()
    if not SquizzumablesDB then return nil end
    local d = SquizzumablesDB.hood
    if type(d) ~= "table" then d = {}; SquizzumablesDB.hood = d end
    d.people = d.people or {}
    d.hoods = d.hoods or {}
    d.endeavours = d.endeavours or {}
    return d
end

local sessionHouses = {}   -- [neighborhoodGUID] = { {houseGUID, plotID, owner, houseName, person}, ... }

local function NoteHouses(personKey, houseInfos)
    local db = DB()
    if not db then return 0 end
    local person = db.people[personKey]
    local n = 0
    for _, h in ipairs(type(houseInfos) == "table" and houseInfos or {}) do
        local guid = h.neighborhoodGUID
        if type(guid) == "string" and guid ~= "" then
            n = n + 1
            local hood = db.hoods[guid] or { houses = {} }
            db.hoods[guid] = hood
            hood.name = h.neighborhoodName or hood.name
            hood.houses = hood.houses or {}
            if h.plotID then
                hood.houses[h.plotID] = { owner = h.ownerName, houseName = h.houseName }
            end
            if person then
                person.hoods = person.hoods or {}
                person.hoods[guid] = true
            end
            if h.houseGUID then
                local list = sessionHouses[guid] or {}
                sessionHouses[guid] = list
                local entry
                for _, old in ipairs(list) do
                    if old.houseGUID == h.houseGUID then entry = old end
                end
                if not entry then entry = {}; list[#list + 1] = entry end
                entry.houseGUID, entry.plotID = h.houseGUID, h.plotID
                entry.owner, entry.houseName, entry.person = h.ownerName, h.houseName, personKey
            end
        end
    end
    if person then person.checked = time() end
    Changed()
    return n
end

-- ============================================================================
-- Pauses
-- ============================================================================

local function Shown(name)
    local f = _G[name]
    return f and f.IsShown and f:IsShown()
end

local function PauseReason()
    if InCombatLockdown() then return "combat" end
    if BH.Gate and BH.Gate.Blocked and BH.Gate.Blocked() then return "addon restriction" end
    -- A neighbourhood and a house interior ARE instances (instanceType
    -- "neighborhood" / "interior"), and they are exactly where this gets used,
    -- so only real content pauses (seen 2026-12-31: a scan stuck on "instance").
    local inInstance, instanceType = IsInInstance()
    if inInstance and instanceType ~= "neighborhood" and instanceType ~= "interior" then return "instance" end
    if Shown("HousingDashboardFrame") then return "housing dashboard open" end
    if Shown("HouseListFrame") then return "Blizzard's house list open" end
    if Shown("HouseFinderFrame") then return "house finder open" end
    return nil
end

-- ============================================================================
-- People: who to ask
-- ============================================================================

local function BNetFriends()
    local out = {}
    local total = BNGetNumFriends() or 0
    for i = 1, total do
        local acct = C_BattleNet.GetFriendAccountInfo(i)
        local tag = acct and acct.battleTag
        if acct and acct.bnetAccountID and type(tag) == "string" and tag ~= "" then
            out[#out + 1] = { key = "bt:" .. tag, kind = "bnet", label = tag,
                              bnetID = acct.bnetAccountID }
            -- One Battle.net account can hold several WoW accounts, each with
            -- its own houses. Asked by bnetID alone, an ONLINE friend has
            -- been seen to answer for one of them only (user report
            -- 2026-12-31), so also ask the way Blizzard's View Houses does,
            -- with each logged-in retail character's GUID next to the bnetID.
            -- Replies add to the same person, never replace.
            local n = C_BattleNet.GetFriendNumGameAccounts and C_BattleNet.GetFriendNumGameAccounts(i) or 0
            for j = 1, n do
                local ga = C_BattleNet.GetFriendGameAccountInfo(i, j)
                if ga and ga.isOnline and ga.clientProgram == BNET_CLIENT_WOW
                    and ga.wowProjectID == WOW_PROJECT_MAINLINE and type(ga.playerGuid) == "string" then
                    out[#out + 1] = { key = "bt:" .. tag, kind = "bnet", label = tag,
                                      bnetID = acct.bnetAccountID, guid = ga.playerGuid }
                end
            end
        end
    end
    return out
end

local function GuildMembers()
    local out = {}
    if not IsInGuild() then return out end
    local me = UnitGUID("player")
    for i = 1, GetNumGuildMembers() or 0 do
        local name, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, guid = GetGuildRosterInfo(i)
        if type(name) == "string" and type(guid) == "string" and guid ~= me then
            out[#out + 1] = { key = "g:" .. name, kind = "guild", label = name, guid = guid }
        end
    end
    return out
end

-- ============================================================================
-- The houses walk: GetOthersOwnedHouses, one person at a time.
-- ============================================================================

local walk = { list = {}, i = 0, out = nil, timer = nil, found = 0, running = false, onDone = nil }

local function WalkNext()
    if not walk.running then return end
    local why = PauseReason()
    if why then
        C_Timer.After(WAIT_POLL, WalkNext)
        return
    end
    walk.i = walk.i + 1
    local who = walk.list[walk.i]
    if not who then
        walk.running = false
        walk.out = nil
        local cb = walk.onDone
        walk.onDone = nil
        Note("houses walk done: %d people asked, %d houses found.", #walk.list, walk.found)
        Changed()
        if cb then cb() end
        return
    end
    local db = DB()
    if db then
        local p = db.people[who.key] or {}
        db.people[who.key] = p
        p.kind, p.label = who.kind, who.label
    end
    walk.out = who
    if who.kind == "bnet" then
        C_Housing.GetOthersOwnedHouses(who.guid, who.bnetID, false)
    else
        C_Housing.GetOthersOwnedHouses(who.guid, nil, who.kind == "guild")
    end
    if walk.timer then walk.timer:Cancel() end
    walk.timer = C_Timer.NewTimer(ANSWER_TIMEOUT, function()
        if walk.out ~= who then return end
        walk.out = nil
        C_Timer.After(ASK_GAP, WalkNext)
    end)
end

local function OnHousesList(houseInfos)
    local who = walk.out
    if not who then return end   -- not ours (Blizzard's House List, most likely)
    walk.out = nil
    if walk.timer then walk.timer:Cancel() end
    local n = NoteHouses(who.key, houseInfos)
    walk.found = walk.found + n
    if Hood.verbose and n > 0 then Say("  %s: %d house(s)", who.label, n) end
    C_Timer.After(ASK_GAP, WalkNext)
end

function Hood.WalkPeople(list, onDone)
    if walk.running then Say("a houses walk is already running."); return end
    walk.list, walk.i, walk.found, walk.running, walk.onDone = list, 0, 0, true, onDone
    Note("asking %d people for their houses...", #list)
    Changed()
    WalkNext()
end

-- ============================================================================
-- Own houses and the public finder
-- ============================================================================

local ownPending = nil
function Hood.RefreshOwn(onDone)
    local db = DB()
    if db then db.people.me = db.people.me or { kind = "me", label = "You" } end
    ownPending = onDone or true
    C_Housing.GetPlayerOwnedHouses()
    C_Timer.After(ANSWER_TIMEOUT, function()
        if ownPending then
            local cb = ownPending
            ownPending = nil
            Note("your house list did not answer.")
            if type(cb) == "function" then cb() end
        end
    end)
end

local publicPending = nil
local PUBLIC_KEEP = 0   -- dropped from the moment a new set leaves them out (user request 2026-12-31)
function Hood.RefreshPublic(onDone)
    publicPending = onDone or true
    C_Housing.HouseFinderRequestNeighborhoods()
    C_Timer.After(ANSWER_TIMEOUT, function()
        if publicPending then
            local cb = publicPending
            publicPending = nil
            Note("the house finder did not answer.")
            if type(cb) == "function" then cb() end
        end
    end)
end

-- Also fed by the player browsing Blizzard's house finder (no request of
-- ours outstanding): the list is the same, so it is recorded either way.
local function OnFinderList(infos)
    if Hood.NoteFinderList then Hood.NoteFinderList(infos) end
    local cb = publicPending
    publicPending = nil
    local db = DB()
    local n = 0
    for _, info in ipairs(type(infos) == "table" and infos or {}) do
        local guid = info.neighborhoodGUID
        if db and type(guid) == "string" and guid ~= "" then
            n = n + 1
            local hood = db.hoods[guid] or { houses = {} }
            db.hoods[guid] = hood
            hood.name = info.neighborhoodName or hood.name
            hood.owner = info.ownerName or hood.owner
            hood.public = true
            hood.finderSeen = time()
        end
    end
    -- The finder hands out a DIFFERENT selection each time it is asked, and
    -- only the latest one can be visited. Public neighbourhoods nobody we
    -- know lives in, missing from it, are dropped.
    if db and n > 0 then
        local lived = {}
        for _, p in pairs(db.people) do
            for guid in pairs(p.hoods or {}) do lived[guid] = true end
        end
        local now = time()
        for guid, hood in pairs(db.hoods) do
            if hood.public and not lived[guid] and now - (hood.finderSeen or 0) > PUBLIC_KEEP then
                db.hoods[guid] = nil
                db.endeavours[guid] = nil
            end
        end
    end
    if cb then Note("house finder: %d neighbourhood(s).", n) end
    Changed()
    if type(cb) == "function" then cb() end
end

-- ============================================================================
-- The endeavour queue: one neighbourhood at a time through the shared
-- viewing context.
-- ============================================================================

local eq = { list = {}, fetching = nil, timer = nil, running = false, done = 0, empty = 0,
             retried = false, emptyThisPass = {}, onDone = nil }

local function Snapshot(info)
    local e = {
        title = info.title, description = info.description,
        progress = info.currentProgress, required = info.progressRequired,
        initiativeID = info.initiativeID, cycleID = info.currentCycleID,
        checked = time(), tasks = {}, rewards = {},
    }
    -- Your own contribution to this endeavour (0 where you have none).
    if type(info.playerTotalContribution) == "number" and info.playerTotalContribution > 0 then
        e.mine = info.playerTotalContribution
    end
    if type(info.currentProgress) == "number" and type(info.progressRequired) == "number"
        and info.progressRequired > 0 then
        e.pct = math.floor(info.currentProgress / info.progressRequired * 100 + 0.5)
    end
    -- duration is the seconds left (Blizzard's dashboard feeds it to SecondsToTime).
    if type(info.duration) == "number" and info.duration > 0 then
        e.endsAt = time() + info.duration
    end
    for _, t in ipairs(type(info.tasks) == "table" and info.tasks or {}) do
        e.tasks[#e.tasks + 1] = { id = t.ID, name = t.taskName, amount = t.progressContributionAmount }
    end
    for _, m in ipairs(type(info.milestones) == "table" and info.milestones or {}) do
        for _, r in ipairs(type(m.rewards) == "table" and m.rewards or {}) do
            e.rewards[#e.rewards + 1] = { milestone = m.milestoneOrderIndex,
                need = m.requiredContributionAmount, title = r.title,
                decorID = (r.decorID and r.decorID > 0) and r.decorID or nil,
                decorQuantity = r.decorQuantity, favor = r.favor }
        end
    end
    return e
end

-- Told about every endeavour as it is read (Housing/Decor.lua: wishlist alerts).
Hood.storedListeners = {}
function Hood.OnStored(fn) Hood.storedListeners[#Hood.storedListeners + 1] = fn end

local function Store(guid, info)
    local db = DB()
    if not db then return end
    local old = db.endeavours[guid]
    if info and type(info.title) == "string" and info.title ~= "" then
        db.endeavours[guid] = Snapshot(info)
        eq.emptyThisPass[guid] = nil
    else
        db.endeavours[guid] = { checked = time(), empty = true }
        eq.emptyThisPass[guid] = true
        eq.empty = eq.empty + 1
    end
    for _, fn in ipairs(Hood.storedListeners) do
        local ok, err = pcall(fn, guid, db.endeavours[guid], old)
        if not ok then geterrorhandler()(err) end
    end
    Changed()
end

local function HandBack()
    local back = C_Housing.GetCurrentNeighborhoodGUID and C_Housing.GetCurrentNeighborhoodGUID()
    if not back and C_NeighborhoodInitiative.GetActiveNeighborhood then
        back = C_NeighborhoodInitiative.GetActiveNeighborhood()
    end
    if back then
        C_NeighborhoodInitiative.SetViewingNeighborhood(back)
        C_NeighborhoodInitiative.RequestNeighborhoodInitiativeInfo()
    end
end

local function QueueNext()
    if not eq.running or eq.fetching then return end
    if PauseReason() then
        C_Timer.After(WAIT_POLL, QueueNext)
        return
    end
    local guid = table.remove(eq.list, 1)
    if not guid then
        -- One retry for the ones that answered empty: a cold neighbourhood
        -- often has nothing on the first ask.
        if not eq.retried and next(eq.emptyThisPass) then
            eq.retried = true
            for g in pairs(eq.emptyThisPass) do eq.list[#eq.list + 1] = g end
            eq.emptyThisPass = {}
            C_Timer.After(2, QueueNext)
            return
        end
        eq.running = false
        HandBack()
        local db = DB()
        local found = 0
        for _, e in pairs(db and db.endeavours or {}) do
            if not e.empty and e.checked and time() - e.checked < 600 then found = found + 1 end
        end
        Note("endeavours done: %d asked, %d with an endeavour.", eq.done, found)
        Changed()
        local cb = eq.onDone
        eq.onDone = nil
        if cb then cb() end
        return
    end
    eq.fetching = guid
    eq.done = eq.done + 1
    C_NeighborhoodInitiative.SetViewingNeighborhood(guid)
    C_NeighborhoodInitiative.RequestNeighborhoodInitiativeInfo()
    if eq.timer then eq.timer:Cancel() end
    eq.timer = C_Timer.NewTimer(ANSWER_TIMEOUT, function()
        if eq.fetching ~= guid then return end
        eq.fetching = nil
        Store(guid, nil)
        if Hood.verbose then Say("  %s: no answer", tostring(guid)) end
        C_Timer.After(ASK_GAP, QueueNext)
    end)
end

local function OnInitiativeUpdated()
    local guid = eq.fetching
    if not guid then return end
    -- Read now: the context moves on as soon as the queue does.
    local info = C_NeighborhoodInitiative.GetNeighborhoodInitiativeInfo()
    if not info or info.isLoaded == false then return end   -- a later update brings it
    if info.neighborhoodGUID ~= guid then return end         -- an answer for somebody else
    eq.fetching = nil
    if eq.timer then eq.timer:Cancel() end
    Store(guid, info)
    if Hood.verbose then
        local db = DB()
        local e = db and db.endeavours[guid]
        local name = db and db.hoods[guid] and db.hoods[guid].name or guid
        Say("  %s: %s", tostring(name), e and e.title and (e.title .. " " .. tostring(e.pct or "?") .. "%") or "none")
    end
    C_Timer.After(ASK_GAP, QueueNext)
end

-- force: ask even the ones checked recently. A TABLE of GUIDs reads exactly
-- those (the window's per-row refresh); while a pass runs they join its queue.
function Hood.ReadEndeavours(force, onDone)
    if type(force) == "table" and eq.running then
        for _, g in ipairs(force) do eq.list[#eq.list + 1] = g end
        eq.total = (eq.total or 0) + #force
        Changed()
        return
    end
    if eq.running then Note("an endeavour pass is already running."); return end
    local db = DB()
    if not db then return end
    local list, now = {}, time()
    if type(force) == "table" then
        for _, g in ipairs(force) do list[#list + 1] = g end
    else
        for guid in pairs(db.hoods) do
            local e = db.endeavours[guid]
            local stale = not e or not e.checked
                or (e.empty and now - e.checked > EMPTY_RETRY_AFTER)
                or (e.endsAt and now > e.endsAt)
                or (now - e.checked > 6 * 3600)
            if force or stale then list[#list + 1] = guid end
        end
        table.sort(list)
        -- Nothing stale: no pass at all, so the viewing context is left alone.
        if #list == 0 then
            Note("every endeavour is up to date.")
            if onDone then onDone() end
            return
        end
    end
    eq.total = #list
    eq.list, eq.done, eq.empty, eq.retried, eq.emptyThisPass = list, 0, 0, false, {}
    eq.running, eq.onDone = true, onDone
    Note("reading %d neighbourhood endeavour(s)...", #list)
    Changed()
    QueueNext()
end

function Hood.Stop()
    walk.running, walk.out = false, nil
    if walk.timer then walk.timer:Cancel() end
    local wasReading = eq.running
    eq.running, eq.list = false, {}
    if eq.timer then eq.timer:Cancel() end
    eq.fetching = nil
    if wasReading then HandBack() end
    Note("stopped.")
    Changed()
end

-- ============================================================================
-- For the window (Housing/NeighbourhoodsWindow.lua)
-- ============================================================================

Hood.DB = DB
Hood.Changed = Changed
Hood.Available = Available
Hood.PauseReason = PauseReason

function Hood.Busy() return walk.running or eq.running or false end

-- One line saying what is happening, or nil when idle.
function Hood.Status()
    local why = (walk.running or eq.running) and PauseReason()
    if walk.running then
        return string.format("Asking for houses: %d / %d%s", math.min(walk.i, #walk.list), #walk.list,
            why and (" (waiting: " .. why .. ")") or "")
    end
    if eq.running then
        local total = math.max(eq.total or 0, eq.done)
        return string.format("Reading endeavours: %d / %d%s", eq.done, total,
            why and (" (waiting: " .. why .. ")") or "")
    end
    return nil
end

-- which: "all" | "friends" | "guild" | "public" | "mine". chatty prints progress.
function Hood.Scan(which, chatty)
    if Hood.Busy() then Note("a scan is already running."); return end
    Hood.chatty = chatty and true or false
    local function Read() Hood.ReadEndeavours(which == "mine") end
    if which == "all" then
        if IsInGuild() then C_GuildInfo.GuildRoster() end
        Hood.RefreshOwn(function()
            Hood.RefreshPublic(function()
                local people = BNetFriends()
                for _, g in ipairs(GuildMembers()) do people[#people + 1] = g end
                Hood.WalkPeople(people, Read)
            end)
        end)
    elseif which == "friends" then
        Hood.WalkPeople(BNetFriends(), Read)
    elseif which == "guild" then
        if IsInGuild() then C_GuildInfo.GuildRoster() end
        Hood.WalkPeople(GuildMembers(), Read)
    elseif which == "public" then
        Hood.RefreshPublic(Read)
    elseif which == "mine" then
        Hood.RefreshOwn(Read)
    end
    Changed()
end

-- Re-ask one person for their houses (house GUIDs only live for a session,
-- so after a /reload a row has to do this before it can visit).
function Hood.FetchPerson(key, onDone)
    if key == "me" then Hood.RefreshOwn(onDone); return true end
    -- Every ask for this person (a Battle.net friend can be several: see BNetFriends).
    local asks = {}
    local pool = key:sub(1, 3) == "bt:" and BNetFriends() or GuildMembers()
    for _, p in ipairs(pool) do if p.key == key then asks[#asks + 1] = p end end
    if #asks == 0 then return false end
    if walk.running then
        for _, who in ipairs(asks) do walk.list[#walk.list + 1] = who end
    else
        Hood.chatty = false
        Hood.WalkPeople(asks, onDone)
    end
    return true
end

-- The house to visit for a row: the person's own house in that neighbourhood,
-- else any house there we know this session (any one gets you to the vendors).
function Hood.HouseFor(guid, personKey)
    local list = sessionHouses[guid]
    if not list then return nil end
    -- A person's row visits THEIR house or nothing (then the row offers Find).
    -- Falling back to any house there sent a friend's Visit to your own plot
    -- when you live in the same neighbourhood (user report 2026-12-31).
    if personKey then
        for _, h in ipairs(list) do
            if h.person == personKey then return h end
        end
        return nil
    end
    -- No person (public rows, decor): anyone's house there, yours last.
    for _, h in ipairs(list) do
        if h.person ~= "me" then return h end
    end
    return list[1]
end

-- C_Housing.GetVisitCooldownInfo: seconds left, or 0. Read defensively: a
-- cooldown field can be secret, and the call may return nothing.
function Hood.VisitCooldownLeft()
    if not C_Housing.GetVisitCooldownInfo then return 0 end
    local ok, left = pcall(function()
        local cd = C_Housing.GetVisitCooldownInfo()
        if not cd or not cd.isEnabled then return 0 end
        local start, dur = cd.startTime, cd.duration
        if not canaccessvalue(start) then return 0 end
        if not canaccessvalue(dur) then return 0 end
        if not start or start == 0 or not dur then return 0 end
        return math.max(0, start + dur - GetTime())
    end)
    return ok and left or 0
end

-- ----------------------------------------------------------------------------
-- Visiting a PUBLIC neighbourhood: the house finder's own "Visit", which
-- reserves a free plot to look at and ports you there
-- (C_Housing.HouseFinderRequestReservationAndPort; not restricted, unlike
-- VisitHouse). The steps, from Blizzard's finder:
--   1. the neighbourhood must be in the finder list the server sent LAST
--      (otherwise the reservation is refused), so refresh it when stale;
--   2. RequestHouseFinderNeighborhoodData -> HOUSE_FINDER_NEIGHBORHOOD_DATA_RECIEVED
--      lists the plots; a free one has ownerType None (0);
--   3. reserve it -> HOUSE_RESERVATION_RESPONSE_RECIEVED(result).
-- Only a GRANTED reservation costs the visit cooldown.
-- ----------------------------------------------------------------------------

local FINDER_FRESH = 60
local finderAt, finderSeen = nil, {}
local tour = nil   -- { guid, step = "list"|"plots"|"reserve", onResult, timer }

function Hood.NoteFinderList(infos)
    finderAt = GetTime()
    wipe(finderSeen)
    for _, info in ipairs(type(infos) == "table" and infos or {}) do
        if info.neighborhoodGUID then finderSeen[info.neighborhoodGUID] = true end
    end
end

local function TourDone(ok, text)
    local t = tour
    tour = nil
    if t and t.timer then t.timer:Cancel() end
    Say(text)
    if t and t.onResult then t.onResult(ok, text) end
    Changed()
end

local function TourTimeout(step)
    if tour and tour.timer then tour.timer:Cancel() end
    local t = tour
    t.timer = C_Timer.NewTimer(ANSWER_TIMEOUT, function()
        if tour == t and t.step == step then TourDone(false, "the house finder did not answer. Try again in a moment.") end
    end)
end

local function TourAskPlots()
    local db = DB()
    local hood = db and db.hoods[tour.guid]
    if not finderSeen[tour.guid] then
        TourDone(false, "that neighbourhood is no longer in the house finder's list, so it cannot be visited from here.")
        return
    end
    tour.step = "plots"
    TourTimeout("plots")
    C_Housing.RequestHouseFinderNeighborhoodData(tour.guid, hood and hood.name or "")
end

function Hood.TourBusy() return tour ~= nil end

-- Is this neighbourhood in the house finder's latest list (the only ones it
-- will let you visit)? nil when no list has come this session.
function Hood.InFinderList(guid)
    if not finderAt then return nil end
    return finderSeen[guid] and true or false
end

function Hood.TourPublic(guid, onResult)
    if tour then Say("already on the way somewhere."); return end
    local why = PauseReason()
    if why then Say("can't visit right now: %s.", why); return end
    if C_Housing.DoesFactionMatchNeighborhood and C_Housing.DoesFactionMatchNeighborhood(guid) == false then
        Say("that neighbourhood belongs to the other faction.")
        return
    end
    tour = { guid = guid, onResult = onResult }
    Changed()
    if finderAt and GetTime() - finderAt < FINDER_FRESH then
        TourAskPlots()
    else
        tour.step = "list"
        TourTimeout("list")
        publicPending = function() if tour and tour.step == "list" then TourAskPlots() end end
        C_Housing.HouseFinderRequestNeighborhoods()
    end
end

local function OnTourPlots(plots)
    if not (tour and tour.step == "plots") then return end
    local free
    for _, p in ipairs(type(plots) == "table" and plots or {}) do
        if p.plotID and (p.ownerType == nil or p.ownerType == 0) then free = p; break end
    end
    if not free then
        TourDone(false, "no free plot to visit there. Visit through someone who lives there instead.")
        return
    end
    tour.step = "reserve"
    TourTimeout("reserve")
    C_Housing.HouseFinderRequestReservationAndPort(tour.guid, free.plotID)
end

local function OnTourReserved(result)
    if not (tour and tour.step == "reserve") then return end
    if result == Enum.HousingResult.Success then
        TourDone(true, "on your way.")
    elseif result == Enum.HousingResult.BoundToStartingArea then
        TourDone(false, "you can't leave from here (" .. tostring(SPELL_FAILED_NOT_HERE) .. ").")
    else
        local name = tostring(result)
        for k, v in pairs(Enum.HousingResult) do if v == result then name = k end end
        TourDone(false, "the visit was refused (" .. name .. ").")
    end
end
Hood.OnTourPlots, Hood.OnTourReserved = OnTourPlots, OnTourReserved

-- Decor names for a reward, from the housing catalog (nil when unknown).
function Hood.DecorName(decorID)
    if not (decorID and C_HousingCatalog and C_HousingCatalog.GetCatalogEntryInfoByRecordID) then return nil end
    local ok, info = pcall(C_HousingCatalog.GetCatalogEntryInfoByRecordID, Enum.HousingCatalogEntryType.Decor, decorID)
    return ok and info and info.name or nil
end

-- ============================================================================
-- Reading the results (for /sqhood list now, the window later)
-- ============================================================================

local function Ago(t)
    if not t then return "never" end
    local s = time() - t
    if s < 3600 then return math.floor(s / 60) .. "m ago" end
    if s < 86400 then return math.floor(s / 3600) .. "h ago" end
    return math.floor(s / 86400) .. "d ago"
end

local function Left(t)
    if not t then return "" end
    local s = t - time()
    if s <= 0 then return ", ended" end
    return ", " .. SecondsToTime(s, true, false, 1) .. " left"
end

local function EndeavourText(guid)
    local db = DB()
    local e = db and db.endeavours[guid]
    if not e then return "|cff888888not read yet|r" end
    if e.empty then return "|cff888888no endeavour (" .. Ago(e.checked) .. ")|r" end
    return string.format("|cffffd100%s|r %s%%%s (%s)", e.title or "?", tostring(e.pct or "?"),
        Left(e.endsAt), Ago(e.checked))
end

function Hood.PrintList(filter)
    local db = DB()
    if not db then return end
    local shown = 0
    local keys = {}
    for key in pairs(db.people) do keys[#keys + 1] = key end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local p = db.people[key]
        if p.hoods and next(p.hoods) and (not filter or p.kind == filter) then
            for guid in pairs(p.hoods) do
                local hood = db.hoods[guid]
                Say("%s - %s: %s", tostring(p.label), tostring(hood and hood.name or "?"), EndeavourText(guid))
                shown = shown + 1
            end
        end
    end
    if filter == nil or filter == "public" then
        for guid, hood in pairs(db.hoods) do
            if hood.public then
                Say("[public] %s (%s): %s", tostring(hood.name), tostring(hood.owner or "?"), EndeavourText(guid))
                shown = shown + 1
            end
        end
    end
    if shown == 0 then Say("nothing yet. Try /sqhood scan.") end
end

function Hood.PrintRewards()
    local db = DB()
    if not db then return end
    local n = 0
    for guid, e in pairs(db.endeavours) do
        for _, r in ipairs(e.rewards or {}) do
            if r.decorID then
                local name = r.title
                local info = C_HousingCatalog and C_HousingCatalog.GetCatalogEntryInfoByRecordID
                    and C_HousingCatalog.GetCatalogEntryInfoByRecordID(Enum.HousingCatalogEntryType.Decor, r.decorID)
                if info and info.name then name = info.name end
                Say("%s: %s (decor %d, milestone %s)", tostring(db.hoods[guid] and db.hoods[guid].name or "?"),
                    tostring(name), r.decorID, tostring(r.milestone))
                n = n + 1
            end
        end
    end
    if n == 0 then Say("no decor rewards recorded yet.") end
end

-- Session-only: houses in a neighbourhood that can be visited right now.
function Hood.GetVisitableHouses(guid) return sessionHouses[guid] end

Hood.Ago = Ago
Hood.Left = Left

-- ============================================================================
-- /sqhood
-- ============================================================================

local function Help()
    Say("/sqhood - open or close the neighbourhood directory window")
    Say("/sqhood scan - your houses, friends, guild and the house finder, then every endeavour")
    Say("/sqhood friends | guild | public | mine - just that source (then read endeavours)")
    Say("/sqhood read [all] - re-read endeavours (all = even recently read ones)")
    Say("/sqhood list [bnet|guild|me|public] - what is known")
    Say("/sqhood rewards - decor that endeavours reward")
    Say("/sqhood here - the endeavour of the neighbourhood you stand in")
    Say("/sqhood visit <number> - shows a button that visits a house from /sqhood houses")
    Say("/sqhood houses - houses that can be visited this session")
    Say("/sqhood auto - background scans every 30 minutes on/off")
    Say("/sqhood catalog - state of the housing catalog read (and read it again)")
    Say("/sqhood verbose - toggle a line per answer")
    Say("/sqhood stop | wipe")
end

local visitList = {}

-- C_Housing.VisitHouse is protected: a plain addon call is silently ignored
-- (measured 2026-12-31). Blizzard's sanctioned route is the secure action
-- type "visithouse" (SecureTemplates.lua), run by a real click. Attributes
-- may only be written out of combat.
local visitButton
function Hood.VisitButton()
    if visitButton then return visitButton end
    local b = CreateFrame("Button", "SquizzumablesHoodVisitButton", UIParent,
        "SecureActionButtonTemplate, UIPanelButtonTemplate")
    b:SetSize(220, 28)
    b:SetPoint("TOP", UIParent, "TOP", 0, -120)
    b:SetFrameStrata("DIALOG")
    -- A secure MOUSE press runs its action on the RELEASE (SecureActionButton_OnClick:
    -- isSecureMousePress skips ActionButtonUseKeyDown). Hiding on the down half
    -- swallowed the release, so nothing ran: hide only after the up has fired.
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetAttribute("type", "visithouse")
    b:HookScript("OnClick", function(self, _, down)
        if not down and not InCombatLockdown() then self:Hide() end
    end)
    local close = CreateFrame("Button", nil, b, "UIPanelCloseButton")
    close:SetPoint("LEFT", b, "RIGHT", 0, 0)
    close:SetScript("OnClick", function() if not InCombatLockdown() then b:Hide() end end)
    b:Hide()
    visitButton = b
    return b
end

SLASH_SQUIZZHOOD1 = "/sqhood"
SlashCmdList.SQUIZZHOOD = function(msg)
    if not Available() then Say("housing is not available on this client."); return end
    local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    local why = PauseReason()
    local scanning = cmd == "scan" or cmd == "friends" or cmd == "guild" or cmd == "public"
        or cmd == "mine" or cmd == "read"
    if scanning and why then Say("waiting: %s. It will carry on by itself.", why) end

    if cmd == "" or cmd == "show" then
        if Hood.ToggleWindow then Hood.ToggleWindow() else Help() end
    elseif cmd == "help" then
        Help()
    elseif cmd == "scan" then
        Hood.Scan("all", true)
    elseif cmd == "friends" or cmd == "guild" or cmd == "public" or cmd == "mine" then
        Hood.Scan(cmd, true)
    elseif cmd == "read" then
        Hood.chatty = true
        Hood.ReadEndeavours(arg == "all")
    elseif cmd == "list" then
        Hood.PrintList(arg ~= "" and arg or nil)
    elseif cmd == "rewards" then
        Hood.PrintRewards()
    elseif cmd == "here" then
        local guid = C_Housing.GetCurrentNeighborhoodGUID and C_Housing.GetCurrentNeighborhoodGUID()
        if not guid then Say("you are not in a neighbourhood."); return end
        local info = C_NeighborhoodInitiative.GetNeighborhoodInitiativeInfo()
        Say("underfoot %s; viewing %s: %s %s/%s", guid, tostring(info and info.neighborhoodGUID),
            tostring(info and info.title), tostring(info and info.currentProgress), tostring(info and info.progressRequired))
    elseif cmd == "houses" then
        wipe(visitList)
        local db = DB()
        for guid, list in pairs(sessionHouses) do
            for _, h in ipairs(list) do
                visitList[#visitList + 1] = { guid = guid, h = h }
                Say("%d. %s - %s (%s)", #visitList, tostring(h.owner), tostring(db and db.hoods[guid] and db.hoods[guid].name),
                    tostring(h.houseName))
            end
        end
        if #visitList == 0 then Say("none this session. Run /sqhood friends first.") end
    elseif cmd == "visit" then
        local v = visitList[tonumber(arg) or 0]
        if not v then Say("pick a number from /sqhood houses."); return end
        if InCombatLockdown() then Say("not in combat."); return end
        local b = Hood.VisitButton()
        b:SetAttribute("house-neighborhood-guid", v.guid)
        b:SetAttribute("house-guid", v.h.houseGUID)
        b:SetAttribute("house-plot-id", tostring(v.h.plotID))
        b:SetText("Visit " .. tostring(v.h.owner))
        b:Show()
        Say("click the button at the top of the screen to visit %s.", tostring(v.h.owner))
    elseif cmd == "auto" then
        if not Hood.SetAutoScan then Say("not available."); return end
        Hood.SetAutoScan(not Hood.AutoScanEnabled())
        Say("background scans %s.", Hood.AutoScanEnabled() and "on (every 30 min)" or "off")
        local other = Hood.StandAsideFor and Hood.StandAsideFor()
        if other and Hood.AutoScanEnabled() then Say("paused while %s is loaded.", other) end
    elseif cmd == "catalog" then
        local D2 = Hood.Decor
        if not D2 then Say("decor module not loaded."); return end
        local state, cat = D2.CatalogState()
        local n, withVendor = 0, 0
        for _, c in pairs(cat or {}) do n = n + 1; if c.vendor then withVendor = withVendor + 1 end end
        Say("housing catalog: %s, %d decor, %d naming a vendor.", state, n, withVendor)
        if state ~= "loading" then D2.LoadCatalog(); Say("reading it again...") end
    elseif cmd == "verbose" then
        Hood.verbose = not Hood.verbose
        Say("verbose %s.", Hood.verbose and "on" or "off")
    elseif cmd == "stop" then
        Hood.Stop()
    elseif cmd == "wipe" then
        Hood.Stop()
        if SquizzumablesDB then SquizzumablesDB.hood = nil end
        wipe(sessionHouses)
        Say("all neighbourhood data forgotten.")
        Changed()
    else
        Help()
    end
end

-- ============================================================================
-- Events
-- ============================================================================

if not Available() then return end

local ev = CreateFrame("Frame")
ev:RegisterEvent("VIEW_HOUSES_LIST_RECIEVED")
ev:RegisterEvent("PLAYER_HOUSE_LIST_UPDATED")
ev:RegisterEvent("NEIGHBORHOOD_LIST_UPDATED")
ev:RegisterEvent("NEIGHBORHOOD_INITIATIVE_UPDATED")
ev:RegisterEvent("HOUSE_FINDER_NEIGHBORHOOD_DATA_RECIEVED")
ev:RegisterEvent("HOUSE_RESERVATION_RESPONSE_RECIEVED")
ev:SetScript("OnEvent", function(_, event, ...)
    if event == "VIEW_HOUSES_LIST_RECIEVED" then
        OnHousesList(...)
    elseif event == "PLAYER_HOUSE_LIST_UPDATED" then
        local houseInfos = ...
        local n = NoteHouses("me", houseInfos)
        if ownPending then
            local cb = ownPending
            ownPending = nil
            Note("your houses: %d.", n)
            if type(cb) == "function" then cb() end
        end
    elseif event == "NEIGHBORHOOD_LIST_UPDATED" then
        local _, infos = ...
        OnFinderList(infos)
    elseif event == "HOUSE_FINDER_NEIGHBORHOOD_DATA_RECIEVED" then
        Hood.OnTourPlots(...)
    elseif event == "HOUSE_RESERVATION_RESPONSE_RECIEVED" then
        Hood.OnTourReserved(...)
    elseif event == "NEIGHBORHOOD_INITIATIVE_UPDATED" then
        OnInitiativeUpdated()
    end
end)
