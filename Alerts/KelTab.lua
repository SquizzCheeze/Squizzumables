-- Alerts/KelTab.lua
-- The "Just For Kel" settings tab: the alert list and its editor (trigger,
-- image or animation, sounds, position, test).
--
-- Moved out of Squizzumables_SpellAlerts.lua unchanged in 2.0 phase 2; see
-- Alerts/Kelerts.lua for how the Alerts/ files share names.

local addonName, ns = ...
local BH = ns.BH

local SQ_COLORS        = ns.SQ_COLORS
local CreateSQButton   = ns.CreateSQButton
local CreateSQEditBox  = ns.CreateSQEditBox
local CreateSQSlider   = ns.CreateSQSlider
local CreateSQCheckbox = ns.CreateSQCheckbox
local CreateSQDropdown = ns.CreateSQDropdown
local CreateSQDivider  = ns.CreateSQDivider

local A = ns.Alerts

local ShowAlert                    = A.ShowAlert
local CurrentAlert                 = A.CurrentAlert
local GetOrCreateRandomSoundsTable = A.GetOrCreateRandomSoundsTable

-- ============================================================================
-- Settings tab: "Just For Kel"
-- ============================================================================

-- The Death Tally sub-tab's settings, described once (UI/Settings.lua; 2.0
-- phase 3): each row is the setting's default, its control and its search
-- entry, and refreshes itself -- they used to be hand-placed widgets that
-- RefreshJustForKelTab re-synced one by one, with the defaults in
-- Squizzumables.lua and again as fallbacks there. The rest of this page edits
-- alert records, not settings, and stays as it is.
local function DeathTallyRedraw()
    if BH.deathTallyFrame then BH:UpdateDeathTallyDisplay() end
end

local KELERTS = ns.Settings.Describe({
    sections = {
        -- Lust Alert > Alert Frame. No lock key: the alert image is
        -- click-through unconditionally, and Unlock Frames is what makes it
        -- draggable. (Its opacity, beside it, is part of the alert record, not
        -- a setting, so it stays hand-built.)
        alertFrame = {
            { key = "kelAlertScale", type = "slider", default = 1.0, scale = 100, min = 50, max = 300, step = 1,
              width = 220,
              label = "Alert Image Scale %", tip = "Size of the alert image, as a percentage.",
              apply = function(v)
                  if BH.kelAlertFrame then BH.kelAlertFrame:SetScale(v) end
              end },
        },
        -- Lust Alert > Lust Timer: your faction's emblem with the 40-second
        -- haste buff's time left (Reminders/StatusIcons.lua; suggested by
        -- Xeptor). Independent of the alert above: it works with the alert off.
        lustTimer = {
            { key = "lustIconEnabled", type = "check", default = false,
              label = "Show Lust Timer",
              tip = "Your faction's emblem with the time left on Bloodlust, Heroism, Time Warp, Primal Rage, "
                  .. "Fury of the Aspects or drums, from whoever cast it. Pairs with the Exhaustion Timer "
                  .. "(Text Reminders > Icons), which shows when it works on you again. Shows in combat, "
                  .. "and works with the alert above turned off. Retail only. Move it with Unlock Frames or "
                  .. "Blizzard's Edit Mode.",
              apply = function() BH:UpdateLustIcon() end },
            { key = "lustIconScale", type = "slider", default = 1.0, scale = 100, min = 50, max = 300, step = 5,
              width = 220,
              label = "Lust Timer Size %", tip = "Size of the emblem, as a percentage.",
              when = function(s) return s.lustIconEnabled == true end,
              apply = function(v) if BH.lustIconFrame then BH.lustIconFrame:SetScale(v) end end },
            -- The values match EMBLEM_STYLES in Reminders/StatusIcons.lua.
            { key = "lustIconStyle", type = "dropdown", default = "classic", width = 220,
              items = { { text = "Faction Crest",  value = "crest" },
                        { text = "PvP Badge",      value = "pvp" },
                        { text = "Quest Portrait", value = "portrait" },
                        { text = "Classic Emblem", value = "classic" } },
              label = "Emblem Style",
              tip = "Which of Blizzard's faction emblems to draw. They differ in shape and in how bright they are.",
              when = function(s) return s.lustIconEnabled == true end,
              apply = function() if BH.DressLustEmblem then BH.DressLustEmblem() end end },
            { key = "lustIconAlpha", type = "slider", default = 1.0, scale = 100, min = 10, max = 300, step = 5,
              width = 220,
              label = "Lust Timer Opacity / Brightness %",
              tip = "Up to 100%, how see-through the emblem is. Above 100% it gets brighter, up to three times "
                  .. "as bright at 300%, for the darker emblems.",
              when = function(s) return s.lustIconEnabled == true end,
              apply = function() if BH.ApplyLustIconAlpha then BH.ApplyLustIconAlpha() end end },
        },
        -- CDM Alerts: hide ALL of Blizzard's spell alert art (the proc
        -- overlays round the screen centre), not just the buffs given an
        -- image. Off by default.
        buffsoundsTop = {
            { key = "kelHideBlizzardAlerts", type = "check", default = false,
              label = "Hide all of Blizzard's spell alerts",
              tip = "Hides the art Blizzard draws round the middle of the screen when a proc or buff is up, for "
                  .. "every spell. Without this, only the buffs you give an image here have theirs hidden. The "
                  .. "game's alert sound still plays; the game's own Spell Alert setting turns that off.",
              apply = function() BH:RefreshBuffImages() end },
        },
        -- M+ Death Tally (per-player death counter, resets each key)
        deaths = {
            { key = "deathTallyEnabled", type = "check", default = true,
              label = "Enable M+ Death Tally",
              tip = "Counts deaths per player for the current Mythic+ key. Starts and resets when a key begins, "
                  .. "and can be dismissed with its close button.",
              apply = DeathTallyRedraw },
            { key = "deathTallyScale", type = "slider", default = 1.0, scale = 100, min = 50, max = 200, step = 5,
              label = "M+ Death Tally Scale", tip = "Size of the death tally frame, as a percentage.",
              apply = function(v, userInput)
                  if userInput and BH.deathTallyFrame then BH.deathTallyFrame:SetScale(v) end
              end },
            { key = "deathTallyTitleFontSize", type = "slider", default = 13, min = 8, max = 24, step = 1,
              label = "Title Font Size", tip = "Size of the death tally heading text.",
              apply = DeathTallyRedraw },
            { key = "deathTallyRowFontSize", type = "slider", default = 12, min = 8, max = 20, step = 1,
              label = "Row Font Size", tip = "Size of the per-player rows in the death tally.",
              apply = DeathTallyRedraw },
            { key = "deathTallyClassColorNames", type = "check", default = true,
              label = "Class color names", tip = "Colour each name in the death tally by that player class.",
              apply = DeathTallyRedraw },
            { key = "deathTallyHideRealm", type = "check", default = true,
              label = "Hide realm names",
              tip = "Strip the -Realm suffix from names in the death tally, for cross-realm groups.",
              apply = DeathTallyRedraw },
            { key = "deathTallyLocked", type = "check", default = false,
              label = "Lock M+ Death Tally", tip = "Stops the death tally frame being dragged.",
              apply = function(v)
                  if BH.deathTallyFrame then
                      BH.deathTallyFrame:SetMovable(not v)
                      BH.deathTallyFrame:EnableMouse(not v)
                  end
              end },
        },
    },
})

function BH:BuildJustForKelTab(parent)
    -- Three unrelated things shared this page: the lust alert, the buff sound
    -- grid and the death tally. `content` is reassigned at each boundary below.
    --
    -- The alert and its frame are one sub-tab, not two. They are the same
    -- feature -- what fires and what it looks like -- and separating them meant
    -- setting up one alert across two tabs.
    local pages = ns.SubTabs.Create(parent, {
        { key = "alerts",     label = "Lust Alert" },
        { key = "buffsounds", label = "CDM Alerts" },
        { key = "deaths",     label = "Death Tally" },
    })
    self.kelPages = pages

    local content = pages.alerts
    ns.Rows.currentSection = content.section

    local leftPad = 14
    local yOffset = -14

    local lustNote = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lustNote:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad, yOffset)
    lustNote:SetWidth(372)
    lustNote:SetJustifyH("LEFT")
    lustNote:SetWordWrap(true)
    lustNote:SetText("A full-screen image and a sound when any lust effect wears off. For a sound or an image on your own buffs, see Buff Alerts.")
    lustNote:SetTextColor(SQ_COLORS.textDim[1], SQ_COLORS.textDim[2], SQ_COLORS.textDim[3])
    yOffset = yOffset - 34

    -- Alert enable
    local lustEnableCb = CreateSQCheckbox(content, "Enable this alert", function(val)
        CurrentAlert().enabled = val
        BH:SaveSettings()
    end)
    lustEnableCb:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad, yOffset)
    self.kelLustEnableCb = lustEnableCb
    ns.Rows.AddTooltip(lustEnableCb, "Enable this alert", "Show the image and play the sound when this alert's trigger appears on you.")
    yOffset = yOffset - 26

    -- Lust row 1: Texture · Frames · FPS
    local lTexLbl = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lTexLbl:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad, yOffset)
    lTexLbl:SetText("Texture:")
    lTexLbl:SetTextColor(SQ_COLORS.textDim[1], SQ_COLORS.textDim[2], SQ_COLORS.textDim[3])

    local lTexEdit = CreateSQEditBox(content, 120, 20, { maxLetters = 128 })
    lTexEdit:SetPoint("LEFT", lTexLbl, "RIGHT", 4, 0)
    local function SaveLustTex(self)
        CurrentAlert().texture = self:GetText()
        BH:SaveSettings()
    end
    lTexEdit:SetScript("OnEnterPressed", function(self) self:ClearFocus(); SaveLustTex(self) end)
    lTexEdit.onFocusLost = SaveLustTex
    self.kelLustTexEdit = lTexEdit
    ns.Rows.AddTooltip(lTexEdit, "Alert image", "Base file name of the image in the addon Media folder, without the extension. For an animated sequence use the base name shared by the numbered frames.")

    local lFramesLbl = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lFramesLbl:SetPoint("LEFT", lTexEdit, "RIGHT", 8, 0)
    lFramesLbl:SetText("Frames:")
    lFramesLbl:SetTextColor(SQ_COLORS.textDim[1], SQ_COLORS.textDim[2], SQ_COLORS.textDim[3])

    local lFramesEdit = CreateSQEditBox(content, 34, 20, { numeric = true, justifyH = "CENTER" })
    lFramesEdit:SetPoint("LEFT", lFramesLbl, "RIGHT", 4, 0)
    local function SaveLustFrames(self)
        CurrentAlert().frameCount = math.max(0, tonumber(self:GetText()) or 0)
        BH:SaveSettings()
    end
    lFramesEdit:SetScript("OnEnterPressed", function(self) self:ClearFocus(); SaveLustFrames(self) end)
    lFramesEdit.onFocusLost = SaveLustFrames
    self.kelLustFramesEdit = lFramesEdit
    ns.Rows.AddTooltip(lFramesEdit, "Frame count", "How many numbered image files make up the animation. Leave at 1 for a still image.")

    local lFpsLbl = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lFpsLbl:SetPoint("LEFT", lFramesEdit, "RIGHT", 8, 0)
    lFpsLbl:SetText("FPS:")
    lFpsLbl:SetTextColor(SQ_COLORS.textDim[1], SQ_COLORS.textDim[2], SQ_COLORS.textDim[3])

    local lFpsEdit = CreateSQEditBox(content, 28, 20, { numeric = true, justifyH = "CENTER" })
    lFpsEdit:SetPoint("LEFT", lFpsLbl, "RIGHT", 4, 0)
    local function SaveLustFPS(self)
        CurrentAlert().fps = math.max(1, tonumber(self:GetText()) or 10)
        BH:SaveSettings()
    end
    lFpsEdit:SetScript("OnEnterPressed", function(self) self:ClearFocus(); SaveLustFPS(self) end)
    lFpsEdit.onFocusLost = SaveLustFPS
    self.kelLustFpsEdit = lFpsEdit
    ns.Rows.AddTooltip(lFpsEdit, "Frames per second", "Playback speed of the animation.")
    yOffset = yOffset - 28

    -- Lust row 2: Duration · Loop
    local lDurLbl = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lDurLbl:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad, yOffset)
    lDurLbl:SetText("Dur(s):")
    lDurLbl:SetTextColor(SQ_COLORS.textDim[1], SQ_COLORS.textDim[2], SQ_COLORS.textDim[3])

    local lDurEdit = CreateSQEditBox(content, 34, 20, { numeric = true, justifyH = "CENTER" })
    lDurEdit:SetPoint("LEFT", lDurLbl, "RIGHT", 4, 0)
    local function SaveLustDur(self)
        CurrentAlert().duration = math.max(1, tonumber(self:GetText()) or 5)
        BH:SaveSettings()
    end
    lDurEdit:SetScript("OnEnterPressed", function(self) self:ClearFocus(); SaveLustDur(self) end)
    lDurEdit.onFocusLost = SaveLustDur
    self.kelLustDurEdit = lDurEdit
    ns.Rows.AddTooltip(lDurEdit, "Duration", "How many seconds the alert stays on screen.")

    local lLoopCb = CreateSQCheckbox(content, "Loop", function(val)
        CurrentAlert().loop = val
        BH:SaveSettings()
    end)
    lLoopCb:SetPoint("LEFT", lDurEdit, "RIGHT", 14, 0)
    self.kelLustLoopCb = lLoopCb
    ns.Rows.AddTooltip(lLoopCb, "Loop", "Repeat the animation for the whole duration instead of playing through once and holding on the last frame.")
    yOffset = yOffset - 28

    -- Lust row 2b: Sound loop
    local lSndLoopCb = CreateSQCheckbox(content, "Loop sound", function(val)
        CurrentAlert().soundLoop = val
        BH:SaveSettings()
    end)
    lSndLoopCb:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad, yOffset)
    self.kelLustSndLoopCb = lSndLoopCb
    ns.Rows.AddTooltip(lSndLoopCb, "Loop sound",
        "Repeat the alert sound while the alert is on screen.\n\n"
     .. "Only for SHORT sounds. Each repeat starts a new copy of the sound on top of the ones "
     .. "still playing, so a long track (the bundled lust tracks run about 40 seconds) stacks "
     .. "up many copies at once. That drowns everything out, and in a busy fight the game "
     .. "runs out of sound channels and starts cutting sounds off, the alert's included.")

    local lSndLoopIntervalLbl = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lSndLoopIntervalLbl:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad + 95, yOffset + 3)
    lSndLoopIntervalLbl:SetText("every:")
    lSndLoopIntervalLbl:SetTextColor(SQ_COLORS.textDim[1], SQ_COLORS.textDim[2], SQ_COLORS.textDim[3])

    local lSndLoopIntervalEdit = CreateSQEditBox(content, 34, 20, { justifyH = "CENTER" })
    lSndLoopIntervalEdit:SetPoint("LEFT", lSndLoopIntervalLbl, "RIGHT", 4, 0)
    local function SaveLustSndInterval(self)
        CurrentAlert().soundLoopInterval = math.max(0.5, tonumber(self:GetText()) or 2.0)
        BH:SaveSettings()
    end
    lSndLoopIntervalEdit:SetScript("OnEnterPressed", function(self) self:ClearFocus(); SaveLustSndInterval(self) end)
    lSndLoopIntervalEdit.onFocusLost = SaveLustSndInterval
    self.kelLustSndLoopIntervalEdit = lSndLoopIntervalEdit
    ns.Rows.AddTooltip(lSndLoopIntervalEdit, "Sound loop interval", "Seconds between repeats of the looped sound.")

    local lSndLoopSecLbl = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lSndLoopSecLbl:SetPoint("LEFT", lSndLoopIntervalEdit, "RIGHT", 4, 0)
    lSndLoopSecLbl:SetText("sec")
    lSndLoopSecLbl:SetTextColor(SQ_COLORS.textDim[1], SQ_COLORS.textDim[2], SQ_COLORS.textDim[3])
    yOffset = yOffset - 24

    -- Always shown rather than only while the box is ticked: the warning is
    -- most useful BEFORE someone turns it on with a 40 second track.
    local lSndLoopWarn = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lSndLoopWarn:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad + 4, yOffset)
    lSndLoopWarn:SetWidth(372)
    lSndLoopWarn:SetJustifyH("LEFT")
    lSndLoopWarn:SetTextColor(1, 0.7, 0.3)
    lSndLoopWarn:SetText("Loop short sounds only - looping a long track stacks copies of it and can get sounds cut off in busy fights.")
    yOffset = yOffset - 28

    -- Lust row 3: Sound dropdown (full width) · Test
    local lSndLbl = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lSndLbl:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad, yOffset - 13)
    lSndLbl:SetText("Sound:")
    lSndLbl:SetTextColor(SQ_COLORS.textDim[1], SQ_COLORS.textDim[2], SQ_COLORS.textDim[3])

    local lSndDrop = CreateSQDropdown(content, "", 260, BH:BuildSoundDropdownItems(), function(val)
        CurrentAlert().sound = val
        BH:SaveSettings()
    end)
    lSndDrop:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad + 62, yOffset - 4)
    self.kelLustSndDrop = lSndDrop
    ns.Rows.AddTooltip(lSndDrop, "Alert sound", "Sound played when the alert fires. Includes the bundled sounds and any you have registered on the Sounds tab.")
    yOffset = yOffset - 30

    -- Lust row 3b: Channel selector + Test button
    local lChanLbl = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lChanLbl:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad, yOffset - 13)
    lChanLbl:SetText("Channel:")
    lChanLbl:SetTextColor(SQ_COLORS.textDim[1], SQ_COLORS.textDim[2], SQ_COLORS.textDim[3])

    local lChanDrop  -- forward-declared so the Test button closure below can capture it as an upvalue
    local lTestBtn = CreateSQButton(content, "Test", 50, 20)
    lTestBtn:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad + 372 - 50 + 12, yOffset - 4)
    lTestBtn:SetScript("OnClick", function()
        ShowAlert({
            texture           = lTexEdit:GetText(),
            sound             = lSndDrop:GetSelectedValue() or "None",
            soundChannel      = lChanDrop:GetSelectedValue() or "Master",
            duration          = math.max(1, tonumber(lDurEdit:GetText()) or 5),
            frameCount        = math.max(0, tonumber(lFramesEdit:GetText()) or 0),
            fps               = math.max(1, tonumber(lFpsEdit:GetText()) or 10),
            loop              = lLoopCb:GetChecked(),
            opacity           = (BH.settings and CurrentAlert() and CurrentAlert().opacity) or 1.0,
            soundLoop         = lSndLoopCb:GetChecked(),
            soundLoopInterval = math.max(0.5, tonumber(lSndLoopIntervalEdit:GetText()) or 2.0),
        })
    end)

    lChanDrop = CreateSQDropdown(content, "", 130, {
        { text = "Master",   value = "Master"   },
        { text = "SFX",      value = "SFX"      },
        { text = "Music",    value = "Music"    },
        { text = "Ambience", value = "Ambience" },
        { text = "Dialog",   value = "Dialog"   },
    }, function(val)
        CurrentAlert().soundChannel = val
        BH:SaveSettings()
    end)
    lChanDrop:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad + 62, yOffset - 4)
    self.kelLustSndChannelDrop = lChanDrop
    ns.Rows.AddTooltip(lChanDrop, "Sound channel", "Which audio channel the alert plays on. Master ignores your in-game sound sliders.")
    yOffset = yOffset - 36

    -- ── RANDOMIZE SOUND ────────────────────────────────────────────────────
    do
        local div = CreateSQDivider(content, yOffset)
        div:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad, yOffset)
        yOffset = yOffset - 18
    end

    local rsHdr = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    rsHdr:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad, yOffset)
    rsHdr:SetText("RANDOMIZE SOUND")
    ns.ApplyAccent(rsHdr, "text")
    yOffset = yOffset - 20

    local rsNote = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    rsNote:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad, yOffset)
    rsNote:SetWidth(372)
    rsNote:SetJustifyH("LEFT")
    rsNote:SetWordWrap(true)
    rsNote:SetText("Check any sounds below to have this alert play a random pick from them instead of the Sound above. Leave all unchecked (default) to just use the Sound above.")
    rsNote:SetTextColor(SQ_COLORS.textDim[1], SQ_COLORS.textDim[2], SQ_COLORS.textDim[3])
    yOffset = yOffset - 34

    local rsItems = BH:BuildSoundDropdownItems()
    self.kelLustRandomSoundCbs = {}

    local rsSelectAllBtn = CreateSQButton(content, "Select All", 90, 20)
    rsSelectAllBtn:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad, yOffset)
    rsSelectAllBtn:SetScript("OnClick", function()
        local rs = GetOrCreateRandomSoundsTable()
        -- With a filter typed, only the sounds it shows (IsShown is the row's
        -- own flag, which only the filter clears).
        for _, item in ipairs(rsItems) do
            local cb = item.value ~= "None" and self.kelLustRandomSoundCbs[item.value]
            if cb and cb:IsShown() then
                rs[item.value] = true
                cb:SetChecked(true)
            end
        end
        BH:SaveSettings()
        if self.kelLustRandomSoundCount then self.kelLustRandomSoundCount() end
    end)

    local rsSelectNoneBtn = CreateSQButton(content, "Select None", 90, 20)
    rsSelectNoneBtn:SetPoint("LEFT", rsSelectAllBtn, "RIGHT", 8, 0)
    rsSelectNoneBtn:SetScript("OnClick", function()
        wipe(GetOrCreateRandomSoundsTable())
        for _, cb in pairs(self.kelLustRandomSoundCbs) do
            cb:SetChecked(false)
        end
        BH:SaveSettings()
        if self.kelLustRandomSoundCount then self.kelLustRandomSoundCount() end
    end)
    -- The pick list. It used to be one checkbox per sound straight down the
    -- page, and with every LibSharedMedia sound listed that ran to several
    -- screens before the Alert Frame and Lust Timer options. Now it is a
    -- fixed-height box that scrolls on its own, two columns, with a filter and
    -- a count of what is ticked, so the rest of the page stays close.
    local rsCount = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    rsCount:SetPoint("LEFT", rsSelectNoneBtn, "RIGHT", 10, 0)
    rsCount:SetTextColor(SQ_COLORS.textDim[1], SQ_COLORS.textDim[2], SQ_COLORS.textDim[3])
    yOffset = yOffset - 28

    local rsFilterLbl = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    rsFilterLbl:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad, yOffset - 3)
    rsFilterLbl:SetText("Filter:")
    rsFilterLbl:SetTextColor(SQ_COLORS.textDim[1], SQ_COLORS.textDim[2], SQ_COLORS.textDim[3])
    local rsFilter = CreateSQEditBox(content, 200, 20, { maxLetters = 40 })
    rsFilter:SetPoint("LEFT", rsFilterLbl, "RIGHT", 6, 0)
    rsFilter:SetScript("OnEnterPressed", function(box) box:ClearFocus() end)
    rsFilter:SetScript("OnEscapePressed", function(box) box:SetText(""); box:ClearFocus() end)
    ns.Rows.AddTooltip(rsFilter, "Filter", "Only list sounds whose name contains this text. Ticks are kept while hidden.")
    yOffset = yOffset - 26

    local BOX_W, BOX_H, ROW_H = 372, 200, 20
    local COL_W = math.floor((BOX_W - 30) / 2)
    local rsBox = CreateFrame("Frame", nil, content, "BackdropTemplate")
    rsBox:SetSize(BOX_W, BOX_H)
    rsBox:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad, yOffset)
    ns.ApplySQBackdrop(rsBox, SQ_COLORS.control)
    local rsScroll = CreateFrame("ScrollFrame", nil, rsBox, "UIPanelScrollFrameTemplate")
    rsScroll:SetPoint("TOPLEFT", 6, -6)
    rsScroll:SetPoint("BOTTOMRIGHT", -26, 6)
    ns.TuneScrollStep(rsScroll, ROW_H * 2)
    local rsChild = CreateFrame("Frame", nil, rsScroll)
    rsChild:SetSize(BOX_W - 32, 1)
    rsScroll:SetScrollChild(rsChild)

    local rsOrder = {}   -- the checkboxes in list order, for the filter's relayout
    local function UpdateCount()
        local n, total = 0, #rsOrder
        local rs = CurrentAlert() and CurrentAlert().randomSounds
        if type(rs) == "table" then
            for _, row in ipairs(rsOrder) do if rs[row.sound] then n = n + 1 end end
        end
        rsCount:SetText(n .. " of " .. total .. " ticked")
    end
    self.kelLustRandomSoundCount = UpdateCount

    local function Relayout()
        local q = (rsFilter:GetText() or ""):lower()
        local i = 0
        for _, row in ipairs(rsOrder) do
            local show = q == "" or row.lower:find(q, 1, true) ~= nil
            row.cb:SetShown(show)
            if show then
                row.cb:ClearAllPoints()
                row.cb:SetPoint("TOPLEFT", rsChild, "TOPLEFT", (i % 2) * COL_W, -math.floor(i / 2) * ROW_H)
                i = i + 1
            end
        end
        rsChild:SetHeight(math.max(1, math.ceil(i / 2) * ROW_H))
        rsScroll:SetVerticalScroll(0)
    end
    rsFilter:HookScript("OnTextChanged", Relayout)

    for _, item in ipairs(rsItems) do
        if item.value ~= "None" then
            local soundName = item.value
            local cb = CreateSQCheckbox(rsChild, item.text, function(checked)
                local rs = GetOrCreateRandomSoundsTable()
                rs[soundName] = checked and true or nil
                BH:SaveSettings()
                UpdateCount()
            end)
            cb:SetSize(COL_W - 4, ROW_H)
            -- Keep a long name inside its column instead of running into the next.
            for _, region in ipairs({ cb:GetRegions() }) do
                if region.GetObjectType and region:GetObjectType() == "FontString" then
                    region:SetWidth(COL_W - 30)
                    region:SetWordWrap(false)
                    region:SetJustifyH("LEFT")
                end
            end
            self.kelLustRandomSoundCbs[soundName] = cb
            rsOrder[#rsOrder + 1] = { cb = cb, sound = soundName, lower = (tostring(item.text) .. "\n" .. soundName):lower() }
        end
    end
    Relayout()
    UpdateCount()
    yOffset = yOffset - BOX_H - 12

    -- ── ALERT FRAME ────────────────────────────────────────────────────────
    --
    -- A subsection of Lust Alert rather than a sub-tab of its own: it is how
    -- that one alert looks, so splitting them put two halves of the same
    -- setting behind different tabs.
    do
        local div = CreateSQDivider(content, yOffset)
        div:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad, yOffset)
        yOffset = yOffset - 18
    end

    local afHdr = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    afHdr:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad, yOffset)
    afHdr:SetText("ALERT FRAME")
    ns.ApplyAccent(afHdr, "text")
    yOffset = yOffset - 20

    yOffset = ns.Settings.AddRows(KELERTS, "alertFrame", content, yOffset)

    local opacitySlider = CreateSQSlider(content, "Alert Opacity %", 220, 0, 100, 1)
    opacitySlider:SetAfterValueChanged(function(val)
        CurrentAlert().opacity = val / 100
        BH:SaveSettings()
    end)
    opacitySlider:SetValue(math.floor(((BH.settings and CurrentAlert() and CurrentAlert().opacity) or 1.0) * 100 + 0.5))
    opacitySlider:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad, yOffset)
    self.kelOpacitySlider = opacitySlider
    ns.Rows.AddTooltip(opacitySlider, "Alert Opacity %", "Transparency of the alert image.")
    yOffset = yOffset - 50

    -- Lust Timer (Reminders/StatusIcons.lua, 2.18). Its own small frame, not
    -- part of the alert image: the image fades after its duration and can be
    -- turned off, while the countdown has to stay up for all 40 seconds.
    do
        local div = CreateSQDivider(content, yOffset)
        div:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad, yOffset)
        yOffset = yOffset - 18
    end
    local ltHdr = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    ltHdr:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad, yOffset)
    ltHdr:SetText("LUST TIMER")
    ns.ApplyAccent(ltHdr, "text")
    yOffset = yOffset - 20
    yOffset = ns.Settings.AddRows(KELERTS, "lustTimer", content, yOffset)

    -- "Lock alert image position" used to live here. The alert is click-through
    -- unconditionally now, so the checkbox had nothing left to control: it is
    -- Unlock Frames that makes the image draggable, and it always did override
    -- this setting anyway. Removed rather than left as a control that does
    -- nothing, and settings.kelAlertLocked went with it. Old profiles may still
    -- carry the key; nothing reads it, which is harmless, so there is nothing
    -- for a migration to repair.

    -- Sub-tab boundary.
    content:SetHeight(math.abs(yOffset) + 20)
    content = pages.buffsounds
    ns.Rows.currentSection = content.section
    yOffset = -14
    do
        -- No heading here any more: the sub-tab is called Buff Sounds, and
        -- naming the section twice on the same screen is what this tidy-up was
        -- getting rid of.
        local bsNote = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        bsNote:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad, yOffset)
        bsNote:SetWidth(372)
        bsNote:SetJustifyH("LEFT")
        bsNote:SetWordWrap(true)
        bsNote:SetText("Your spec's buffs and cooldowns. Click one to give it a sound and an image: a buff when it lands or drops (the image shows while it is up), a cooldown when it is ready or goes on cooldown. All of it works in combat.")
        bsNote:SetTextColor(SQ_COLORS.textDim[1], SQ_COLORS.textDim[2], SQ_COLORS.textDim[3])
        yOffset = yOffset - 44

        yOffset = ns.Settings.AddRows(KELERTS, "buffsoundsTop", content, yOffset)

        if not BH.AuraSoundsAvailable() then
            local nope = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            nope:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad, yOffset)
            nope:SetWidth(372)
            nope:SetJustifyH("LEFT")
            nope:SetWordWrap(true)
            nope:SetText("This client has no C_UnitAuras.AddAuraSound, so buff sounds are unavailable.")
            nope:SetTextColor(SQ_COLORS.danger[1], SQ_COLORS.danger[2], SQ_COLORS.danger[3])
            yOffset = yOffset - 30
        else
            -- The icon grid. Held in a container so the whole thing can be
            -- rebuilt on a spec or talent change without disturbing the rest of
            -- the tab's layout -- which is exactly the bug the CDM sounds tab
            -- had, where the grid was drawn once and never again.
            local grid = CreateFrame("Frame", nil, content)
            grid:SetPoint("TOPLEFT", content, "TOPLEFT", leftPad, yOffset)
            grid:SetSize(372, 40)
            self.kelBuffGrid = grid
            -- Everything below hangs off the grid's bottom, so it follows the
            -- grid when it grows (cooldowns joined it in 2.0, and a spec
            -- change redraws it); FinishEditor sizes the page the same way.
            self.kelBuffGridTop = math.abs(yOffset)
            self:RebuildBuffSoundGrid()
            yOffset = yOffset - (grid:GetHeight() + 10)

            -- Manual entry, because the grid is built from cast spell IDs and
            -- AddAuraSound wants the ID of the aura that lands. They usually
            -- match for a self-buff and sometimes do not (Blessing of Freedom
            -- casts as 61107 and applies 92824), so there has to be a way to
            -- name the aura directly rather than discovering it does not work.
            local manLbl = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            manLbl:SetPoint("TOPLEFT", grid, "BOTTOMLEFT", 0, -10)
            manLbl:SetText("Add by spell ID:")
            manLbl:SetTextColor(SQ_COLORS.textDim[1], SQ_COLORS.textDim[2], SQ_COLORS.textDim[3])

            local manEdit = CreateSQEditBox(content, 80, 20, { numeric = true, maxLetters = 9 })
            manEdit:SetPoint("LEFT", manLbl, "RIGHT", 6, 0)
            self.kelBuffManualEdit = manEdit
            ns.Rows.AddTooltip(manEdit, "Add by spell ID",
                "The spell ID of the aura itself, from its Wowhead URL. Use this for a buff that is not in the list above, or one whose cast and aura have different IDs.")

            local manBtn = CreateSQButton(content, "Add", 50, 22)
            manBtn:SetPoint("LEFT", manEdit, "RIGHT", 6, 0)
            manBtn:SetScript("OnClick", function()
                local id = tonumber(manEdit:GetText())
                if not id then return end
                local store = BH.BuffSounds()
                store[id] = store[id] or { channel = "Master" }
                manEdit:SetText("")
                manEdit:ClearFocus()
                BH.SelectBuffSpell(id)
                BH:SaveSettings()
                BH:RefreshJustForKelTab()
            end)
            yOffset = yOffset - 30

            -- Editor for whichever icon is selected.
            local editor = CreateFrame("Frame", nil, content)
            editor:SetPoint("TOPLEFT", grid, "BOTTOMLEFT", 0, -40)
            editor:SetSize(372, 40)
            self.kelBuffEditor = editor
            -- The editor's height follows what the selected buff has turned
            -- on (the image options add rows), so it resizes this page itself
            -- after every rebuild -- sized once here, the new rows were cut off.
            self.kelBuffPage = content
            self:RebuildBuffSoundEditor()
            yOffset = yOffset - (editor:GetHeight() + 12)
        end
    end

    -- Sub-tab boundary.
    content:SetHeight(math.abs(yOffset) + 20)
    content = pages.deaths
    ns.Rows.currentSection = content.section
    yOffset = -14

    yOffset = ns.Settings.AddRows(KELERTS, "deaths", content, yOffset)

    content:SetHeight(math.abs(yOffset) + 20)
    ns.Rows.currentSection = nil

    -- Only ever read as "has this tab been built yet", so which page it points
    -- at does not matter -- but the first one is the honest answer, and leaving
    -- it as whatever `content` happened to be at the end of the function would
    -- silently follow any future re-ordering of the sub-tabs.
    self.kelTabContent = pages.alerts

    self:RefreshJustForKelTab()
end

function BH:RefreshJustForKelTab()
    -- Every edit in this tab routes back through here, so this is the one place
    -- that catches all of them. Deliberately ahead of the early return: the
    -- registrations must follow the settings even when the tab has never been
    -- built.
    self:RefreshAuraSoundRegistrations("Kelerts tab refresh")

    local content = self.kelTabContent
    if not content then return end

    -- The buff grid is spec- and talent-derived, so it has to be redrawn rather
    -- than left as it was built. This is the mistake the CDM sounds tab made:
    -- its grid was populated once at construction and never again, so a spec
    -- change left it showing spells the player no longer had.
    self:RebuildBuffSoundGrid()
    self:RebuildBuffSoundEditor()

    -- The lust alert is the only one left, so CurrentAlert() always resolves to
    -- it and there is no selector, name or trigger to keep in sync.
    local la = (BH.settings and CurrentAlert()) or {}

    if self.kelLustEnableCb   then self.kelLustEnableCb:SetChecked(la.enabled ~= false) end
    if self.kelLustTexEdit    then self.kelLustTexEdit:SetText(la.texture or "") end
    if self.kelLustFramesEdit then self.kelLustFramesEdit:SetText(tostring(la.frameCount or 0)) end
    if self.kelLustFpsEdit    then self.kelLustFpsEdit:SetText(tostring(la.fps or 10)) end
    if self.kelLustDurEdit    then self.kelLustDurEdit:SetText(tostring(la.duration or 5)) end
    if self.kelLustLoopCb     then self.kelLustLoopCb:SetChecked(la.loop ~= false) end
    if self.kelLustSndDrop              then self.kelLustSndDrop:SetSelectedValue(la.sound or "None") end
    if self.kelLustSndChannelDrop       then self.kelLustSndChannelDrop:SetSelectedValue(la.soundChannel or "Master") end
    if self.kelLustSndLoopCb            then self.kelLustSndLoopCb:SetChecked(la.soundLoop or false) end
    if self.kelLustSndLoopIntervalEdit  then self.kelLustSndLoopIntervalEdit:SetText(tostring(la.soundLoopInterval or 2.0)) end
    if self.kelLustRandomSoundCbs then
        local rs = la.randomSounds
        for soundName, cb in pairs(self.kelLustRandomSoundCbs) do
            cb:SetChecked(type(rs) == "table" and rs[soundName] or false)
        end
        if self.kelLustRandomSoundCount then self.kelLustRandomSoundCount() end
    end

    -- Alert frame controls
    -- The alert image's scale is described (KELERTS above) and refreshes
    -- itself; its opacity is part of the alert record, so it is synced here.
    if self.kelOpacitySlider then
        self.kelOpacitySlider:SetValue(math.floor(((la.opacity) or 1.0) * 100 + 0.5))
    end
    -- The M+ Death Tally rows are described (KELERTS above) and refresh
    -- themselves through Rows.

end


