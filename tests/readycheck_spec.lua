--- Tests the ready check reminder, the red minimap icon and its tooltip.

local lu = require("luaunit")
local shaman = require("shaman")

TestReadyCheck = {}

local function Start(inRaid)
	local c, ns = shaman.Start(function(c)
		c.group = {
			{ first = "Thrainn", surname = "Mysticae", class = "SHAMAN", rank = 2, group = 1 },
			{ first = "Mira", surname = "Vale", class = "SHAMAN", group = 2 },
			{ first = "Bran", surname = "Holt", class = "MAGE", group = 3 },
		}
		c.inGroup, c.inRaid, c.me = true, inRaid ~= false, c.group[1]
	end)
	TotemMootReadyCheck = nil
	return c, ns
end

--- An encounter that Tremor counters.
local function WithTremor(ns)
	for _, encounter in pairs(ns.Encounters.byId) do
		if encounter.counters and encounter.counters.tremor then
			return encounter
		end
	end
end

local function Check(c)
	c:Fire("READY_CHECK", "raid1", 30)
	return TotemMootReadyCheck and TotemMootReadyCheck.shown and TotemMootReadyCheck.text.text_ or nil
end

function TestReadyCheck:testOffByDefault()
	local c, ns = Start()
	ns.Settings.account.encounter = WithTremor(ns).id
	lu.assertNil(Check(c))
	for _, frame in ipairs(c.frames) do
		lu.assertNil(frame.events.READY_CHECK)
	end
end

function TestReadyCheck:testBasicTotemsNeedNoEncounter()
	local c, ns = Start()
	ns.Options.Set("readyCheck", "essentials")
	local text = Check(c)
	for _, key in ipairs({ "windfury", "graceofair", "strength" }) do
		lu.assertStrContains(text, ns.Widgets.TotemLabel(key))
	end
	lu.assertNotStrContains(text, ns.Widgets.TotemLabel("manaspring"))

	ns.Group.Edit("Mira Vale", "air", "graceofair")
	ns.Group.Edit("Mira Vale", "earth", "strength")
	lu.assertStrContains(Check(c), "Windfury")
	ns.Group.Edit("Thrainn Mysticae", "fire", "flametongue")
	lu.assertNil(Check(c), "Flametongue takes the place of Windfury")
end

function TestReadyCheck:testListsOnlyWhatSomeoneCouldCover()
	local c, ns = Start()
	local encounter = WithTremor(ns)
	ns.Settings.account.encounter = encounter.id
	ns.Options.Set("readyCheck", "all")
	local text = Check(c)
	lu.assertStrContains(text, encounter.name)
	lu.assertStrContains(text, "Tremor")
	lu.assertStrContains(text, "Mana Spring Totem: groups 1, 2")
	lu.assertNotStrContains(text, "3", "nobody in group 3 could")
	lu.assertStrContains(text, "Tremor Totem: group 1", "the other shaman is needed for Strength of Earth")

	ns.Options.Set("readyCheck", "essentials")
	lu.assertStrContains(Check(c), "Windfury")
	lu.assertNotStrContains(Check(c), "Tremor", "useful, but not a basic totem")
	ns.Options.Set("readyCheck", "off")
	lu.assertFalse(TotemMootReadyCheck.shown)
end

function TestReadyCheck:testSaysNothingWhenAllIsWell()
	local c, ns = Start()
	local encounter = WithTremor(ns)
	ns.Settings.account.encounter = encounter.id
	ns.Options.Set("readyCheck", "all")
	lu.assertNotNil(Check(c))
	local group = ns.Group.Live()
	for _ = 1, 3 do
		local edits = {}
		for _, change in ipairs((ns.Suggest.Fill(encounter, group.roster, group.plan, group.known, ns.Group.CanEdit))) do
			edits[#edits + 1] = { name = change.shaman.name, element = change.element, key = change.to }
		end
		ns.Group.EditAll(edits)
	end
	lu.assertNil(Check(c))
end

function TestReadyCheck:testAnEncounterFromAnotherZoneIsNotChecked()
	local c, ns = Start()
	local encounter = WithTremor(ns)
	ns.Settings.account.encounter = encounter.id
	ns.Options.Set("readyCheck", "all")
	c.instance = encounter.zone.instance
	lu.assertStrContains(Check(c), "Tremor")
	c.instance = 1
	lu.assertNotStrContains(Check(c), "Tremor")
	lu.assertStrContains(Check(c), "Windfury", "these are needed everywhere")
	c.instance = nil
	lu.assertStrContains(Check(c), "Tremor", "outside, the raid may be on its way")
end

function TestReadyCheck:testWarningsInASmallGroup()
	local c, ns = Start(false)
	ns.Settings.account.encounter = 3349
	ns.Options.Set("readyCheck", "all")
	lu.assertNil(Check(c), "raid encounters don't matter here")
	ns.Group.Edit("Thrainn Mysticae", "earth", "strength")
	ns.Group.Edit("Mira Vale", "earth", "strength")
	lu.assertEquals(Check(c), ns.L.WARNINGS:format(2))
	c.queued = true
	c:Fire("GROUP_ROSTER_UPDATE")
	c:RunTimers()
	lu.assertNil(Check(c), "queued groups are left alone")
end

function TestReadyCheck:testUsesTheRealRaidWhileTheExampleIsShown()
	local c, ns = Start()
	ns.Options.Set("readyCheck", "all")
	local text = Check(c)
	SlashCmdList.TOTEMMOOT("test")
	lu.assertEquals(Check(c), text)
end

function TestReadyCheck:testClickingOpensTheBoard()
	local c, ns = Start()
	ns.Settings.account.encounter = 3349
	ns.Options.Set("readyCheck", "all")
	lu.assertNotNil(Check(c))
	TotemMootReadyCheck.scripts.OnClick(TotemMootReadyCheck)
	lu.assertTrue(TotemMootFrame:IsVisible())
	lu.assertEquals(TotemMootFrame.current, 1)
end

-------------------------------------------------------------------------------
-- Minimap icon
-------------------------------------------------------------------------------

--- True if the icon is red, after a roster update and the check that follows it.
local function IsRed(c)
	c:RunTimers()
	c:RunTimers()
	return TotemMootMinimapButton.alert.shown
end

local function TooltipLines()
	local lines = {}
	GameTooltip.AddLine = function(_, line)
		lines[#lines + 1] = line
	end
	TotemMootMinimapButton.scripts.OnEnter(TotemMootMinimapButton)
	return table.concat(lines, "\n")
end

--- Returns the lines of the tooltip above the help text, without icons.
local function MyTotems()
	local lines = {}
	local function Add(text)
		lines[#lines + 1] = (text:gsub("|T.-|t ", ""))
	end
	GameTooltip.AddLine = function(_, text)
		Add(text)
	end
	GameTooltip.AddDoubleLine = function(_, left, right)
		Add(left .. " = " .. right)
	end
	TotemMootMinimapButton.scripts.OnEnter(TotemMootMinimapButton)
	for index, line in ipairs(lines) do
		if line == " " then
			return { unpack(lines, 1, index - 1) }
		end
	end
	return {}
end

function TestReadyCheck:testTheTooltipListsTheShamansTotems()
	local c, ns = Start()
	local plan = ns.Group.Live().plan
	lu.assertEquals(MyTotems(), { "Air = Not Set", "Earth = Not Set", "Water = Not Set", "Fire = Not Set" })
	ns.Loadout.SetPick("air", "grounding")
	ns.Loadout.SetPick("water", "manaspring")
	c.forgotten[5675] = true
	c:Fire("SPELLS_CHANGED")
	c:RunTimers()
	plan:Set("Thrainn Mysticae", "earth", "strength", "Mira Vale", 1)
	ns.Group.Edit("Thrainn Mysticae", "fire", "searing")
	c.group[2].rank = 1
	c:Fire("GROUP_ROSTER_UPDATE")
	c:RunTimers()
	lu.assertEquals(MyTotems(), {
		"Grounding Totem = Your preference",
		"Strength of Earth Totem = By Mira",
		"Mana Spring Totem |cff999999(not learned)|r = Your preference",
		"Searing Totem = By you",
	})
	c.forgotten = {}
	c:Fire("SPELLS_CHANGED")
	c:RunTimers()

	plan:Set("Thrainn Mysticae", "water", ns.Assignments.OWN_CHOICE, "Mira Vale", 1)
	ns.Loadout.Move(4, 1)
	lu.assertEquals(MyTotems()[1], "Searing Totem = By you", "in the player's order")
	lu.assertEquals(MyTotems()[4], "Mana Spring Totem = Your preference")
end

function TestReadyCheck:testTheTooltipShowsWhatSomeoneTheyDoNotFollowAskedFor()
	local c, ns = Start()
	ns.Loadout.SetPick("air", "grounding")
	c.group[1].rank, c.group[2].rank = 0, 2
	c:Fire("GROUP_ROSTER_UPDATE")
	c:RunTimers()
	local plan = ns.Group.Live().plan
	plan:Set("Thrainn Mysticae", "air", "windfury", "Mira Vale", 1)
	plan:Set("Thrainn Mysticae", "earth", "tremor", "Mira Vale", 1)
	lu.assertEquals(MyTotems()[1], "Windfury Totem = By Mira")
	ns.Trust.SetPaused(true)
	lu.assertEquals(MyTotems(), {
		"Grounding Totem = Your preference",
		"      Mira asked for Windfury Totem (not followed)",
		"Earth = Not Set",
		"      Mira asked for Tremor Totem (not followed)",
		"Water = Not Set",
		"Fire = Not Set",
		"Assignments are paused.",
	})
	ns.Loadout.SetPick("air", "windfury")
	lu.assertEquals(MyTotems()[1], "Windfury Totem = Your preference")
	lu.assertEquals(MyTotems()[2], "Earth = Not Set", "they already use the one that was asked for")
end

function TestReadyCheck:testTheTooltipWithoutAGroupAndForOtherClasses()
	local _, ns = shaman.Start(function() end)
	ns.Loadout.SetPick("air", "windfury")
	lu.assertEquals(MyTotems()[1], "Windfury Totem = Your preference")
	shaman.Start(function(c)
		c.class = "WARRIOR"
	end)
	lu.assertEquals(MyTotems(), {})
	lu.assertEquals(TooltipLines(), "Click to open. Right-click for a menu. Drag to move.")
end

function TestReadyCheck:testTheIconIsRedWhileAMustHaveIsMissing()
	local c, ns = Start()
	ns.Settings.account.encounter = WithTremor(ns).id
	ns.Options.Set("minimapButton", true)
	lu.assertTrue(IsRed(c))
	lu.assertStrContains(TooltipLines(), "Windfury")
	lu.assertNotStrContains(TooltipLines(), "Tremor")

	ns.Settings.account.encounter = nil
	ns.Group.Edit("Thrainn Mysticae", "air", "windfury")
	ns.Group.Edit("Mira Vale", "air", "graceofair")
	lu.assertTrue(IsRed(c))
	ns.Group.Edit("Mira Vale", "earth", "strength")
	lu.assertFalse(IsRed(c), "Mana Spring is recommended, but it isn't a basic totem")
	lu.assertNotStrContains(TooltipLines(), "Missing")
end

function TestReadyCheck:testTheIconTurnsRedWhenTheShamanWithAMustHaveDisconnects()
	local c, ns = Start()
	ns.Options.Set("minimapButton", true)
	ns.Group.Edit("Thrainn Mysticae", "air", "windfury")
	ns.Group.Edit("Mira Vale", "air", "graceofair")
	ns.Group.Edit("Mira Vale", "earth", "strength")
	lu.assertFalse(IsRed(c))
	c.group[2].online = false
	c:Fire("UNIT_CONNECTION", "raid2", false)
	lu.assertTrue(IsRed(c))
	lu.assertStrContains(TooltipLines(), "Strength")
	lu.assertNotStrContains(TooltipLines(), ns.Widgets.TotemLabel("graceofair"), "nobody else could")
	c.group[2].online = true
	c:Fire("UNIT_CONNECTION", "raid2", true)
	lu.assertFalse(IsRed(c))
end

function TestReadyCheck:testTheIconIsRedForWarningsThePlayerCanFix()
	for _, case in ipairs({ { rank = 1, both = true, own = true }, { rank = 0, both = false, own = true } }) do
		local c, ns = shaman.Start(function(c)
			c.group = {
				{ first = "Thrainn", surname = "Mysticae", class = "SHAMAN", rank = case.rank, group = 1 },
				{ first = "Lead", surname = "One", class = "MAGE", rank = 2, group = 1 },
				{ first = "Mira", surname = "Vale", class = "SHAMAN", group = 2 },
				{ first = "Bran", surname = "Holt", class = "SHAMAN", group = 2 },
			}
			c.inGroup, c.inRaid, c.me = true, true, c.group[1]
		end)
		ns.Options.Set("minimapButton", true)
		local plan = ns.Group.Live().plan
		plan:Set("Mira Vale", "water", "manaspring", "Lead One", 1)
		plan:Set("Bran Holt", "water", "manaspring", "Lead One", 1)
		ns.Group.NotifyChanged()
		lu.assertEquals(IsRed(c), case.both, "two others clash")
		plan:Set("Mira Vale", "water", nil, "Lead One", 2)
		plan:Set("Mira Vale", "earth", "strength", "Lead One", 2)
		plan:Set("Thrainn Mysticae", "earth", "strength", "Lead One", 2)
		ns.Group.NotifyChanged()
		lu.assertEquals(IsRed(c), case.own, "the player's own totem clashes")
	end
end

function TestReadyCheck:testARepeatedTremorAloneIsNotAProblem()
	local c, ns = Start(false)
	ns.Options.Set("minimapButton", true)
	ns.Options.Set("readyCheck", "all")
	ns.Group.Edit("Thrainn Mysticae", "earth", "tremor")
	ns.Group.Edit("Mira Vale", "earth", "tremor")
	lu.assertFalse(IsRed(c))
	lu.assertNotStrContains(TooltipLines(), "warning")
	ns.Group.Edit("Thrainn Mysticae", "water", "manaspring")
	ns.Group.Edit("Mira Vale", "water", "manaspring")
	lu.assertTrue(IsRed(c))
	lu.assertStrContains(TooltipLines(), "4 warnings on the Moot Board", "the same number as on the board")
end

function TestReadyCheck:testTheIconIsNotRedOutsideAGroupOrInQueuedGroups()
	local c, ns = Start(false)
	ns.Options.Set("minimapButton", true)
	ns.Group.Edit("Thrainn Mysticae", "earth", "strength")
	ns.Group.Edit("Mira Vale", "earth", "strength")
	lu.assertTrue(IsRed(c))
	c.queued = true
	c:Fire("GROUP_ROSTER_UPDATE")
	c:RunTimers()
	lu.assertFalse(IsRed(c))
	c.queued = false
	c:Fire("GROUP_ROSTER_UPDATE")
	c:RunTimers()
	lu.assertTrue(IsRed(c))
	c.inGroup, c.group = false, nil
	c:Fire("GROUP_ROSTER_UPDATE")
	c:RunTimers()
	lu.assertFalse(IsRed(c))
end

function TestReadyCheck:testTheExampleRaidShowsTheRedIcon()
	local c, ns = shaman.Start()
	ns.Options.Set("minimapButton", true)
	lu.assertFalse(IsRed(c))
	SlashCmdList.TOTEMMOOT("test")
	lu.assertTrue(IsRed(c))
	SlashCmdList.TOTEMMOOT("test")
	lu.assertFalse(IsRed(c))
end

function TestReadyCheck:testNothingIsCheckedWhileTheButtonIsOff()
	local c, ns = Start()
	ns.Conflicts.Find = function()
		error("not needed")
	end
	ns.Group.NotifyChanged()
	lu.assertFalse(IsRed(c))
end
