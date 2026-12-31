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
}
local SORTS = {
    { key = "name",     label = "Name" },
    { key = "progress", label = "Progress" },
    { key = "ends",     label = "Ending soonest" },
    { key = "checked",  label = "Last read" },
}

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

local function Collect()
    wipe(list)
    local db = Hood.DB()
    if not db then return end
    local u = UI()
    local tab
    for _, t in ipairs(TABS) do if t.key == u.tab then tab = t end end
    tab = tab or TABS[1]
    if tab.key == "public" then
        for guid, hood in pairs(db.hoods) do
            if hood.public then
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
            and Matches(entry, needle) then
            out[#out + 1] = entry
        end
    end
    wipe(list)
    for i, entry in ipairs(out) do list[i] = entry end
    table.sort(list, SORTERS[u.sort] or SORTERS.name)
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
    GameTooltip:AddLine("Right-click: read again or find houses.", 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

local function RowMenu(row)
    local entry = row.entry
    if not (entry and MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(row, function(_, root)
        root:CreateTitle(entry.hoodName or "Neighbourhood")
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
    row.who:SetText(entry.who or "?")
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
    SetVisit(row, entry)
    row:Show()
end

local function Pages()
    return math.max(0, #list - ROWS)
end

local function Draw()
    if not (frame and frame:IsShown()) or InCombatLockdown() then return end
    Collect()
    offset = math.max(0, math.min(offset, Pages()))
    for i = 1, ROWS do
        local entry = list[offset + i]
        if entry then DrawRow(rows[i], entry) else rows[i].entry = nil; rows[i]:Hide() end
    end
    local u = UI()
    for _, tab in ipairs(frame.tabs) do
        local on = tab.key == u.tab
        if on then tab.text:SetTextColor(Accent()) else
            tab.text:SetTextColor(C("textDim")[1], C("textDim")[2], C("textDim")[3])
        end
        tab.line:SetShown(on)
    end
    frame.onlyActive:SetChecked(u.onlyActive)
    frame.onlyDecor:SetChecked(u.onlyDecor)
    for _, s in ipairs(SORTS) do
        if s.key == u.sort then frame.sort:SetText("Sort: " .. s.label) end
    end
    if #list == 0 then
        local db = Hood.DB()
        local anyone = db and next(db.hoods)
        frame.empty:SetText(Hood.Busy() and "Looking..." or anyone and "Nothing matches on this tab."
            or "Nothing known yet. Press Scan All.")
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
    row:RegisterForClicks("RightButtonUp")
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
        else
            GameTooltip:SetText("No house known here")
            GameTooltip:AddLine("Public neighbourhoods can be visited through Blizzard's house finder, or through a friend who lives there.", 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    v:HookScript("OnLeave", GameTooltip_Hide)
    row.visit = v

    row:SetScript("OnEnter", RowTooltip)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnClick", function(self, mouse) if mouse == "RightButton" then RowMenu(self) end end)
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
    frame.onlyActive = Check(frame, "Active endeavours only", function(v) UI().onlyActive = v; offset = 0; Draw() end)
    frame.onlyActive:SetPoint("LEFT", box, "RIGHT", 16, 0)
    frame.onlyDecor = Check(frame, "Decor rewards only", function(v) UI().onlyDecor = v; offset = 0; Draw() end)
    frame.onlyDecor:SetPoint("LEFT", frame.onlyActive, "RIGHT", 150, 0)
    frame.sort = FlatButton(frame, "Sort", 150, 20)
    frame.sort:SetPoint("TOPRIGHT", -14, -68)
    frame.sort:SetScript("OnClick", function()
        local u2 = UI()
        local idx = 1
        for i, s in ipairs(SORTS) do if s.key == u2.sort then idx = i end end
        u2.sort = SORTS[idx % #SORTS + 1].key
        Draw()
    end)

    -- Column headings
    local head = CreateFrame("Frame", nil, frame)
    head:SetPoint("TOPLEFT", 8, -98)
    head:SetPoint("TOPRIGHT", -8, -98)
    head:SetHeight(16)
    local function Heading(key, label)
        local fs = Text(head, "GameFontDisableSmall")
        fs:SetPoint("LEFT", head, "LEFT", COLS[key][1], 0)
        fs:SetText(label)
    end
    Heading("who", "Who")
    Heading("hood", "Neighbourhood")
    Heading("title", "Endeavour")
    Heading("bar", "Progress")
    Heading("left", "Time left")
    Heading("checked", "Read")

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
