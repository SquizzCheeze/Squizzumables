-- Core/Welcome.lua
-- The first-run greeting and the "what changed" note after an update.
--
-- One frame serves both: they differ only in their heading and their body, and
-- both are "say this once, then never again".
--
-- The notes below are deliberately a short highlight list rather than the full
-- changelog.txt. An addon cannot read its own text files at runtime, so
-- anything shown in game has to be duplicated in Lua -- and duplicating a
-- 200-line changelog would guarantee the copy rots. A handful of lines per
-- release is worth keeping in step by hand; the full history stays in
-- changelog.txt for anyone who wants it.

local addonName, ns = ...
ns.BH = ns.BH or {}
local BH = ns.BH

local SQ_COLORS = ns.SQ_COLORS
local CreateSQButton = ns.CreateSQButton
local ApplySQBackdrop = ns.ApplySQBackdrop

-- Highlights per version, newest first. Keyed by the .toc Version string.
local RELEASE_NOTES = {
    ["2.22"] = {
        "Minimap Buttons: new Bag Button option folds the bar into one bag button. Click it to open or close the bar.",
        "New companion addon, SquizzHood: neighbourhood endeavours for your friends, guild and public neighbourhoods. /sq hood opens it when installed.",
    },
    ["2.21"] = {
        "Ice Barrier and Soulstone icons dim in combat once the buff is up, even when you cast it mid-fight. Thanks to Xeptor for the report!",
        "New Show Cooldown option on both: a countdown on the icon, so you can see when a click will work.",
        "Clicking the Pet Dead, Ice Barrier and Soulstone icons out of combat works first time again.",
    },
    ["2.20"] = {
        "New Ice Barrier and Soulstone icons, and Hunters can click Pet Dead to revive: all three clickable in combat. Xeptor's work, thank you!",
        "Each of those icons has a slider for how visible it stays in combat while nothing is needed.",
        "Masque can skin the status icons.",
        "The PET DEAD text now shows everywhere, like the Pet Dead icon.",
        "Lust Timer emblems in their strong original colours, with Faction Crest as the default.",
    },
    ["2.19"] = {
        "WoW Forever Paladins: the Oath of Light button now swears it on your tank without you having to target them first.",
    },
    ["2.18"] = {
        "New Lust Timer (Kelerts > Lust Alert, off until ticked): your faction's emblem counting down Bloodlust, Heroism and the rest. Xeptor's idea, thank you!",
        "Hold Shift over a player for every Mythic+ dungeon this season: their best key and its score.",
        "Gold flasks and oils show their gold quality pip on the reminder buttons again.",
        "The random lust sound list is a short box with a filter, and our sounds show as \"SQ: ...\".",
        "Fixed \"secret string value\" errors piling up in dungeons while Short Channel Names or Coloured Timestamps were on.",
    },
    ["2.17"] = {
        "Auto repair: \"Guild funds first\" now really uses guild funds first.",
        "Reminder buttons: separate horizontal and vertical spacing, and Buttons per Row to wrap them into a grid.",
        "New reminders: Ice Barrier (Mage), Soulstone (Warlock, off until ticked) and No Pet for Warlocks.",
        "Text Reminders > Icons: Pet Dead and Exhaustion Timer icons you place in Edit Mode.",
        "Class reminder text style, and food/flask reminders that work in every game language.",
        "Most of this release was suggested by Xeptor. Thank you!",
    },
    ["2.16"] = {
        "Right-click Guild Invite works again: one click sends the invite.",
        "WoW Forever: consumable reminders now default to 5 minutes before they run out.",
        "WoW Forever Paladins: an Oath of Light reminder that swears it on your tank.",
        "Item Bars: new Healthstones group, and weapon oils and stones sort into their own group again.",
    },
    ["2.15"] = {
        "WoW Forever: add your own class buffs by spell ID (Class Buffs > Your Own Buffs).",
        "WoW Forever Mages: Frost, Ice and Mage Armor reminders, and Dampen Magic (off until ticked).",
    },
    ["2.14"] = {
        "WoW Forever flight map: estimated flight times now follow the real flight paths.",
        "Objective Tracker skin: Blizzard's header art no longer shows on retail.",
        "Retail talents: fixed an error that left talents and the spellbook partly unskinned.",
        "Retail profession book: skinned again after 12.1.7, no round icon borders, and draggable.",
    },
    ["2.13"] = {
        "WoW Forever: a bigger flight map you can resize, zoom and drag, with flight times, a flight timer bar, and undiscovered and the other faction's flight points (Options > Flight Map).",
        "WoW Forever: your flight points on the world map.",
        "Works alongside Zygor Guides: its flight destination is ringed on the map.",
    },
    ["2.12"] = {
        "Ready for patch 12.1.7.",
        "Action bars: the Cooldown Numbers setting now applies, so countdowns show on WoW Forever too.",
        "Skins: the chosen quest reward's edge sits round the reward, and toasts lose the last of Blizzard's art.",
    },
    ["2.11"] = {
        "Minimap > Dungeon View: in dungeons with no map (all of them on WoW Forever), your map key can open the live minimap large in the middle of the screen. Off by default.",
        "World Map (WoW Forever): zones show their level range and the fishing skill they need when you hover them, coloured for you.",
        "BugSack's window is skinned, and a toast error with the Alerts skin is fixed.",
    },
    ["2.10"] = {
        "Chat: leaving or joining a channel shows the channel's name again with Short Channel Names on.",
    },
    ["2.9"] = {
        "Fixes for the new sections: flight master map, minimap button icons, the Friends window skin, and two error messages (tooltip mount line, window skins).",
    },
    ["2.8"] = {
        "Big update: new optional sections for action bars, chat, data texts, buffs and debuffs, tooltip, minimap and minimap buttons, item bars, quest and map extras, and dark flat skins for Blizzard's windows.",
        "Every new section is OFF until you switch it on, so nothing changes until you choose it.",
        "Blizzard's windows can now be dragged to move them, and can remember where you left them (Skins page).",
        "Please note: the new sections have not been fully tested yet, so some bugs may show up. Bug reports are very welcome.",
    },
    ["2.7"] = {
        "Four new bundled sounds: Defensives, Herding Cats, Herding Cats 2 and Kelli Flailing.",
    },
    ["2.6"] = {
        "Two new bundled sounds: Nori and SQUIZZ! From Upsidedownland.",
    },
    ["2.5"] = {
        "The lust song no longer replays after a /reload or a loading screen while you still have Sated or Exhaustion.",
        "WoW Forever: Hunter aspects are class buffs. While none is up, each one you know gets a button.",
        "WoW Forever: the No Pet reminder waits until you have learned Call Pet.",
    },
    ["2.4"] = {
        "Three new bundled sounds, each 40 seconds to match Bloodlust: The Ducky of the Opera, For Ducky, Every Song Is Sung and He Started It.",
    },
    ["2.3"] = {
        "Now runs on WoW Forever as well as retail, with Forever's food, flasks, weapon oils and class buffs.",
        "On Forever, buttons cast your highest rank and stay hidden until you have learned the spell. Rogue poisons appear with the weapon oils.",
    },
    ["2.2"] = {
        "New: Rotation Helper (Cooldowns > Rotation Helper) - Blizzard's suggested next spell on an icon you can place anywhere, with a Ready Now row beside it.",
        "New: Low Health Glow on Cooldown Manager and custom groups (Behaviour tab) - tick the icons that should glow while your health is low and they are ready to use. Works in combat.",
        "Fixed: potions and Healthstones from Blizzard's Cooldown Manager now show on your groups, with your item's own icon, while you carry one.",
        "The NO PET reminder shows PET DEAD for a dead pet, and text reminders now sit behind Blizzard's windows.",
    },
    ["2.1"] = {
        "The options window is now shared with SquizzFrames, and /squizz opens one window for both addons when you have both: search covers both, and Edit Mode moves both addons' frames at once.",
        "/sq on its own opens the options window (/sq help lists the commands).",
        "One theme for both addons: picking a preset in either changes both, and it is saved for your whole account.",
        "Class buff buttons (Arcane Intellect, Skyfury, Earth Shield, poisons and the rest) now show during a Mythic+ key, out of combat.",
        "Fixed: pet buttons were missing inside a Mythic+ key. Hunters also get a Revive Pet button when the pet has died.",
        "Fixed: a group buff button could stay on screen after you had the buff, with an \"Unknown macro option: buff\" error.",
        "In Blizzard's Edit Mode, the Buffs groups show sample icons and Blizzard's own cooldown bars move fully off screen.",
    },
    -- 2.0 (design doc "Moving from 1.x"): the new look, the grouped sidebar,
    -- themes, Edit Mode and setup, pointing at the theme picker.
    ["2.0"] = {
        "A new look. Pick a theme at the top of Settings - Squizz Gold, Dark Glass, Class Colour, Rainbow or Minimal - and it restyles this window and every Squizzumables frame. Your old class-colour choice carried over.",
        "The options window is grouped - Reminders, Cooldowns, Alerts, Group, Fun, General - with a live preview beside your settings on most pages, and every setting is in the search.",
        "One Edit Mode: Unlock Frames, or the game's own Edit Mode, gives every frame the same named box. Click one to select it, nudge it with the arrow keys, and its settings open beside it.",
        "Your class reminder (Beacon, Earth Shield, Symbiotic or No Pet) is now one frame, kept where you had it. Repair has its own tab.",
        "Setup: pick your role, tick the extras you want, place your frames and choose a theme. Run Setup below, or /sq setup any time.",
        "CDM Alerts (Kelerts): your buffs and cooldowns in one grid, one editor, and cooldowns can show an image too. Buff sounds you had on CDM Sounds moved there for you.",
        "Fixed: every reminder button could pop up at once when the game stopped letting addons see your buffs (seen in the new labyrinth). They now keep showing what they last knew.",
    },
    ["1.99"] = {
        "Fixed: protected-function errors after a /reload in the new labyrinth, a Mythic+ key, a boss or a PvP match, and buff sounds that could all stop there. They now wait until you leave or it ends, and the ones you had keep playing.",
    },
    ["1.98"] = {
        "Shark Bite (Cursor > Trail): left-click and a shark surfaces under your cursor, chomps over it and sinks back with a splash. Just for fun. And a Sharks trail style to go with it.",
        "The M+ Death Tally now counts a Holy Priest's death taken by Spirit of Redemption.",
    },
    ["1.97"] = {
        "Buff Alerts: buffs that share a name each get their own icon, and \"Also show for\" merges the ones that belong together into one (like Howl of the Pack Leader's three beasts).",
        "Buff images placed round your character now sit behind the spellbook, map and other windows.",
    },
    ["1.96"] = {
        "Mouse cursor: the rings stay on the cursor after you turn the camera with the right mouse button.",
        "Buff images can build up with stacks (Reveal by Stacks): the ( ) arcs can show one side per stack of a two-stack buff.",
        "Hide all of Blizzard's spell alerts with one tick, in Kelerts' Buff Alerts.",
    },
    ["1.95"] = {
        "Border Inside Icon (CDM, Appearance): draw the icon border over the icon's edge instead of outside it, so bars matched to a group's width line up exactly.",
        "Buff images (Kelerts, Buff Alerts): any of your buffs can show its own image - a coloured screen edge glow, animated flames round the screen or framing your character, or your own texture or animation - for as long as it's up, in combat too.",
        "Frame your character: flame, lightning and frost arcs, a beating heart, an arcane orbit, angel wings, a shield bubble, a sunburst or a rune circle. Buff Alerts now lists every buff your Cooldown Manager tracks, and an image replaces Blizzard's own spell alert art for that buff.",
    },
    ["1.94"] = {
        "Charge counts on your cooldown icons now stay visible in combat and update as soon as you spend or regain a charge.",
        "Every CDM group's Text settings now let you colour and size the cooldown countdown and colour the charge number.",
        "Cursor trail: stars, hearts, diamonds, ducks or your own texture, a colour palette that flows or runs head to tail, plus stretch, offset and glow options.",
    },
    ["1.93"] = {
        "Mouse cursor rings: a dot, a ring, and your global cooldown and cast filling round the cursor, in class colour, your own colour or a rainbow. Turn it on in the new Cursor page.",
        "An optional trail behind the cursor, rainbow by default: pick its style (Sparkle drifts and twinkles like sparks), how long it lingers, how much it shrinks and how dense it is. Click Burst throws particles out on a left click.",
        "The ring can warn you on low health, going amber then red, and take a different colour in combat. Shake the mouse to find the cursor in a busy fight.",
    },
    ["1.92"] = {
        "Your feast message and callouts can include {name} (the character sending it) and {zone} (where you are), so one message reads right on every character. The feast message also takes {feast}.",
        "A spell can show in two groups at once: pick \"Also in\" under its group in the CDM's Custom Icons list. The copy shows the cooldown, glow and tints; Show While Active stays on the original.",
        "The bag reminder warns when you're running low (\"LOW ON FLASK (1 LEFT)\"), not only when you're out. Set how low in Text Reminders > Bags.",
    },
    ["1.91"] = {
        "Unlock mode has an alignment grid in your class colour, with a toolbar to dim or hide it and to turn Snap on - the same grid SquizzFrames uses.",
        "With Snap on, a dragged frame's centre snaps to the screen's centre lines and its edges to the screen edges and the nearest other frame or cooldown group.",
        "The lust alert no longer replays for a lust that already happened - after leaving a dungeon, a /reload or a zone change while you still have Sated or Exhaustion. It plays only when the debuff has just been applied.",
        "\"Loop sound\" now warns that it is for short sounds only: looping a long track stacks copies of it and can get sounds cut off in busy fights.",
    },
    ["1.90"] = {
        "Fixed \"Show While Active\" showing an ability's cooldown instead of its duration on some Essential and Utility icons (Sentinel and the Vile Vial of Volatile Venom among them) while the glow still worked.",
        "Cooldown groups can anchor to other addons' frames - SquizzFrames' cast bars, unit frames and resource bar are listed, or type any frame's name (/fstack shows it).",
        "Every slider's number can be clicked and typed into for an exact value.",
        "Smoother in combat and in groups: the Cooldown Manager no longer repeats its update several times per aura change, and the reminder buttons no longer rebuild every time an enemy's auras change.",
    },
    ["1.89"] = {
        "Your own sounds now go in their own folder, Interface\\AddOns\\SquizzumablesMedia\\Sounds\\, which addon updates never touch - the old folder was emptied by every update.",
        "Adding a sound is easier: type the filename, press Test to hear it, then Add. MP3 works as well as OGG, the name fills itself in, and every custom sound has a play button. There's a new bundled sound too: Chemical X.",
        "The CDM settings (the tab formerly called Cooldowns) show a true-size live preview of every group, with a button straight to Blizzard's Cooldown Manager settings. Custom Icons groups now use the same sub-tabs as Essential and Utility.",
        "Fixed moving a spell from Essential or Utility into a custom group leaving a gap behind, and the Buffs group ignoring its Orientation setting.",
    },
    ["1.88"] = {
        "The proc glow on cooldown icons can be coloured now, per group - \"Proc Glow Colour\", beside the Proc Glow tick. It defaults to the gold of the game's own glow, so nothing changes until you pick a colour.",
        "Square icons used to get the game's own glow art, a fixed gold nothing could recolour. Square now has glow art of this addon's own, like the round and shield shapes already had, so the colour applies whatever shape a group uses.",
        "\"Proc Glow\" and \"Dim When Unusable\" no longer appear on the Buffs and Buff Bars groups, where they never did anything.",
    },
    ["1.87"] = {
        "Trinkets in Essential and Utility show their cooldown properly again - the swipe, the countdown, and greying out while on cooldown, going back to full colour the moment it ends.",
        "\"Show While Active\" now works for trinkets too: while a trinket's buff is up, its icon shows the buff and glows.",
        "\"Show While Active\" is no longer offered on the Buffs and Buff Bars groups, where it never did anything. Turn it on in Essential or Utility instead.",
    },
    ["1.86"] = {
        "Essential and Utility icons can now show an ability while it is RUNNING, not only while it is on cooldown. Avenging Wrath and the like count down how long is left of the buff, stay at full colour, and glow differently from a proc. The real cooldown takes over the moment it ends.",
        "It is \"Show While Active\", beside Glow On Ready in a group's settings, and off by default. Its glow has its own colour setting, so it does not have to look like the proc glow. Only a buff that lands on YOU counts - which is what keeps something like Lay on Hands with Empyreal Ward showing its cooldown rather than a few seconds of sweep.",
        "It keeps working in combat, where a buff's remaining time is secret and cannot be read or copied. The active display is a real aura handed to the game's own aura engine, which draws the icon, swipe and countdown itself and shows it only while the buff is up - the same way tracked buff bars have worked since V1.76.",
        "Each group's settings are now split into sections - Layout, Appearance, Text, Behaviour, Visibility - instead of one column of about fifty controls. Nothing was removed; it was only that finding anything meant scrolling past everything else.",
    },
    ["1.85"] = {
        "Tracked buffs drawn on Blizzard's own frames now take your group's icon shape, zoom and swipe. A buff row could previously come out half round and half square, depending on which icons this addon could draw itself.",
        "Icon Zoom now works on the buff groups. It only ever reached this addon's own icons, so on a group showing Blizzard's frames the slider did nothing.",
        "Fixed a tracked buff vanishing instead of being drawn - Bone Shield on a Death Knight, which is both a buff and a cooldown, was the reported case. Blizzard's own frame is now used whenever there is nothing of ours to put in the slot.",
        "Buff groups no longer wait for this addon to recognise a buff before showing the game's own. A group that had never been handed one of our entries never looked at the game's list at all.",
    },
    ["1.84"] = {
        "Reminder buttons for poisons, oils, flasks and food now clear the moment you apply them, instead of lingering for several seconds.",
        "Weapon enchants like rogue poisons and oils put no buff on you and consume nothing from your bags, so nothing was telling the addon they had been applied - the reminder only cleared when some unrelated event happened along. That is why it felt quick in a group and slow on your own.",
    },
    ["1.83"] = {
        "Fixed creating a new profile doing nothing -- typing a name and clicking Create left no profile behind. The game changed how these popup windows hand over what you typed, so the name never arrived. Pressing Enter in the box was broken the same way.",
    },
    ["1.82"] = {
        "Tracked buff bars for ground effects -- Consecration, Death and Decay -- now use this addon's own bar instead of Blizzard's. They stood out in a row of bars with the wrong look, no border and no spacing, because a ground effect puts no buff on you for a bar of ours to attach to.",
        "Buff bar placeholders (\"Always Show Buffs\") now draw their border, so a row mixing held slots and live buffs looks the same throughout.",
    },
    ["1.81"] = {
        "Fixed a spell that a talent replaces never showing its cooldown on the Cooldown Manager -- it stayed lit with no countdown text while the spellbook had it on cooldown. Lay on Hands with Empyreal Ward is one such spell.",
        "Fixed a tracked cooldown briefly showing a buff's duration instead of its own cooldown. Cooldown icons now always show their cooldown; the Buffs and Buff Bars groups are what track the buff itself.",
    },
    ["1.80"] = {
        "Cooldown Manager Spacing now goes negative, so shaped icons -- the shield especially -- can be overlapped until they touch. A shape leaves empty space inside its own icon, so at a spacing of 0 there is still a visible gap.",
        "Fixed a second copy of a tracked buff bar flickering behind Blizzard's own cooldown bars, most visible on a buff that is only up while you are moving.",
        "/rl now reloads your interface, the same as /reload. It is only claimed if no other addon already provides it.",
    },
    ["1.79"] = {
        "When Squizzumables updates at the same time as SquizzFrames or Avatar Continued, their update notes now appear one after another instead of on top of each other.",
    },
    ["1.78"] = {
        "Fixed Cooldown Manager glows drawing on top of the world map. They still draw above anything sitting next to them, but the map, bags and other windows now cover them again.",
        "Rogue poison reminders now know how many poisons you can carry: Assassination is reminded until both Lethal poisons are on, and Dragon-Tempered Blades adds a second Non-Lethal. One poison of a kind used to count as done.",
        "A poison running low now brings up only its own button instead of every poison of that kind.",
        "Reminder buttons can now take an icon shape -- Round, Diamond, Hexagon, Shield, Heart or Star -- under Appearance, the same shapes as the Cooldown Manager.",
        "Reminder button glows now play the game's proc animation, the one the Cooldown Manager uses, shaped to match the icon. Glow Style under Misc switches back to the pulsing ring.",
    },
    ["1.77"] = {
        "Fixed the Cooldown Manager disappearing in the middle of a fight when someone joined or left your group. It stayed gone until combat ended.",
        "The cause: the game announces a group member's spec with the same event as your own, and every one of those was treated as you changing spec.",
    },
    ["1.76"] = {
        "Unlock mode now previews your Cooldown Manager groups, so you can see how the icons will sit while you move them.",
        "Groups set to show only in combat, only in instances or only with a target used to be an invisible box in unlock mode. They now show in full, and each label says when the group really appears.",
        "Hide Until Active groups show every icon while unlocked, and the Buffs and Buff Bars groups fill in a sample for each tracked buff that is not up.",
        "Always Show Buffs on the Buff Bars group now draws proper bars with the spell's icon and name, instead of a stretched icon.",
        "New Cooldown Manager icon shapes: Diamond, Hexagon, Shield, Heart and Star. Pick one under Icon Shape on any group; the cooldown sweep and border follow the shape.",
        "Round icons now get a round cooldown sweep and a round border instead of square ones.",
        "On shaped icons the proc glow and Glow When Ready follow the shape as well: the game's glow animation, redrawn in each shape and in your glow colour.",
        "Cooldown Manager glows now draw on top of neighbouring frames instead of being cut off by the border of a bar sitting right next to them.",
        "Tracked buffs and buff bars are now drawn by this addon, so your group's border, zoom, shape, background and text settings apply to them, and the sweep and timers still work in combat. \"Draw Buffs Ourselves\" on the Cooldown Manager page switches back to Blizzard's frames.",
        "The Cooldowns settings page now has a sub-tab for each group -- Essential, Utility, Buffs and Buff Bars -- instead of one long scroll.",
    },
    ["1.75"] = {
        "Removed the Co-Tank tracker. It never rendered its icons, and it has been rebuilt in SquizzFrames, which already drives raid frame auras through the same game feature.",
        "Its settings are gone from the Raid Tools page. Nothing else is affected.",
    },
    ["1.74"] = {
        "Tracked buff bars now have a Cooldown Manager group of their own, \"Buff Bars\", drawn as bars the way Blizzard draws them.",
        "They used to be folded in with the buff icons, which squeezed each bar into an icon-sized square and left its name and timer unreadable.",
        "The new group has its own position and its own Bar Width and Bar Height sliders, and moves to sit below Buffs by default. Drag it wherever you like in unlock mode.",
        "Fixed Cooldown Manager groups with nothing currently active having no green drag zone in unlock mode, so there was no way to position them at all.",
        "Fixed dragging a Cooldown Manager group saving the wrong position, so it jumped somewhere else as soon as anything rebuilt it. Drag a group anywhere and it now stays there.",
    },
    ["1.73"] = {
        "Fixed this addon breaking Blizzard's own Cooldown Manager. The errors came from Blizzard's code and named Squizzumables, and in back-to-back keys ran to thousands per run, surviving reloads.",
        "The cause was how 1.70 read your Cooldown Manager filter: asking Blizzard for that list runs their settings code inside this addon, which permanently marks their cooldown data as addon-touched and locks their own code out of it.",
        "The Essential and Utility groups still follow your filter, in your order, trinkets included \226\128\148 nothing changes on screen. Blizzard's bars had already worked the list out and left the answer on their icons, so it is read from there now instead of asked for.",
        "Editing Blizzard's Cooldown Manager options still updates these groups without a reload, now within about two seconds rather than instantly. That is a deliberate trade for keeping well clear of the code that caused all of this.",
        "Also fixed a second, quieter route to the same damage: this addon listened on one of Blizzard's internal notifications, which left our mark on everything else listening for it, their Cooldown Manager included.",
    },
    ["1.72"] = {
        "The settings menus no longer scroll most of a page per notch of the mouse wheel. A click now moves about one option row.",
        "New \"Grey Out On Cooldown\" tick for Cooldown Manager groups, dimming an icon while its ability is on cooldown the way Blizzard's own bars do.",
        "Fixed this addon breaking Blizzard's own tracked-buff alerts. It kept per-frame notes on Blizzard's frames, which tainted them, and 12.1 made that fatal: their aura handler could no longer read its own data. Those notes live in our own table now.",
    },
    ["1.71"] = {
        "New Co-Tank tracker under Raid Tools: the other tank's debuffs and stack counts in a movable frame. The game draws the icons itself, which is the only way it can keep working in a raid or key.",
        "The Raid Tools, Reminders and Kelerts pages now have sub-tabs across the top, so each is a screenful rather than one long scroll. Search jumps straight to the right sub-tab.",
        "New Target Distance readout under Raid Tools: roughly how far away your target is, as movable on-screen text, with your choice of format, size, colour and alignment.",
        "It reads as a band like \"30-35\" because the game lets addons ask whether a spell would reach, but never how far away something is \226\128\148 so the distance is narrowed down rather than measured.",
        "Fixed a spell removed by a talent change disappearing from the Cooldown Manager and then coming back a second later, with the group never closing up around the gap.",
        "Fixed the Cooldown Manager not updating on a spec or talent change until you reloaded \226\128\148 a 1.70 regression, where two rebuild timers raced and the change check could miss a talent swap entirely.",
        "The update notes you are reading now scroll, so a long set no longer runs off the bottom of the box with the last few bullets unreachable.",
    },
    ["1.70"] = {
        "The Essential and Utility groups now follow your Blizzard Cooldown Manager filter \226\128\148 hide or move a spell there and these groups match, instead of listing every cooldown your class has.",
        "They follow the order you arranged there too, and update the moment you change it rather than waiting for a reload.",
        "Trinkets and other equipment cooldowns now work: drag one into Essential or Utility in Blizzard's options and it shows up here as well.",
        "Cooldown icons now show the game's own proc glow when an ability lights up, the same animation you get on your action bars.",
        "Cooldown icons are now coloured by whether you can cast them \226\128\148 dimmed when unusable, blue when you lack the power, red when out of range \226\128\148 exactly as Blizzard's bars do it.",
        "The Custom Icons list still offers every cooldown, including ones you have hidden on Blizzard's bars, so you can still put one in a group of your own.",
        "Cooldown Manager groups are now part of your profile and shared across every spec and character using it \226\128\148 set them up once on Default, and make a new profile when you want a different layout.",
        "Your existing layout carries over, and profile export strings now include it, so a shared profile sets up the other person's groups too.",
    },
    ["1.69"] = {
        "The Cooldown Manager has had a big pass. Essential, Utility and Buffs are now standard groups that fill themselves \226\128\148 no need to build your own before anything appears.",
        "Style each group: border thickness and colour (or class colour), icon zoom, round or square icons, a panel behind the whole row, and keybind, charge and cooldown text you can place anywhere on the icon.",
        "Groups can hide while mounted, in housing, outside instances or without a target, and can be anchored to each other so a stack moves as one.",
        "Tracked buffs now use the game's own icons, so their swipes and timers keep working in combat. \"Always Show Buffs\" keeps a dimmed placeholder for ones that are not up.",
        "New option to hide Blizzard's own cooldown bars, and other addons can anchor to a group \226\128\148 each one shows its frame name in the settings.",
        "Making your own groups has moved to a new Custom Icons tab, leaving the Cooldowns tab for the Cooldown Manager itself.",
        "Fixed a Cooldown Manager error that could fire in combat, when reading a buff's duration or stacks while the game was hiding aura data.",
        "The Earth Shield reminder no longer fires in delves and follower dungeons, and now checks whether you actually have Elemental Orbit instead of guessing.",
    },
    ["1.68"] = {
        "The Just For Kel alert image is now click-through \226\128\148 it no longer swallows clicks while it is on screen.",
        "Position it with Unlock Frames, like every other frame. The separate lock checkbox has been removed.",
        "Fixed the alert image staying undraggable after using Lock All Frames.",
    },
    ["1.67"] = {
        "Rite of Sanctification and Rite of Adjuration now show for Protection Paladins, not just Holy.",
        "Weapon oil buttons step aside for any Lightsmith Rite, so the two no longer fight over the main-hand slot.",
        "Buff sounds now retry when the game refuses to register them, instead of staying off until you relog.",
    },
    ["1.66"] = {
        "Buff sounds now register correctly when you add or change one during combat \226\128\148 those were being dropped until a reload.",
        "The Mythic+ callout bug turned out to be another addon tainting chat, not this one \226\128\148 removing it fixes them.",
    },
    ["1.65"] = {
        "Reverted the 1.64 callout change \226\128\148 it broke callouts in Mythic+ for setups where they had been working.",
    },
    ["1.64"] = {
        "Fixed dungeon callout buttons doing nothing when clicked in Mythic+.",
        "Fixed buff sounds switching themselves off when the settings were opened with /sq config.",
        "Say and Yell removed from callouts \226\128\148 the game blocks addons from using them in instances.",
    },
    ["1.63"] = {
        "Dungeon callouts now use a dropdown \226\128\148 pick a dungeon, see only its callouts.",
        "This season's Mythic+ dungeons are listed already, so you can write callouts without travelling.",
        "Raids and older dungeons join the list the first time you zone into them.",
    },
    ["1.62"] = {
        "New Buff Sounds grid under Kelerts: your spec's own buffs, a sound when each lands or drops \226\128\148 and these fire in combat.",
        "The lust alert is unchanged. Your other Kelerts moved into the grid, keeping their sounds.",
        "Cooldown Manager sound alerts now follow spec and talent changes without a reload.",
        "The Cooldowns settings tab rebuilds on a spec change instead of showing the old spec.",
    },
    ["1.61"] = {
        "The per-item \"Min\" minutes box now saves when you click away, not only when you press Enter.",
        "Click into a \"Min\" box and scroll to adjust it (Shift for 5 at a time).",
        "Every settings text box redrawn in the addon's own square-bordered style.",
    },
    ["1.60"] = {
        "Cooldown Manager sound alerts now work in combat, including \"when available\".",
        "Death Knights and augment runes are now tracked; healthstones too.",
        "New \"Show in\" settings: choose which content the reminders appear in.",
        "The four \"nothing in bags\" reminders are now one frame.",
        "Settings redesigned: sidebar, search, tooltips on every option.",
        "Reminders that matter mid-fight no longer vanish when combat starts.",
        "Kelerts: add your own, on any buff or debuff you name.",
    },
}

local function CurrentVersion()
    return (C_AddOns and C_AddOns.GetAddOnMetadata
        and C_AddOns.GetAddOnMetadata(addonName, "Version")) or "?"
end

local frame

-- ONE UPDATE NOTE AT A TIME, across all of the Squizz addons.
--
-- SquizzFrames, Squizzumables and Avatar Continued each carry a copy of this
-- window, and the copies were identical: same size, same spot, same DIALOG
-- strata, same frame level. Frames that tie on strata and level have no defined
-- draw order, so when two of them updated at the same login their notes drew
-- through each other and flickered as the order flipped.
--
-- The queue lives in _G and is created by whichever addon loads first. Notes
-- that come due at login wait behind one already on screen and appear when it
-- closes; notes opened by hand (/sq notes) show straight away, on top.
--
-- KEEP THIS BLOCK IDENTICAL IN ALL THREE ADDONS. They share the table, so its
-- shape is an interface between them.
local NotesQueue = _G.SquizzNotesQueue or { pending = {} }
_G.SquizzNotesQueue = NotesQueue

local function PresentNotes(f, queued)
    local active = NotesQueue.active
    if queued and active and active ~= f and active:IsShown() then
        for _, waiting in ipairs(NotesQueue.pending) do
            if waiting == f then return end
        end
        table.insert(NotesQueue.pending, f)
        return
    end
    NotesQueue.active = f
    f:Show()
    f:Raise()
end

local function OnNotesHidden(f)
    if NotesQueue.active ~= f then return end
    NotesQueue.active = nil
    local nextFrame = table.remove(NotesQueue.pending, 1)
    if nextFrame then
        PresentNotes(nextFrame, false)
    end
end

-- Narrower than the old 424 by the width of the scroll bar, so a long note is
-- not drawn underneath it.
local BODY_WIDTH = 404

local function BuildFrame()
    if frame then return frame end

    frame = CreateFrame("Frame", "SquizzumablesWelcome", UIParent, "BackdropTemplate")
    frame:SetSize(460, 320)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    frame:SetFrameStrata("DIALOG")
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:Hide()
    -- Clicking a notes window brings it in front of any other one, and closing
    -- it lets the next queued note through (see NotesQueue).
    frame:SetToplevel(true)
    frame:HookScript("OnHide", OnNotesHidden)
    ApplySQBackdrop(frame)

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", frame, "TOPLEFT", 18, -16)
    frame.title = title

    -- The notes scroll.
    --
    -- They used to be one FontString anchored under the title on a fixed 320
    -- tall frame, which silently relied on every release having few enough
    -- bullets to fit. 1.70 had eight and the text ran underneath the buttons and
    -- off the bottom of the frame -- the last three bullets were unreadable and
    -- there was no way to get at them. Nothing warns you when this happens; the
    -- text simply draws outside its parent.
    --
    -- Bounded between the title and the buttons rather than sized to the text,
    -- so however long a future release's notes are the frame stays the same size
    -- and the buttons stay reachable.
    local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    ns.TuneScrollStep(scroll)
    scroll:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -12)
    -- -22 for the scroll bar gutter, matching every other scroller in the addon.
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -22, 52)
    frame.scroll = scroll

    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(BODY_WIDTH, 1)
    scroll:SetScrollChild(content)
    frame.content = content

    local body = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    body:SetPoint("TOPLEFT", content, "TOPLEFT", 0, 0)
    body:SetWidth(BODY_WIDTH)
    body:SetJustifyH("LEFT")
    body:SetJustifyV("TOP")
    body:SetSpacing(4)
    body:SetTextColor(SQ_COLORS.textDim[1], SQ_COLORS.textDim[2], SQ_COLORS.textDim[3])
    frame.body = body

    local settingsBtn = CreateSQButton(frame, "Open Settings", 130, 26)
    settingsBtn:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 18, 16)
    settingsBtn:SetScript("OnClick", function()
        frame:Hide()
        BH:CreateOptionsPanel()
    end)

    -- 2.0: players who update are not sent through setup, but are offered it
    -- (user decision 2026-10-15, design doc "Moving from 1.x").
    local setupBtn = CreateSQButton(frame, "Run Setup", 110, 26)
    setupBtn:SetPoint("LEFT", settingsBtn, "RIGHT", 8, 0)
    setupBtn:SetScript("OnClick", function()
        frame:Hide()
        if BH.ShowSetup then BH.ShowSetup() end
    end)
    ns.Rows.AddTooltip(setupBtn, "Run Setup",
        "Pick your role and the extras that go with it, place your frames and choose a theme. "
     .. "Every step can be skipped. /sq setup runs it any time.")

    local closeBtn = CreateSQButton(frame, "Close", 90, 26)
    closeBtn:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -18, 16)
    closeBtn:SetScript("OnClick", function() frame:Hide() end)

    return frame
end

-- queued: true for the automatic login note, which waits its turn behind
-- another addon's note; false/nil when opened by hand.
local function Show(titleText, bodyText, queued)
    local f = BuildFrame()
    f.title:SetText(titleText)
    f.body:SetText(bodyText)

    -- Size the scroll child to the text, after SetText so the height is the
    -- wrapped height rather than the pre-layout one. Without this the child
    -- keeps its placeholder height of 1 and the scroll frame decides there is
    -- nothing to scroll, which looks exactly like the overflow bug it replaced.
    f.content:SetHeight(math.max(1, f.body:GetStringHeight() + 4))

    -- Back to the top: the frame is reused, so re-opening it through /sq notes
    -- would otherwise restore wherever the last read was left.
    f.scroll:SetVerticalScroll(0)

    PresentNotes(f, queued)
end

--- The greeting for someone who has never run the addon.
--
-- No preset to apply: the shipped defaults *are* the sensible preset, and the
-- addon reads the player's class itself. So this explains what will happen and
-- points at the settings, rather than asking questions whose answers it can
-- already work out.
local function ShowFirstRun(queued)
    local _, class = UnitClass("player")
    local className = (BH.CLASS_NAMES and BH.CLASS_NAMES[class]) or class or "your class"

    Show("Welcome to Squizzumables",
        "Squizzumables reminds you about the things that are easy to forget: food, flasks, "
     .. "weapon oils, augment runes, healthstones and your class buffs.\n\n"
     .. "It has picked up that you are playing a " .. className .. " and will watch the buffs "
     .. "that go with it. Reminders appear in dungeons, raids and delves -- not out in the "
     .. "world -- and each one is a button you can click to fix the problem.\n\n"
     .. "Nothing needs configuring to start. When you do want to change something, everything "
     .. "is under /sq, or the minimap button, and there is a search box at the top.", queued)
end

--- The note after updating.
local function ShowUpdated(version, queued)
    local notes = RELEASE_NOTES[version]
    local body = "Squizzumables has been updated to " .. version .. ".\n\n"
    if notes then
        for _, line in ipairs(notes) do
            body = body .. "- " .. line .. "\n"
        end
        body = body .. "\nThe full changelog is in changelog.txt in the addon folder."
    else
        body = body .. "See changelog.txt in the addon folder for what changed."
    end
    Show("Squizzumables updated", body, queued)
end

-- Decide which, if either, to show.
--
-- Deliberately not tied to LoadSettings: this reads its own key straight off
-- SquizzumablesDB, so it cannot be confused by a profile switch, and a player
-- who resets their settings does not get greeted again.
local function CheckVersion()
    if not SquizzumablesDB then return end
    local version = CurrentVersion()
    local seen = SquizzumablesDB.lastSeenVersion

    if seen == nil then
        -- No record at all. Distinguish a genuinely new install from an upgrade
        -- of a version that predates this file. BH.freshInstall is decided at
        -- the top of LoadSettings, before it creates anything; testing for saved
        -- settings here, four seconds after login, always found the ones
        -- LoadSettings had just made, so the greeting never showed.
        if not BH.freshInstall then
            ShowUpdated(version, true)
        elseif BH.ShowSetup then
            -- 2.0: a new install gets setup (UI/Setup.lua) in place of the
            -- greeting; it says the same things and lets them be acted on.
            BH.ShowSetup(true)
        else
            ShowFirstRun(true)
        end
    elseif seen ~= version then
        ShowUpdated(version, true)
    end

    SquizzumablesDB.lastSeenVersion = version
end

-- After PLAYER_LOGIN so settings exist, and on a short delay so the greeting
-- does not land in the middle of the loading screen.
local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function()
    C_Timer.After(4, CheckVersion)
end)

-- /sq notes re-opens the current release notes on demand.
BH.ShowReleaseNotes = function() ShowUpdated(CurrentVersion()) end
BH.ShowFirstRun = ShowFirstRun
-- The login notes queue, for UI/Setup.lua's window: shown in turn with the
-- other Squizz addons' notes, never drawn through one.
BH.PresentNotesFrame = PresentNotes
BH.NotesHidden = OnNotesHidden
