-- Reminders/ClassBuffsTab.lua
-- The Class Buffs options page: your class's buffs, imbues and runes, each
-- with its own toggle and sound.
--
-- Moved out of Squizzumables.lua unchanged in 2.0 phase 2 (the split). It
-- reaches the core only through BH; BH.CLASS_NAMES is published from here,
-- as before (Core/Welcome.lua reads it at runtime).

local addonName, ns = ...
local BH = ns.BH

local SQ_COLORS        = ns.SQ_COLORS
local CreateSQButton   = ns.CreateSQButton
local CreateSQEditBox  = ns.CreateSQEditBox

-- ============================================================================
-- Class Buffs Tab
-- ============================================================================

local CLASS_NAMES = {
    PRIEST = "Priest", MAGE = "Mage", WARRIOR = "Warrior", DRUID = "Druid",
    EVOKER = "Evoker", PALADIN = "Paladin", SHAMAN = "Shaman", WARLOCK = "Warlock",
    HUNTER = "Hunter", ROGUE = "Rogue", DEATHKNIGHT = "Death Knight",
    MONK = "Monk", DEMONHUNTER = "Demon Hunter",
}
BH.CLASS_NAMES = CLASS_NAMES

function BH:BuildClassBuffsTab(parent)
    local desc = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    desc:SetPoint("TOPLEFT", parent, "TOPLEFT", 14, -10)
    desc:SetWidth(400)
    desc:SetText("Enable or disable class buff tracking and choose a sound alert for each buff.")
    desc:SetTextColor(SQ_COLORS.textDim[1], SQ_COLORS.textDim[2], SQ_COLORS.textDim[3])

    local scrollFrame = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    ns.TuneScrollStep(scrollFrame)
    scrollFrame:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -8)
    scrollFrame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -22, 4)

    local scrollChild = CreateFrame("Frame", nil, scrollFrame)
    scrollChild:SetSize(390, 1)
    scrollFrame:SetScrollChild(scrollChild)
    self.classBuffScrollChild = scrollChild
end

-- A button that steps through who a buff goes on: Me, Group, Tanks.
local function CreateWhoButton(parent, get, set)
    local CCB = BH.CustomClassBuffs
    local btn = CreateSQButton(parent, "", 50, 22)
    btn.Sync = function() btn:SetText(CCB.WHO_LABELS[get()]) end
    btn:SetScript("OnClick", function()
        local current = get()
        for i, who in ipairs(CCB.WHO) do
            if who == current then
                set(CCB.WHO[i % #CCB.WHO + 1])
                break
            end
        end
        btn.Sync()
    end)
    btn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Who it goes on")
        GameTooltip:AddLine("Me: only you.", 1, 1, 1)
        GameTooltip:AddLine("Group: you and everyone in your group, one at a time. Right-click the reminder to pick who.", 1, 1, 1, true)
        GameTooltip:AddLine("Tanks: only the group's tanks.", 1, 1, 1)
        GameTooltip:AddLine("Click to change.", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    btn:HookScript("OnLeave", function() GameTooltip:Hide() end)
    btn.Sync()
    return btn
end

-- The "add your own" line (Forever).
local function CreateAddRow(parent)
    local CCB = BH.CustomClassBuffs
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(380, 56)

    local label = row:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    label:SetPoint("TOPLEFT", row, "TOPLEFT", 5, -6)
    label:SetText("Spell ID:")
    label:SetTextColor(SQ_COLORS.textDim[1], SQ_COLORS.textDim[2], SQ_COLORS.textDim[3])

    local box = CreateSQEditBox(row, 150, 22, { maxLetters = 100 })
    box:SetPoint("TOPLEFT", row, "TOPLEFT", 60, 0)
    box.onEnter = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Spell ID")
        GameTooltip:AddLine("Any rank will do: the button casts the highest rank you know, and every rank counts as having the buff.", 1, 1, 1, true)
        GameTooltip:AddLine("To count another spell as having it too, such as its group version, add that ID after a comma.", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end
    box.onLeave = function() GameTooltip:Hide() end

    local who = "self"
    local whoBtn = CreateWhoButton(row, function() return who end, function(v) who = v end)
    whoBtn:SetPoint("LEFT", box, "RIGHT", 6, 0)

    local status = row:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    status:SetPoint("TOPLEFT", row, "TOPLEFT", 60, -28)
    status:SetWidth(310)
    status:SetJustifyH("LEFT")
    status:SetTextColor(1, 0.4, 0.4)

    local function Add()
        local ok, err = CCB.Add(box:GetText(), who)
        status:SetText(ok and "" or err)
        if ok then
            box:SetText("")
            box:ClearFocus()
            BH:RefreshClassBuffList()
        end
    end
    box:SetScript("OnEnterPressed", Add)

    local addBtn = CreateSQButton(row, "Add", 56, 22)
    addBtn:SetPoint("LEFT", whoBtn, "RIGHT", 6, 0)
    addBtn:SetScript("OnClick", Add)
    return row
end

-- What a row for an added buff has on top of the ordinary spell row.
local function AddCustomControls(row, spellID)
    local CCB = BH.CustomClassBuffs
    local whoBtn = CreateWhoButton(row,
        function() return CCB.GetWho(spellID) end,
        function(v) CCB.SetWho(spellID, v) end)
    whoBtn:SetPoint("TOPLEFT", row, "TOPLEFT", 326, -31)

    local del = CreateFrame("Button", nil, row)
    del:SetSize(20, 20)
    del:SetPoint("TOPRIGHT", row, "TOPRIGHT", -5, -5)
    del:SetNormalTexture("Interface/Buttons/UI-GroupLoot-Pass-Up")
    del:SetHighlightTexture("Interface/Buttons/UI-GroupLoot-Pass-Highlight")
    del:SetScript("OnClick", function()
        GameTooltip:Hide()
        CCB.Remove(spellID)
        BH:RefreshClassBuffList()
    end)
    del:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Remove this buff")
        GameTooltip:Show()
    end)
    del:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local baseSync = row.Sync
    row.Sync = function()
        if baseSync then baseSync() end
        whoBtn.Sync()
    end
end

function BH:RefreshClassBuffList()
    if not self.classBuffScrollChild then return end

    -- Hide the previous pass; rows we still need are re-acquired below rather
    -- than rebuilt (see BH:AcquireWidget).
    self:ResetWidgetCache("classBuffRowCache")

    local sc = self.classBuffScrollChild
    local yOffset = 0

    local function AddHeader(text)
        local headerFrame, isNew = self:AcquireWidget("classBuffRowCache", "header:" .. text, function()
            local f = CreateFrame("Frame", nil, sc)
            f:SetSize(380, 20)
            local header = f:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
            header:SetPoint("LEFT", f, "LEFT", 5, 0)
            header:SetText(text)
            return f
        end)
        local _ = isNew
        headerFrame:Show()
        headerFrame:SetPoint("TOPLEFT", sc, "TOPLEFT", 0, yOffset)
        yOffset = yOffset - 25
    end

    -- Acquire (or build) the row for one class-buff spell. Keyed by spell ID:
    -- the arguments below are fixed for a given spell, so a cached row stays valid.
    ---@param spellID number
    ---@param showMinDuration boolean
    ---@param className string
    local function AddSpellRow(spellID, showMinDuration, className)
        local row, isNew = self:AcquireWidget("classBuffRowCache", "spell:" .. spellID, function()
            return self:CreateItemRow(sc, yOffset, spellID, "spell", className, nil, showMinDuration, spellID)
        end)
        row:Show()
        row:SetPoint("TOPLEFT", sc, "TOPLEFT", 0, yOffset)
        if not isNew and row.Sync then row.Sync() end
        yOffset = yOffset - 58
    end

    local _, playerClass = UnitClass("player")
    if self.classBuffs and playerClass then
        local info = self.classBuffs[playerClass]
        if info then
            local headerAdded = false
            if info.auraCheck and info.auras then
                for _, auraInfo in ipairs(info.auras) do
                    if auraInfo.spellID then
                        if not headerAdded then
                            AddHeader("Class Buff")
                            headerAdded = true
                        end
                        AddSpellRow(auraInfo.spellID, false, CLASS_NAMES[playerClass] or playerClass)
                    end
                end
                -- Oaths (Forever: Oath of Light), with the min-duration box
                if info.oaths then
                    for _, oathInfo in ipairs(info.oaths) do
                        if oathInfo.spellID then
                            if not headerAdded then
                                AddHeader("Class Buff")
                                headerAdded = true
                            end
                            AddSpellRow(oathInfo.spellID, true, CLASS_NAMES[playerClass] or playerClass)
                        end
                    end
                end
                -- Weapon imbues (Paladin Lightsmith Rites; Holy and Protection both)
                if info.weaponImbues then
                    for _, imbueInfo in ipairs(info.weaponImbues) do
                        if imbueInfo.spellID then
                            if not headerAdded then
                                AddHeader("Class Buff")
                                headerAdded = true
                            end
                            AddSpellRow(imbueInfo.spellID, true, CLASS_NAMES[playerClass] or playerClass)
                        end
                    end
                end
            else
                local buffList = info.spellID and { info } or info
                local seenSpellIDs = {}
                for _, buffInfo in ipairs(buffList) do
                    if buffInfo.spellID and not seenSpellIDs[buffInfo.spellID] then
                        seenSpellIDs[buffInfo.spellID] = true
                        if not headerAdded then
                            AddHeader("Class Buff")
                            headerAdded = true
                        end
                        -- Every class buff gets the minimum-duration box, not just
                        -- self/tank/imbue ones. NeedsRefresh has always applied
                        -- GetMinDuration to group buffs too -- defaulting to 30
                        -- minutes -- so the threshold was already in force for
                        -- Fortitude and friends, just with no way to see or change
                        -- it. Permanent buffs are unaffected either way, since
                        -- NeedsRefresh returns early on an expiration of 0.
                        AddSpellRow(buffInfo.spellID, not (buffInfo.weaponRune or buffInfo.healthstoneCheck), CLASS_NAMES[playerClass] or playerClass)
                    end
                end
            end
        end
    end

    if BH.IS_FOREVER then
        AddHeader("Your Own Buffs")
        for _, entry in ipairs(BH.CustomClassBuffs.Entries()) do
            local spellID = entry.spellID
            local row, isNew = self:AcquireWidget("classBuffRowCache", "custom:" .. spellID, function()
                local r = self:CreateItemRow(sc, yOffset, spellID, "spell", nil, nil, true, spellID)
                AddCustomControls(r, spellID)
                return r
            end)
            row:Show()
            row:SetPoint("TOPLEFT", sc, "TOPLEFT", 0, yOffset)
            if not isNew and row.Sync then row.Sync() end
            yOffset = yOffset - 58
        end
        local addRow = self:AcquireWidget("classBuffRowCache", "addCustom", function()
            return CreateAddRow(sc)
        end)
        addRow:Show()
        addRow:SetPoint("TOPLEFT", sc, "TOPLEFT", 0, yOffset - 4)
        yOffset = yOffset - 60
    end

    sc:SetHeight(math.abs(yOffset) + 20)
    -- The Hunter's No Pet reminder used to be set up here; since 2.0 it is one
    -- of the class reminders on Text Reminders > Class.
end
