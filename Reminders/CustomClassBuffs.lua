-- Reminders/CustomClassBuffs.lua
-- WoW Forever: class buffs the player adds themselves by spell ID, listed under
-- the built-in ones on the Class Buffs page.
--
-- Stored per profile and per class in customItems.classBuffs[CLASS] as
-- { ids = { <spell cast>, <other IDs that count as having it>... }, who = ... },
-- beside the custom consumables, so profile copies and exports carry them. An
-- import can hold anything, so entries are only ever read through Entries().
--
-- Forever has one ID per rank, and the player types whichever one they found:
--   * the button casts by name (CreateButton), so the highest rank known
--   * known means the spellbook holds any rank, looked up by name
--   * having the buff is matched by ID and then by name, so any rank counts
-- A group version with its own name (Prayer of Spirit) is what the extra IDs
-- are for.

local addonName, ns = ...
local BH = ns.BH

local CCB = {}
BH.CustomClassBuffs = CCB

CCB.WHO = { "self", "group", "tanks" }
CCB.WHO_LABELS = { self = "Me", group = "Group", tanks = "Tanks" }

local function PlayerClass()
    local _, class = UnitClass("player")
    return class
end

-- The raw stored list for this class; `create` makes it.
---@param create boolean?
local function RawList(create)
    local root = BH.customItems
    local class = PlayerClass()
    if not root or not class then return nil end
    if type(root.classBuffs) ~= "table" then
        if not create then return nil end
        root.classBuffs = {}
    end
    local list = root.classBuffs[class]
    if type(list) ~= "table" then
        if not create then return nil end
        list = {}
        root.classBuffs[class] = list
    end
    return list
end

-- The usable entries, as { spellID, ids, who, raw }.
function CCB.Entries()
    local out = {}
    if not BH.IS_FOREVER then return out end
    for _, raw in ipairs(RawList() or {}) do
        local ids = {}
        if type(raw) == "table" and type(raw.ids) == "table" then
            for _, id in ipairs(raw.ids) do
                if type(id) == "number" then ids[#ids + 1] = id end
            end
        end
        if ids[1] then
            out[#out + 1] = {
                spellID = ids[1],
                ids = ids,
                who = CCB.WHO_LABELS[raw.who] and raw.who or "self",
                raw = raw,
            }
        end
    end
    return out
end

local function IsBuiltIn(name)
    local info = BH.classBuffs and BH.classBuffs[PlayerClass()]
    if not info then return false end
    for _, entry in ipairs(info.auras or (info.spellID and { info }) or info) do
        if entry.spellID and C_Spell.GetSpellName(entry.spellID) == name then return true, entry.spellID end
    end
    return false
end

-- Add from what was typed: one spell ID, or several with the first being the
-- spell to cast. Returns true, or false and why not.
---@param text string
---@param who string
function CCB.Add(text, who)
    local ids = {}
    for number in text:gmatch("%d+") do
        local id = tonumber(number)
        if not id or id <= 0 or id > 2147483647 then return false, "That is not a spell ID." end
        if not C_Spell.GetSpellName(id) then
            return false, "There is no spell with the ID " .. number .. "."
        end
        ids[#ids + 1] = id
    end
    if not ids[1] then return false, "Type a spell ID first." end

    local name = C_Spell.GetSpellName(ids[1])
    if IsBuiltIn(name) then return false, name .. " is already in the list above." end
    for _, entry in ipairs(CCB.Entries()) do
        if C_Spell.GetSpellName(entry.spellID) == name then
            return false, name .. " is already added."
        end
    end

    local list = RawList(true)
    if not list then return false, "Could not add it." end
    list[#list + 1] = { ids = ids, who = who }
    -- Missing only, unless they ask otherwise: the usual 30 minutes would keep a
    -- button up the whole time for a buff that only lasts ten.
    BH:SetMinDuration(ids[1], 0)
    BH.disabled[ids[1]] = false
    BH:SaveSettings()
    BH:UpdateButtons()
    return true
end

function CCB.Remove(spellID)
    local list = RawList()
    if not list then return end
    for _, entry in ipairs(CCB.Entries()) do
        if entry.spellID == spellID then
            for i = #list, 1, -1 do
                if list[i] == entry.raw then table.remove(list, i) end
            end
        end
    end
    BH:SaveSettings()
    BH:UpdateButtons()
end

function CCB.GetWho(spellID)
    for _, entry in ipairs(CCB.Entries()) do
        if entry.spellID == spellID then return entry.who end
    end
    return "self"
end

function CCB.SetWho(spellID, who)
    for _, entry in ipairs(CCB.Entries()) do
        if entry.spellID == spellID then entry.raw.who = who end
    end
    BH:SaveSettings()
    BH:UpdateButtons()
end

-- Any rank in the spellbook.
local function IsKnown(spellID)
    if C_SpellBook.IsSpellKnown(spellID) then return true end
    local name = C_Spell.GetSpellName(spellID)
    return name ~= nil and C_SpellBook.FindSpellBookSlotForSpell(name) ~= nil
end

-- Same contract as UnitHasBuff (has, expiration), with a by-name pass after it.
local function HasBuff(unit, ids)
    local has, expiration = BH.UnitHasBuff(unit, ids)
    if has then return true, expiration end
    for _, id in ipairs(ids) do
        local name = C_Spell.GetSpellName(id)
        if name then
            local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, unit, name, "HELPFUL")
            if ok and aura then return true, BH.Secrets.SafeAuraExpiration(aura) end
        end
    end
    return false
end

local function IsTank(unit)
    return UnitGroupRolesAssigned(unit) == "TANK"
        or (IsInRaid() and GetPartyAssignment and GetPartyAssignment("MAINTANK", unit))
end

-- The buttons for this pass, after the built-in class buffs. Returns the next
-- button index and whether one of them belongs on the combat buff frame.
function CCB.Collect(id, spellIDsThisPass)
    local hasCombatBuff = false
    -- Auras unreadable: everything would look missing (see UpdateButtons).
    if not BH.IS_FOREVER or BH.aurasHiddenPass then return id, hasCombatBuff end

    for _, entry in ipairs(CCB.Entries()) do
        local spellID = entry.spellID
        local icon = BH.GetSpellIcon(spellID)
        -- Added before the built-in list had it: one button, not two.
        local builtIn, builtInID = IsBuiltIn(C_Spell.GetSpellName(spellID))
        local doubled = builtIn and BH:IsEnabled(builtInID)
        if icon and not doubled and BH:IsEnabled(spellID) and IsKnown(spellID) then
            if entry.who == "self" then
                if not UnitIsDeadOrGhost("player") then
                    local has, expiration = HasBuff("player", entry.ids)
                    local expArg = has and (expiration or 0) or nil
                    if BH:NeedsRefresh(spellID, expArg) then
                        local btn = BH.CreateButton(id, icon, "Apply buff", "spell", spellID, nil, nil, expArg)
                        -- So a friendly target does not get it instead.
                        btn:SetAttribute("unit", "player")
                        BH.buttons[id] = btn
                        spellIDsThisPass[spellID] = true
                        id = id + 1
                    end
                end
            else
                local missing = BH.BuffFlyout.MissingUnits(entry.ids, HasBuff)
                if entry.who == "tanks" then
                    local tanks = {}
                    for _, unit in ipairs(missing) do
                        if IsTank(unit) then tanks[#tanks + 1] = unit end
                    end
                    missing = tanks
                end
                local first = missing[1]
                if first then
                    local who = first == "player" and "Me" or (UnitName(first) or first)
                    local btn = BH.CreateButton(id, icon, "Cast on " .. who, "spell",
                        spellID, who, nil, nil, nil, nil, #missing > 1 and #missing or nil)
                    btn:SetAttribute("unit", first)
                    -- Same parenting as the built-in group buffs.
                    if BH.challengeModeActive then
                        btn:SetParent(BH.frame)
                    else
                        btn.isCombatBuff = true
                        btn:SetParent(BH.combatBuffFrame)
                        hasCombatBuff = true
                    end
                    BH.buttons[id] = btn
                    spellIDsThisPass[spellID] = true
                    id = id + 1
                    table.insert(BH.pendingFlyouts,
                        { btn = btn, spellID = spellID, icon = icon, missing = missing })
                end
            end
        end
    end
    return id, hasCombatBuff
end
