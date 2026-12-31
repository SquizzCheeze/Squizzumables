-- Housing/NeighbourhoodsExtras.lua
-- Phase 4 of the neighbourhood directory: the parts around the window.
--   * favourites (people or public neighbourhoods), sorted first in the window
--   * a chat line when a favourite starts a new endeavour
--   * your own endeavour and contribution (Hood.MyEndeavour)
--   * a chat-pasteable line for a row (Hood.ChatLine / Hood.LinkInChat)
--   * the endeavour on Blizzard's Battle.net friend tooltip
--   * a "Neighbourhoods" datatext
--   * optional background scans, which stand aside while Vamoose's
--     Neighbors / Endeavors are loaded (they use the same shared viewing
--     context, and two readers in it would read each other's answers)
--
-- Storage (SquizzumablesDB.hood):
--   favourites[id] = true      id = a person key ("bt:Tag#1234", "g:Name-Realm")
--                              or "hood:<neighborhoodGUID>" for a public one
--   ui.autoScan = true         background scans on
--   lastAutoScan = time()

local addonName, ns = ...
local Hood = ns.Hood
if not (Hood and Hood.Available and Hood.Available()) then return end

local PREFIX = "|cff33cc99Squizzumables:|r "
local function Say(fmt, ...) print(PREFIX .. string.format(fmt, ...)) end

local AUTO_EVERY = 30 * 60      -- seconds between background scans
local AUTO_FIRST = 120          -- not before this long after login

local function DB()
    local db = Hood.DB()
    if not db then return nil end
    db.favourites = db.favourites or {}
    db.ui = db.ui or {}
    return db
end

local function Pct(e)
    if not e then return "?" end
    if type(e.progress) == "number" and type(e.required) == "number" and e.required > 0 then
        return string.format("%.2f%%", e.progress / e.required * 100)
    end
    return tostring(e.pct or "?") .. "%"
end

local function LeftText(e)
    if not (e and e.endsAt) then return nil end
    local s = e.endsAt - time()
    if s <= 0 then return "ended" end
    return SecondsToTime(s, true, false, 1) .. " left"
end

local function ShortTag(label)
    if type(label) ~= "string" then return "?" end
    return label:match("^(.-)#%d+$") or label
end

-- ============================================================================
-- Favourites
-- ============================================================================

-- The favourite id of a window row: its person, or the neighbourhood itself.
function Hood.FavouriteID(entry)
    if not entry then return nil end
    if entry.key then return entry.key end
    if entry.guid then return "hood:" .. entry.guid end
    return nil
end

function Hood.IsFavourite(id)
    local db = DB()
    return id and db and db.favourites[id] and true or false
end

function Hood.ToggleFavourite(id)
    local db = DB()
    if not (id and db) then return end
    db.favourites[id] = (not db.favourites[id]) and true or nil
    Hood.Changed()
end

-- Who a neighbourhood belongs to, for messages: a favourite person living
-- there, or the neighbourhood itself when it is a favourite.
local function FavouriteAt(db, guid)
    for id in pairs(db.favourites) do
        if id == "hood:" .. guid then
            local hood = db.hoods[guid]
            return (hood and hood.name) or "a favourite neighbourhood"
        end
        local p = db.people[id]
        if p and p.hoods and p.hoods[guid] then
            return p.kind == "me" and "Your neighbourhood" or ShortTag(p.label)
        end
    end
    return nil
end

-- A favourite started a new endeavour: say so once, when it is read.
Hood.OnStored(function(guid, e, old)
    local db = DB()
    if not (db and e and not e.empty and e.title) then return end
    -- The first read of a neighbourhood is not news.
    if not old then return end
    local same = not old.empty and old.initiativeID == e.initiativeID and old.cycleID == e.cycleID
    if same then return end
    local who = FavouriteAt(db, guid)
    if not who then return end
    local hood = db.hoods[guid]
    Say("%s%s started |cffffd200%s|r (%s).", who,
        (hood and hood.name and who ~= hood.name) and (" (" .. hood.name .. ")") or "",
        e.title, LeftText(e) or "time unknown")
end)

-- ============================================================================
-- Your own endeavour
-- ============================================================================

-- The endeavour of your ACTIVE neighbourhood (the one you contribute to).
function Hood.MyEndeavour()
    local db = DB()
    if not db then return nil end
    local guid = C_NeighborhoodInitiative.GetActiveNeighborhood and C_NeighborhoodInitiative.GetActiveNeighborhood()
    if not guid then return nil end
    return db.endeavours[guid], guid, db.hoods[guid]
end

-- ============================================================================
-- Chat lines
-- ============================================================================

function Hood.ChatLine(entry)
    if not entry then return nil end
    if entry.decorID then
        local w = entry.where and entry.where[1]
        if w then
            return string.format("%s: at %s's neighbourhood%s during %s", entry.name or "Decor",
                w.who or "?", w.hoodName and (" (" .. w.hoodName .. ")") or "", w.title or "an endeavour")
        end
        return entry.name
    end
    local e = entry.e
    local where = (entry.who and entry.who ~= "-" and (entry.who .. "'s neighbourhood") or "Neighbourhood")
        .. (entry.hoodName and (" " .. entry.hoodName) or "")
    if not e or e.empty or not e.title then return where .. ": no endeavour running" end
    local left = LeftText(e)
    return string.format("%s: %s %s%s", where, e.title, Pct(e), left and (", " .. left) or "")
end

function Hood.LinkInChat(entry)
    local text = Hood.ChatLine(entry)
    if not text then return end
    -- Plain text, no |H link: an addon link would need its own handler on
    -- every reader's side, and most readers do not run this addon.
    text = text:gsub("|", "")
    if not ChatFrameUtil.InsertLink(text) then ChatFrameUtil.OpenChat(text) end
end

-- ============================================================================
-- Battle.net friend tooltip
-- ============================================================================
-- FriendsListButtonMixin:OnEnter fills FriendsTooltip then calls :Show() on
-- it, every time (also on a list refresh while hovering, which does not fire
-- OnShow). A post-hook on that instance's Show adds our own small panel
-- beneath it; Blizzard's tooltip itself is never resized or written to.

local panel
local function PanelLines(button)
    local db = DB()
    if not (db and button and button.buttonType == FRIENDS_BUTTON_TYPE_BNET and button.id) then return nil end
    local acct = C_BattleNet.GetFriendAccountInfo(button.id)
    local tag = acct and acct.battleTag
    local p = type(tag) == "string" and db.people["bt:" .. tag]
    if not (p and p.hoods and next(p.hoods)) then return nil end
    local out = {}
    for guid in pairs(p.hoods) do
        local hood = db.hoods[guid]
        local e = db.endeavours[guid]
        local name = hood and hood.name or "Neighbourhood"
        if not e then
            out[#out + 1] = { name, "not read yet", true }
        elseif e.empty or not e.title then
            out[#out + 1] = { name, "no endeavour", true }
        else
            local left = LeftText(e)
            out[#out + 1] = { name, string.format("%s  %s%s", e.title, Pct(e), left and ("  " .. left) or "") }
        end
    end
    table.sort(out, function(a, b) return a[1] < b[1] end)
    return out, Hood.IsFavourite("bt:" .. tag)
end

local function ShowPanel(tooltip)
    local lines, fav = PanelLines(tooltip.button)
    if not lines then
        if panel then panel:Hide() end
        return
    end
    if not panel then
        panel = CreateFrame("Frame", nil, tooltip, "BackdropTemplate")
        panel:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        panel:SetBackdropColor(0.05, 0.05, 0.07, 0.92)
        panel:SetBackdropBorderColor(0.3, 0.3, 0.35, 1)
        panel.head = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        panel.head:SetPoint("TOPLEFT", 8, -6)
        panel.lines = {}
        -- Other addons hang their own lines under the friend tooltip too:
        -- Raider.IO shows GameTooltip owned by FriendsTooltip, beneath it,
        -- and its hook may run before or after ours. So the panel re-checks
        -- every frame while shown and sits below whatever is there.
        panel:SetScript("OnUpdate", function(self)
            local below = tooltip
            if GameTooltip:IsShown() and GameTooltip:GetOwner() == tooltip then below = GameTooltip end
            if self.below ~= below then
                self.below = below
                self:ClearAllPoints()
                self:SetPoint("TOPLEFT", below, "BOTTOMLEFT", 0, -2)
            end
        end)
    end
    panel.below = nil   -- re-anchored on the next frame
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", tooltip, "BOTTOMLEFT", 0, -2)
    panel.head:SetText(fav and "|A:auctionhouse-icon-favorite:12:12|a Neighbourhood endeavours" or "Neighbourhood endeavours")
    local width = panel.head:GetStringWidth()
    local y = -6 - 14
    for i, l in ipairs(lines) do
        local fs = panel.lines[i]
        if not fs then
            fs = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetJustifyH("LEFT")
            panel.lines[i] = fs
        end
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", 8, y)
        fs:SetText((l[3] and "|cff888888" or "") .. l[1] .. ": " .. l[2] .. (l[3] and "|r" or ""))
        fs:Show()
        width = math.max(width, fs:GetStringWidth())
        y = y - 13
    end
    for i = #lines + 1, #panel.lines do panel.lines[i]:Hide() end
    panel:SetSize(math.max(tooltip:GetWidth(), width + 16), -y + 6)
    panel:Show()
end

local function HookFriendsTooltip()
    local tt = _G.FriendsTooltip
    if not tt or tt.sqHooked then return end
    tt.sqHooked = true
    hooksecurefunc(tt, "Show", ShowPanel)
end

-- ============================================================================
-- Background scans
-- ============================================================================

local function VamooseLoaded()
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded
    if not loaded then return nil end
    if loaded("VamoosesNeighbors") then return "Vamoose's Neighbors" end
    if loaded("VamoosesEndeavors") then return "Vamoose's Endeavors" end
    return nil
end
Hood.StandAsideFor = VamooseLoaded

function Hood.AutoScanEnabled()
    local db = DB()
    return db and db.ui.autoScan and true or false
end

function Hood.SetAutoScan(on)
    local db = DB()
    if not db then return end
    db.ui.autoScan = on and true or nil
    Hood.Changed()
end

local loginAt = 0
local function AutoTick()
    local db = DB()
    if not (db and db.ui.autoScan) then return end
    if GetTime() - loginAt < AUTO_FIRST then return end
    if VamooseLoaded() then return end
    if Hood.Busy() or (Hood.TourBusy and Hood.TourBusy()) or Hood.PauseReason() then return end
    if time() - (db.lastAutoScan or 0) < AUTO_EVERY then return end
    db.lastAutoScan = time()
    Hood.Scan("all", false)
end

-- ============================================================================
-- Datatext
-- ============================================================================

local DT = ns.DataTexts
if DT and DT.Register then
    local function Text()
        local e = Hood.MyEndeavour()
        if e and not e.empty and e.title then
            return DT.Format("Endeavour", Pct(e))
        end
        return DT.Format("Endeavour", "-")
    end

    local function OnEnter(_, tt)
        local db = DB()
        local e, _, hood = Hood.MyEndeavour()
        tt:AddLine("Neighbourhood Endeavours", 1, 1, 1)
        if e and not e.empty and e.title then
            tt:AddLine(" ")
            tt:AddLine(e.title .. (hood and hood.name and ("  |cff999999" .. hood.name .. "|r") or ""), 1, 0.82, 0)
            tt:AddDoubleLine("Progress", Pct(e), 1, 1, 1, 1, 1, 1)
            if e.mine then tt:AddDoubleLine("Your contribution", tostring(e.mine), 1, 1, 1, 0.4, 0.9, 0.4) end
            local left = LeftText(e)
            if left then tt:AddDoubleLine("Ends", left, 1, 1, 1, 1, 1, 1) end
            tt:AddLine("Read " .. Hood.Ago(e.checked) .. ".", 0.6, 0.6, 0.6)
        else
            tt:AddLine("Your endeavour has not been read yet.", 0.6, 0.6, 0.6)
        end
        if db then
            local favs = {}
            for id in pairs(db.favourites) do
                local guids = {}
                if id:sub(1, 5) == "hood:" then
                    guids[id:sub(6)] = true
                elseif db.people[id] and db.people[id].kind ~= "me" then
                    guids = db.people[id].hoods or {}
                end
                for guid in pairs(guids) do
                    local fe = db.endeavours[guid]
                    local who = id:sub(1, 5) == "hood:" and (db.hoods[guid] and db.hoods[guid].name or "?")
                        or ShortTag(db.people[id].label)
                    favs[#favs + 1] = { who, (fe and not fe.empty and fe.title) and (fe.title .. "  " .. Pct(fe)) or "-" }
                end
            end
            if #favs > 0 then
                table.sort(favs, function(a, b) return a[1] < b[1] end)
                tt:AddLine(" ")
                tt:AddLine("Favourites", 1, 0.82, 0)
                for _, f in ipairs(favs) do tt:AddDoubleLine(f[1], f[2], 0.9, 0.9, 0.9, 1, 1, 1) end
            end
            local running = 0
            for _, en in pairs(db.endeavours) do
                if not en.empty and en.title and (not en.endsAt or en.endsAt > time()) then running = running + 1 end
            end
            tt:AddLine(" ")
            tt:AddLine(string.format("%d neighbourhood(s) known to be running an endeavour.", running), 0.6, 0.6, 0.6)
        end
        tt:AddLine("Click: open the window.  Right-click: scan all.", 0.5, 0.5, 0.5)
    end

    DT.Register("Neighbourhood Endeavours", {
        label = "Neighbourhood Endeavours",
        events = { "PLAYER_ENTERING_WORLD", "NEIGHBORHOOD_INITIATIVE_UPDATED" },
        text = Text,
        onEnter = OnEnter,
        onClick = function(_, button)
            if button == "RightButton" then
                if Hood.Busy() then Say("a scan is already running.") else Hood.Scan("all", false) end
            else
                Hood.ToggleWindow()
            end
        end,
    })
    Hood.OnChange(function() if DT.Refresh then DT.Refresh("Neighbourhood Endeavours") end end)
end

-- ============================================================================
-- Events
-- ============================================================================

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(_, event, name)
    if event == "PLAYER_LOGIN" then
        loginAt = GetTime()
        HookFriendsTooltip()
        C_Timer.NewTicker(60, AutoTick)
    elseif name == "Blizzard_FriendsFrame" then
        HookFriendsTooltip()
    end
end)
