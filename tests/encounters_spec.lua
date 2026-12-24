--- Tests the encounter list, the coverage check and the encounter bar on the Moot Board.

local lu = require("luaunit")
local shaman = require("shaman")

TestEncounters = {}

local function Open(group)
	local c, ns = shaman.Start(function(c)
		if group then
			c.group, c.inGroup, c.inRaid = group, true, true
			c.me = group[1]
		end
	end)
	ns.Options.Set("totemsByGroup", false) -- show everything in the encounter bar, unless a test turns this on
	SlashCmdList.TOTEMMOOT("")
	ns.Window.ShowBoard()
	return c, ns, TotemMootFrame.tabs[1].panel.encounter
end

local function Raid(rank)
	return Open({
		{ first = "Thrainn", surname = "Mysticae", class = "SHAMAN", rank = rank or 2, group = 1 },
		{ first = "Mira", surname = "Vale", class = "SHAMAN", group = 2 },
		{ first = "Bran", surname = "Holt", class = "MAGE", group = 3 },
	})
end

local function Click(widget)
	widget.scripts.OnClick(widget)
end

local function Search(ns, text, here)
	local names = {}
	for _, result in ipairs(ns.Encounters.Search(text, ns.Widgets.TotemName, here)) do
		for _, encounter in ipairs(result.encounters) do
			names[#names + 1] = encounter.name
		end
	end
	return names
end

local function Chip(strip, key)
	for _, chip in ipairs(strip.chips) do
		if chip.shown and chip.advice.keys[1] == key then
			return chip
		end
	end
end

function TestEncounters:testDataIsSound()
	local _, ns = Open()
	local total = 0
	for _, zone in ipairs(ns.Encounters.ZONES) do
		for _, encounter in ipairs(zone.encounters) do
			total = total + 1
			lu.assertIs(ns.Encounters.byId[encounter.id], encounter, "each ID is used once")
			local listed = 0
			for key, spells in pairs(encounter.counters or {}) do
				listed = listed + 1
				lu.assertNotNil(ns.Totems.byKey[key], key)
				lu.assertTrue(#spells > 0)
			end
			lu.assertEquals(#ns.Encounters.Counters(encounter), listed, "every counter is shown")
		end
	end
	lu.assertEquals(total, 23)
	for id, encounter in pairs(ns.Encounters.byId) do
		lu.assertTrue(#encounter.npcs > 0)
		for _, npc in ipairs(encounter.npcs) do
			lu.assertIs(ns.Encounters.byNPC[npc], encounter, "each creature belongs to one encounter")
		end
		for key in pairs(encounter.avoid or {}) do
			lu.assertNotNil(ns.Totems.byKey[key])
			lu.assertNil((encounter.counters or {})[key], "not both recommended and avoided: " .. id)
		end
	end
	for _, keys in ipairs(ns.Encounters.ALWAYS) do
		for _, key in ipairs(keys) do
			lu.assertNotNil(ns.Totems.byKey[key])
		end
	end
	lu.assertNotNil(ns.Encounters.byId[ns.Preview.ENCOUNTER])
end

function TestEncounters:testSearchByBossZoneNicknameAndTotem()
	local _, ns = Open()
	lu.assertEquals(#Search(ns, ""), 23)
	lu.assertEquals(Search(ns, "wild"), { "The Wild King" })
	lu.assertEquals(#Search(ns, "BARROW"), 9)
	lu.assertEquals(Search(ns, "anara"), { "Priestess of the Eclipse" })
	lu.assertEquals(Search(ns, "tremor"), { "Kathris the Haunted", "The Wild King", "Onyxia" })
	lu.assertEquals(Search(ns, "hyjal tremor"), { "Kathris the Haunted", "The Wild King" })
	lu.assertEquals(Search(ns, "broodweaver"), { "Khalith and Broodweaver Arrax" })
	lu.assertEquals(Search(ns, "dreadspinner"), { "Khalith and Broodweaver Arrax" })
	lu.assertEquals(Search(ns, "zzz"), {})
	lu.assertEquals(Search(ns, "%"), {}, "not a pattern")
end

function TestEncounters:testTheZoneYouAreInComesFirst()
	local _, ns = Open()
	lu.assertEquals(Search(ns, "", 0)[1], "Bandalar, Summit Guardian")
	lu.assertEquals(Search(ns, "", 249)[1], "Onyxia")
	lu.assertEquals(#Search(ns, "", 249), 23)
end

function TestEncounters:testCoverageByReach()
	local _, ns = Raid()
	local group = ns.Group.Shown()
	local function Check(key)
		return ns.Coverage.Check({ key }, group.roster, group.plan, group.known)
	end
	lu.assertEquals(Check("natureresist").state, "missing")
	ns.Group.Edit("Mira Vale", "air", "natureresist")
	lu.assertEquals(Check("natureresist").state, "covered", "one is enough for the raid")

	ns.Group.Edit("Mira Vale", "earth", "tremor")
	lu.assertEquals(Check("tremor").state, "partial")
	lu.assertEquals(Check("tremor").open, { 1, 3 })

	group.known["Mira Vale"] = { tremor = true }
	lu.assertEquals(Check("natureresist").state, "missing", "she can't cast it")
	group.roster.members["Mira Vale"].online = false
	lu.assertEquals(Check("tremor").state, "missing", "she isn't here")
end

function TestEncounters:testEitherAlternativeCounts()
	local _, ns = Raid()
	local group = ns.Group.Shown()
	ns.Group.Edit("Mira Vale", "fire", "flametongue")
	local coverage = ns.Coverage.Check({ "windfury", "flametongue" }, group.roster, group.plan, group.known)
	lu.assertEquals(coverage.state, "covered")
	lu.assertEquals(coverage.by[1].key, "flametongue")
end

function TestEncounters:testPickingAnEncounterAndAssigningFromIt()
	local c, ns, strip = Raid()
	lu.assertEquals(strip.picker.text_, ns.L.ENCOUNTER_PICK)
	lu.assertEquals(#strip.chips, 3, "only the basic totems")

	Click(strip.picker)
	lu.assertTrue(strip.popup:IsVisible())
	strip.popup.search:SetText("onyx")
	strip.popup.search.scripts.OnTextChanged(strip.popup.search)
	strip.popup.search.scripts.OnEnterPressed(strip.popup.search)
	lu.assertFalse(strip.popup.shown)
	lu.assertEquals(strip.picker.text_, "Onyxia")
	lu.assertEquals(TotemMootDB.encounter, 1084)

	local chip = Chip(strip, "tremor")
	lu.assertEquals(chip.coverage.state, "missing")
	ns.Group.Edit("Thrainn Mysticae", "earth", "strength")
	Click(chip)
	lu.assertEquals(#c.menu.options, 2)
	lu.assertStrContains(c.menu.options[1].label, "Mira", "nothing to give up, so first")
	lu.assertStrContains(c.menu.options[2].label, "replaces Strength of Earth")
	c.menu.options[1].pick()
	lu.assertEquals(ns.Group.Shown().plan:Totem("Mira Vale", "earth"), "tremor")
	lu.assertEquals(chip.coverage.state, "partial", "the strip keeps up")
	c.menu.options[1].pick()
	lu.assertNil(ns.Group.Shown().plan:Totem("Mira Vale", "earth"), "again to take it back")

	Click(strip.picker)
	Click(strip.popup.list.lines[1])
	lu.assertEquals(strip.picker.text_, ns.L.ENCOUNTER_PICK)
	lu.assertFalse(chip.shown)
end

function TestEncounters:testMembersCanOnlyAssignThemselves()
	local c, ns, strip = Raid(0)
	ns.Settings.account.encounter = 1084
	strip:Refresh()
	Click(Chip(strip, "tremor"))
	lu.assertEquals(#c.menu.options, 1)
	lu.assertStrContains(c.menu.options[1].label, "Thrainn")
end

function TestEncounters:testTooltipSaysWhyAndWhoHasIt()
	local _, ns, strip = Raid()
	ns.Settings.account.encounter = 1084
	ns.Group.Edit("Mira Vale", "earth", "tremor")
	strip:Refresh()
	local lines = {}
	GameTooltip.SetText = function(_, text)
		lines[#lines + 1] = text
	end
	GameTooltip.AddLine = GameTooltip.SetText
	GameTooltip.AddDoubleLine = function(_, left, right)
		lines[#lines + 1] = left .. "|" .. right
	end
	local chip = Chip(strip, "tremor")
	chip.scripts.OnEnter(chip)
	lu.assertEquals(lines[1], "Tremor")
	lu.assertStrContains(lines[2], "Removes ")
	lu.assertEquals(lines[3], "Mira|Group 2")
	lu.assertEquals(lines[4], "Missing in groups 1, 3")
end

function TestEncounters:testTheListClosesWithTheWindowAndOnOutsideClicks()
	local _, _, strip = Raid()
	Click(strip.picker)
	TotemMootFrame:Hide()
	TotemMootFrame:Show()
	lu.assertFalse(strip.popup.shown)

	Click(strip.picker)
	strip.popup.scripts.OnEvent(strip.popup)
	lu.assertFalse(strip.popup.shown)
end

function TestEncounters:testTheExampleShowsOneWithoutSavingIt()
	local _, ns, strip = Open()
	SlashCmdList.TOTEMMOOT("test")
	lu.assertEquals(strip.picker.text_, "The Wild King")
	lu.assertEquals(Chip(strip, "tremor").coverage.state, "partial")
	lu.assertEquals(Chip(strip, "natureresist").coverage.state, "missing")
	lu.assertNil(ns.Settings.account.encounter)
	SlashCmdList.TOTEMMOOT("test")
	lu.assertEquals(strip.picker.text_, ns.L.ENCOUNTER_PICK)
end

local function Pick(ns, id)
	ns.Settings.account.encounter = id
	ns.Group.NotifyChanged()
end

local function Shown(parent)
	local keys = {}
	for _, chip in ipairs(parent.chips) do
		if chip.shown then
			keys[#keys + 1] = chip.advice.keys[1]
		end
	end
	return keys
end

--- Clicks an arrow until it is disabled. Returns the names shown on the way.
local function Flip(strip, arrow)
	local names = {}
	while strip[arrow].enabled do
		Click(strip[arrow])
		names[#names + 1] = strip.picker.text_
		lu.assertTrue(#names < 100, "ends")
	end
	return names
end

function TestEncounters:testTheArrowsGoThroughTheList()
	local c, ns, strip = Raid()
	lu.assertFalse(strip.back.enabled, "nothing comes before no encounter")
	lu.assertEquals(Flip(strip, "forward"), Search(ns, ""), "the same order as the list")
	local back = Flip(strip, "back")
	lu.assertEquals(#back, 23)
	lu.assertEquals(back[#back], ns.L.ENCOUNTER_PICK, "back to where it started")
	lu.assertNil(ns.Settings.account.encounter)
	lu.assertEquals(#Shown(strip), 3, "only the basic totems")

	-- The current zone comes first, also if the player enters it while the board is open.
	c.instance = 3052
	strip.scripts.OnEvent(strip, "PLAYER_ENTERING_WORLD")
	Click(strip.forward)
	lu.assertEquals(ns.Encounters.byId[ns.Settings.account.encounter].zone.name, "The Barrow Deeps")
	Click(strip.picker)
	Click(strip.forward)
	lu.assertFalse(strip.popup.shown, "closes the list")
end

function TestEncounters:testTheArrowsInTheExampleChangeNothingElse()
	local _, ns, strip = Open()
	ns.Settings.account.encounter = 1084
	SlashCmdList.TOTEMMOOT("test")
	lu.assertEquals(strip.picker.text_, "Onyxia")
	Flip(strip, "back")
	lu.assertEquals(strip.picker.text_, ns.L.ENCOUNTER_PICK, "the example can be without an encounter too")
	Click(strip.forward)
	lu.assertEquals(strip.picker.text_, Search(ns, "")[1])
	lu.assertEquals(ns.Settings.account.encounter, 1084)
	SlashCmdList.TOTEMMOOT("test")
	lu.assertEquals(strip.picker.text_, "Onyxia")
end

function TestEncounters:testAlwaysGoodTotemsComeFirst()
	local _, ns, strip = Raid()
	Pick(ns, 3349)
	lu.assertEquals(
		Shown(strip),
		{ "windfury", "graceofair", "strength", "manaspring", "tremor", "poisoncleansing", "natureresist" }
	)
end

function TestEncounters:testGroupOnlyTotemsCanGoBesideEachGroup()
	local c, ns, strip = Raid()
	local headings = TotemMootFrame.tabs[1].panel.list.headings
	Pick(ns, 3349)
	lu.assertEquals(#headings, 2, "groups without a shaman aren't listed")
	lu.assertEquals(Shown(headings[1]), {})

	ns.Options.Set("totemsByGroup", true)
	lu.assertEquals(Shown(strip), { "windfury", "graceofair", "strength", "natureresist" })
	lu.assertEquals(#headings, 3)
	lu.assertEquals(Shown(headings[1]), { "tremor", "manaspring", "poisoncleansing" }, "in the order of the columns")
	lu.assertEquals(Shown(headings[3]), {})
	lu.assertEquals(headings[3].note.text_, ns.L.GROUP_NO_SHAMAN)

	local chip = headings[2].chips[1]
	Click(chip)
	lu.assertEquals(#c.menu.options, 1, "only that group's shamans")
	lu.assertEquals(c.menu.options[1].label, "Mira")
	c.menu.options[1].pick()
	lu.assertEquals(chip.coverage.state, "covered")
	lu.assertEquals(headings[1].chips[1].coverage.state, "missing")

	Pick(ns, nil)
	lu.assertEquals(Shown(headings[1]), {})
	lu.assertFalse(headings[3].shown)
end

function TestEncounters:testASmallGroupHasNoHeadingsSoTheStripShowsEverything()
	local c, ns = shaman.Start(function(c)
		c.group = {
			{ first = "Thrainn", surname = "Mysticae", class = "SHAMAN", rank = 2 },
			{ first = "Mira", surname = "Vale", class = "SHAMAN" },
		}
		c.inGroup, c.me = true, c.group[1]
	end)
	lu.assertNotNil(c)
	ns.Window.ShowBoard()
	ns.Options.Set("totemsByGroup", true)
	Pick(ns, 3349)
	lu.assertEquals(#Shown(TotemMootFrame.tabs[1].panel.encounter), 7)
end

--- Missing basic totems are red. Missing counters are orange, in the bar and beside each group.
function TestEncounters:testColorsOfMissingTotems()
	local RED, ORANGE = { 0.9, 0.15, 0.1, 0.35 }, { 1, 0.6, 0.1, 0.3 }
	local NEUTRAL = { 1, 1, 1, 0.08 }
	local _, ns, strip = Raid()
	local headings = TotemMootFrame.tabs[1].panel.list.headings
	local function Color(parent, key)
		local color
		local chip = Chip(parent, key)
		chip.background.SetColorTexture = function(_, ...)
			color = { ... }
		end
		ns.Group.NotifyChanged()
		return color
	end
	Pick(ns, 3349)
	for key, color in pairs({
		windfury = RED,
		graceofair = RED,
		strength = RED,
		manaspring = NEUTRAL,
		tremor = ORANGE,
		poisoncleansing = ORANGE,
		natureresist = ORANGE,
	}) do
		lu.assertEquals(Color(strip, key), color, key)
	end
	ns.Group.Edit("Mira Vale", "earth", "tremor")
	ns.Group.Edit("Mira Vale", "fire", "flametongue")
	ns.Group.Edit("Mira Vale", "air", "natureresist")
	lu.assertEquals(Color(strip, "windfury"), NEUTRAL, "Flametongue will do")
	lu.assertEquals(Color(strip, "tremor"), ORANGE, "two groups still lack it")
	lu.assertEquals(Color(strip, "natureresist"), NEUTRAL)

	ns.Options.Set("totemsByGroup", true)
	lu.assertEquals(Color(headings[1], "tremor"), ORANGE)
	lu.assertEquals(Color(headings[2], "tremor"), NEUTRAL)
	lu.assertEquals(Color(headings[1], "manaspring"), NEUTRAL)

	Pick(ns, 3344)
	lu.assertEquals(Color(strip, "diseasecleansing"), NEUTRAL)
	ns.Group.Edit("Mira Vale", "water", "diseasecleansing")
	lu.assertEquals(Color(strip, "diseasecleansing"), ORANGE, "assigned, but should be avoided")
end

function TestEncounters:testTotemsToAvoid()
	local c, ns, strip = Raid()
	local board = TotemMootFrame.tabs[1].panel
	ns.Options.Set("totemsByGroup", true)
	Pick(ns, 3344)
	local keys = Shown(strip)
	lu.assertEquals(keys[#keys], "diseasecleansing", "in the strip in either layout")
	lu.assertEquals(Search(ns, "disease"), { "The Restoration of Ala'ro" }, "not found as a recommendation")

	c.menu = nil
	local chip = Chip(strip, "diseasecleansing")
	Click(chip)
	lu.assertNil(c.menu, "nothing to remove, and never offered")

	ns.Group.Edit("Mira Vale", "water", "diseasecleansing")
	lu.assertEquals(board.status.text_, ns.L.CLASHES_ONE)
	local cell = board.list.rows[2].cells[3]
	lu.assertTrue(cell.warning.shown)
	local lines = {}
	GameTooltip.AddLine = function(_, text)
		lines[#lines + 1] = text
	end
	cell.scripts.OnEnter(cell)
	lu.assertItemsEquals({ lines[2] }, { "Bad on Ancient of Decay. Choose another." })

	Click(chip)
	lu.assertEquals(#c.menu.options, 1)
	c.menu.options[1].pick()
	lu.assertNil(ns.Group.Shown().plan:Totem("Mira Vale", "water"))
	lu.assertEquals(board.status.text_, "")

	ns.Group.Edit("Mira Vale", "water", "diseasecleansing")
	Pick(ns, 3342)
	lu.assertEquals(board.status.text_, "", "fine on other bosses")
end

local function FillLines(popup)
	local lines = {}
	for _, line in ipairs(popup.list.lines) do
		if line.shown then
			lines[#lines + 1] = (line.name.text_ .. "|" .. line.text.text_)
				:gsub("|T.-|t ", "")
				:gsub("|c%x%x%x%x%x%x%x%x", "")
				:gsub("|r", "")
		end
	end
	return lines
end

function TestEncounters:testFillGapsChangesNothingUntilAccepted()
	local c, ns, strip = Raid()
	local fill = TotemMootFrame.tabs[1].panel.fill
	local popup = fill.popup
	Pick(ns, 3346)
	lu.assertTrue(fill.enabled)
	ns.Group.Edit("Mira Vale", "earth", "strength")
	ns.Group.Edit("Thrainn Mysticae", "earth", "stoneskin")

	Click(fill)
	lu.assertTrue(popup.shown)
	local lines = FillLines(popup)
	lu.assertItemsEquals(lines, {
		"Thrainn, group 1|Windfury",
		"|Tremor (replaces stoneskin)",
		"|Mana Spring",
		"Mira, group 2|graceofair",
		"|Mana Spring",
		"|",
		"Not enough shamans for:|",
		"|Tremor: groups 2, 3",
		"|Mana Spring: group 3",
	})
	lu.assertEquals(ns.Group.Shown().plan:Totem("Mira Vale", "earth"), "strength")
	Click(popup.cancel)
	lu.assertFalse(popup.shown)
	lu.assertEquals(ns.Group.Shown().plan:Totem("Mira Vale", "earth"), "strength")

	Click(fill)
	Click(popup.accept)
	lu.assertFalse(popup.shown)
	lu.assertEquals(ns.Group.Shown().plan:Totem("Mira Vale", "earth"), "strength")
	lu.assertEquals(ns.Group.Shown().plan:Totem("Thrainn Mysticae", "earth"), "tremor")
	lu.assertEquals(Chip(strip, "windfury").coverage.state, "covered")
	Click(fill)
	lu.assertEquals(FillLines(popup)[1], ns.L.FILL_NOTHING .. "|")
	lu.assertFalse(popup.accept.enabled)
	Pick(ns, nil)
	lu.assertFalse(popup.shown, "the basic totems are covered")
	lu.assertNotNil(c)
end

function TestEncounters:testFillGapsFollowsChangesMadeWhileItIsOpen()
	local c, ns = Raid()
	local fill = TotemMootFrame.tabs[1].panel.fill
	Pick(ns, 3346)
	Click(fill)
	lu.assertTrue(fill.popup.accept.enabled)
	c.timers = {}
	ns.Group.Edit("Mira Vale", "air", "windfury")
	lu.assertFalse(fill.popup.accept.enabled, "time to notice")
	for _, callback in ipairs(c.timers) do
		callback()
	end
	lu.assertTrue(fill.popup.accept.enabled)
	Click(fill.popup.accept)
	lu.assertEquals(ns.Group.Shown().plan:Totem("Mira Vale", "air"), "windfury")
	lu.assertEquals(ns.Group.Shown().plan:Totem("Thrainn Mysticae", "air"), "graceofair")
end

function TestEncounters:testFillRecommendedCheckbox()
	local c, ns = Raid()
	local fill = TotemMootFrame.tabs[1].panel.fill
	local popup, checkbox = fill.popup, fill.popup.recommended
	local function Tick(checked)
		checkbox:SetChecked(checked)
		Click(checkbox)
	end
	Pick(ns, 3346)
	Click(fill)
	lu.assertTrue(checkbox:GetChecked(), "by default")
	lu.assertStrContains(table.concat(FillLines(popup), "\n"), "Tremor")

	Tick(nil)
	lu.assertIs(ns.Options.Get("fillRecommended"), false)
	lu.assertEquals(FillLines(popup), { "Thrainn, group 1|Windfury", "|Strength of Earth", "Mira, group 2|graceofair" })
	lu.assertTrue(popup.accept.enabled, "no delay after the player's own click")
	Click(popup.cancel)
	Click(fill)
	lu.assertFalse(checkbox:GetChecked(), "remembered the next time it opens")
	lu.assertEquals(#popup.changes, 3)

	ns.Group.Edit("Thrainn Mysticae", "air", "windfury")
	lu.assertEquals(#popup.changes, 2, "stays Basic only when the board changes")
	for _, callback in ipairs(c.timers) do
		callback()
	end
	Click(popup.accept)
	lu.assertTrue(fill.enabled, "other recommended totems are missing")
	Click(fill)
	lu.assertEquals(FillLines(popup), { ns.L.FILL_BASIC_COMPLETE .. "|" })
	lu.assertFalse(popup.accept.enabled)

	ns.Options.Set("fillRecommended", true) -- as from the options page
	lu.assertTrue(checkbox:GetChecked())
	lu.assertTrue(#popup.changes > 0)
	lu.assertTrue(popup.accept.enabled)
end

function TestEncounters:testFillGapsLeavesOutShamansWhoDoNotFollow()
	local _, ns = Raid()
	local popup = TotemMootFrame.tabs[1].panel.fill.popup
	Pick(ns, 3344) -- Ancient of Decay
	ns.Group.Edit("Mira Vale", "earth", "strength")
	ns.Group.Edit("Mira Vale", "water", "diseasecleansing")
	ns.Group.Edit("Mira Vale", "fire", "flametongue")
	ns.Group.Shown().notFollowing["Mira Vale"] = { ["Someone Else"] = true }
	Click(TotemMootFrame.tabs[1].panel.fill)
	lu.assertNotStrContains(table.concat(FillLines(popup), "\n"), ns.L.FILL_LEFT_OUT)
	lu.assertStrContains(table.concat(FillLines(popup), "\n"), "Mira, group 2")

	ns.Group.Shown().notFollowing["Mira Vale"] = { ["Thrainn Mysticae"] = true }
	ns.Group.NotifyChanged()
	local lines = FillLines(popup)
	lu.assertEquals({ lines[#lines - 1], lines[#lines] }, { ns.L.FILL_LEFT_OUT .. "|", "|Mira" })
	lu.assertTrue(#popup.changes > 0)
	for _, change in ipairs(popup.changes) do
		lu.assertEquals(change.shaman.name, "Thrainn Mysticae")
		lu.assertNotEquals(change.to, "strength", "Mira's still counts")
		lu.assertNotEquals(change.to, "windfury", "would clash with Mira's Flametongue")
	end

	ns.Group.Edit("Mira Vale", "air", "windfury")
	lu.assertEquals(ns.Group.Shown().plan:Totem("Mira Vale", "air"), "windfury", "still possible by hand")
end

function TestEncounters:testAMemberFillsOnlyTheirOwnGaps()
	local _, ns = Raid(0)
	local fill = TotemMootFrame.tabs[1].panel.fill
	Pick(ns, 3346)
	Click(fill)
	for _, change in ipairs(fill.popup.changes) do
		lu.assertEquals(change.shaman.name, "Thrainn Mysticae")
	end
	lu.assertTrue(#fill.popup.changes > 0)
end

local function Choices(ns, name)
	local list = {}
	for index, element in ipairs(ns.Totems.ELEMENTS) do
		list[index] = ns.Group.Shown().plan:Choice(name, element)
	end
	return table.concat(list, ",")
end

function TestEncounters:testBoardButtonsChangeManySlots()
	local c, ns = Raid()
	local bulk = TotemMootFrame.tabs[1].panel.bulk
	local unset, fill, clear = bulk.unsetAll, bulk.fillOwn, bulk.clearOwn
	lu.assertEquals(
		{ unset.enabled, fill.enabled, clear.enabled },
		{ false, true, false },
		"only what would do something"
	)
	ns.Group.Edit("Mira Vale", "air", "windfury")

	local redraws = 0
	ns.Group.OnChange(function()
		redraws = redraws + 1
	end)
	Click(fill)
	lu.assertEquals(redraws, 1)
	lu.assertEquals(Choices(ns, "Mira Vale"), "windfury,,,")
	lu.assertEquals(Choices(ns, "Thrainn Mysticae"), ",,,")
	Click(clear)
	lu.assertEquals(Choices(ns, "Mira Vale"), "windfury,none,none,none", "totems stay")

	Click(fill)
	Click(unset)
	lu.assertNil(c.popup, "Undo brings them back, so it doesn't ask first")
	lu.assertEquals(Choices(ns, "Mira Vale"), "none,none,none,none")
	lu.assertFalse(unset.enabled)
	Click(TotemMootFrame.tabs[1].panel.undo)
	lu.assertEquals(Choices(ns, "Mira Vale"), "windfury,,,")
	lu.assertEquals(Choices(ns, "Thrainn Mysticae"), ",,,")
end

function TestEncounters:testAMembersButtonsChangeOnlyTheirOwnSlots()
	local _, ns = Raid(0)
	Click(TotemMootFrame.tabs[1].panel.bulk.fillOwn)
	lu.assertEquals(Choices(ns, "Thrainn Mysticae"), ",,,")
	lu.assertEquals(Choices(ns, "Mira Vale"), "none,none,none,none")
end

local function Press(strip, key)
	strip.popup.search.scripts.OnArrowPressed(strip.popup.search, key)
end

local function Highlighted(strip)
	local found
	for _, line in ipairs(strip.popup.list.lines) do
		if line.highlighted then
			lu.assertNil(found, "only one at a time")
			found = line
		end
	end
	return found and found.label.text_
end

function TestEncounters:testArrowKeysMoveThroughTheList()
	local _, ns, strip = Raid()
	local popup = strip.popup
	Click(strip.picker)
	local first = ns.Encounters.ZONES[1].encounters[1].name
	lu.assertEquals(Highlighted(strip), first)
	Press(strip, "DOWN")
	lu.assertEquals(Highlighted(strip), ns.Encounters.ZONES[1].encounters[2].name)
	Press(strip, "UP")
	Press(strip, "UP")
	lu.assertEquals(Highlighted(strip), ns.L.ENCOUNTER_CLEAR)
	Press(strip, "UP")
	lu.assertEquals(Highlighted(strip), ns.L.ENCOUNTER_CLEAR, "stops at the top")
	lu.assertEquals(popup.scroll.scroll, 0)

	for _ = 1, 40 do
		Press(strip, "DOWN")
		local line = popup.list.lines[popup.index]
		lu.assertTrue(line.top >= popup.scroll.scroll and line.top + 20 <= popup.scroll.scroll + 286, "always in view")
	end
	local zones = ns.Encounters.ZONES
	local last = zones[#zones].encounters
	lu.assertEquals(Highlighted(strip), last[#last].name, "stops at the bottom")
	popup.search.scripts.OnEnterPressed(popup.search)
	lu.assertEquals(strip.picker.text_, last[#last].name)

	Click(strip.picker)
	lu.assertEquals(Highlighted(strip), last[#last].name, "starts at the chosen one")
	popup.search:SetText("nothing like this")
	popup.search.scripts.OnTextChanged(popup.search)
	lu.assertNil(Highlighted(strip))
	Press(strip, "DOWN")
	popup.search.scripts.OnEnterPressed(popup.search)
	lu.assertTrue(popup.shown, "nothing to pick")
end

function TestEncounters:testTheCurrentZoneComesFirstAndIsMarked()
	local c, _, strip = Raid()
	c.instance = 3052
	Click(strip.picker)
	lu.assertStrContains(strip.popup.list.headings[1].text_, "The Barrow Deeps")
	lu.assertStrContains(strip.popup.list.headings[1].text_, "current zone")
	lu.assertEquals(Highlighted(strip), "Chillhowl")
	Click(strip.picker)
	c.instance, c.zone = nil, "Onyxia's Lair"
	Click(strip.picker)
	lu.assertStrContains(strip.popup.list.headings[1].text_, "Onyxia's Lair", "by name too")
	lu.assertNotStrContains(strip.popup.list.headings[2].text_, "current zone")
end

local function Line(strip, name)
	for _, line in ipairs(strip.popup.list.lines) do
		if line.shown and line.label.text_ == name then
			return line
		end
	end
end

function TestEncounters:testBossesKilledThisResetAreMarked()
	local c, ns, strip = Raid()
	c.instance = 3052
	c.lockouts = {
		{ instance = 3052, difficulty = 243, killed = { [3491] = true } }, -- Chillhowl
		{ instance = 2981, difficulty = 242, killed = { [3337] = true }, expired = true }, -- Bandalar
	}
	Click(strip.picker)
	lu.assertEquals(c.raidInfoRequests, 1)
	lu.assertTrue(Line(strip, "Chillhowl").strike.shown)
	lu.assertEquals(Line(strip, "Chillhowl").strike.width, 6 * #"Chillhowl" + 2, "as long as the name")
	lu.assertFalse(Line(strip, "Elder Tangleclaw").strike.shown)
	lu.assertFalse(Line(strip, "Bandalar, Summit Guardian").strike.shown, "that lockout has expired")
	lu.assertFalse(Line(strip, ns.L.ENCOUNTER_CLEAR).strike.shown)
	lu.assertEquals(Highlighted(strip), "Elder Tangleclaw", "starts at the first one alive")

	-- The game answers later. The highlighted line must not change when it does.
	Press(strip, "DOWN")
	c.lockouts[1].killed[3486] = true -- Elder Tangleclaw
	strip.popup.scripts.OnEvent(strip.popup, "UPDATE_INSTANCE_INFO")
	lu.assertTrue(Line(strip, "Elder Tangleclaw").strike.shown)
	lu.assertEquals(Highlighted(strip), "Khalith and Broodweaver Arrax")

	-- An encounter that has been killed can still be found and selected.
	strip.popup.search:SetText("chillhowl")
	strip.popup.search.scripts.OnTextChanged(strip.popup.search)
	lu.assertEquals(Highlighted(strip), "Chillhowl")
	strip.popup.search.scripts.OnEnterPressed(strip.popup.search)
	lu.assertEquals(strip.picker.text_, "Chillhowl")
	Click(strip.picker)
	lu.assertEquals(
		Highlighted(strip),
		"Khalith and Broodweaver Arrax",
		"the chosen boss is dead, so start at the next"
	)
end

local ONYXIA, WILD_KING = "Creature-0-1-249-5-10184-0000", "Creature-0-1-2981-5-250079-0000"

function TestEncounters:testOpeningTheBoardPicksTheTargetedBoss()
	local c, ns, strip = Raid()
	c.target = ONYXIA
	lu.assertNil(ns.Settings.account.encounter, "not while the board is open")
	ns.Window.Toggle()
	ns.Window.Toggle()
	lu.assertEquals(strip.picker.text_, "Onyxia")

	c.target = WILD_KING
	Click(TotemMootFrameTab2)
	lu.assertEquals(strip.picker.text_, "Onyxia")
	Click(TotemMootFrameTab1)
	lu.assertEquals(strip.picker.text_, "The Wild King", "also when changing tabs")

	local function Reopen()
		ns.Window.Toggle()
		ns.Window.Toggle()
		return strip.picker.text_
	end
	for _, target in ipairs({ "Creature-0-1-249-5-1-0000", "Player-1-10184" }) do
		c.target = target
		lu.assertEquals(Reopen(), "The Wild King", "anyone else changes nothing")
	end
	c.target = nil
	lu.assertEquals(Reopen(), "The Wild King")
	c.target, c.targetIsDead = ONYXIA, true
	lu.assertEquals(Reopen(), "The Wild King", "already beaten")
	c.targetIsDead = false
	issecretvalue = function(value)
		return value == ONYXIA
	end
	lu.assertEquals(Reopen(), "The Wild King", "hidden by the game")
	issecretvalue = function()
		return false
	end
	lu.assertEquals(Reopen(), "Onyxia")
end

function TestEncounters:testTheFirstTimeTheBoardOpensAlsoPicksTheTarget()
	for rank, expected in pairs({ [0] = "Choose an Encounter", [1] = "Onyxia", [2] = "Onyxia" }) do
		local c, ns = shaman.Start(function(c)
			c.group = { { first = "Thrainn", surname = "Mysticae", class = "SHAMAN", rank = rank, group = 1 } }
			c.inGroup, c.inRaid, c.me = true, true, c.group[1]
			c.target = ONYXIA
		end)
		lu.assertNotNil(c)
		ns.Window.Toggle()
		lu.assertEquals(TotemMootFrame.tabs[1].panel.encounter.picker.text_, expected, "rank " .. rank)
	end
end

function TestEncounters:testFillGapsIsOffWhenEverythingIsCovered()
	local _, ns = Open({
		{ first = "Thrainn", surname = "Mysticae", class = "SHAMAN", rank = 2, group = 1 },
		{ first = "Mira", surname = "Vale", class = "SHAMAN", group = 1 },
	})
	local fill = TotemMootFrame.tabs[1].panel.fill
	local tip
	GameTooltip.AddLine = function(_, text)
		tip = text
	end
	Pick(ns, 3346)
	lu.assertTrue(fill.enabled)
	Click(fill)
	Click(fill.popup.accept)
	lu.assertFalse(fill.enabled)
	fill.scripts.OnEnter(fill)
	lu.assertEquals(tip, ns.L.FILL_COMPLETE)

	ns.Group.Edit("Mira Vale", "water", "manaspring")
	ns.Group.Edit("Thrainn Mysticae", "water", "manaspring")
	lu.assertFalse(fill.enabled)
	ns.Group.Edit("Mira Vale", "fire", "flametongue")
	lu.assertTrue(fill.enabled, "a clash to settle")
	ns.Group.Edit("Mira Vale", "fire", nil)
	ns.Group.Edit("Mira Vale", "earth", nil)
	ns.Group.Edit("Thrainn Mysticae", "earth", nil)
	lu.assertTrue(fill.enabled, "a new gap")
	fill.scripts.OnEnter(fill)
	lu.assertEquals(tip, ns.L.FILL_TIP)
end

--- Without an encounter, the board shows the basic totems and Fill Gaps fills them.
function TestEncounters:testBasicTotemsNeedNoEncounter()
	local c, ns, strip = Raid()
	local panel = TotemMootFrame.tabs[1].panel
	local fill, popup = panel.fill, panel.fill.popup
	lu.assertEquals(Shown(strip), { "windfury", "graceofair", "strength" })
	lu.assertTrue(fill.enabled)
	Click(fill)
	lu.assertEquals(popup.title.text_, ns.L.FILL_TITLE_BASIC)
	lu.assertFalse(popup.recommended.enabled, "there is nothing else to fill")
	local tip = {}
	GameTooltip.AddLine = function(_, text)
		tip[#tip + 1] = text
	end
	fill.scripts.OnEnter(fill)
	lu.assertEquals(tip, { ns.L.FILL_TIP_BASIC, ns.L.FILL_TIP_PICK })
	lu.assertEquals(FillLines(popup), { "Thrainn, group 1|Windfury", "|Strength of Earth", "Mira, group 2|graceofair" })
	Click(popup.accept)
	lu.assertFalse(fill.enabled)
	for _, chip in ipairs(strip.chips) do
		lu.assertEquals(chip.coverage.state, "covered")
	end

	Pick(ns, 3346)
	Click(fill)
	lu.assertTrue(popup.recommended.enabled)
	lu.assertEquals(popup.title.text_, ns.L.FILL_TITLE:format("Kathris the Haunted"))

	c.group, c.inGroup, c.inRaid = {}, false, false
	Pick(ns, nil)
	c:Fire("GROUP_ROSTER_UPDATE")
	lu.assertEquals(Shown(strip), {}, "nothing is missing when the player is alone")
end

--- Entering a raid never changes the board, whether or not the addon knows its encounters.
function TestEncounters:testEnteringARaidChangesNothing()
	for _, selected in ipairs({ 0, 1084 }) do
		local c, ns, strip = Raid()
		ns.Options.Set("selectHovered", true)
		ns.Options.Set("selectNext", true)
		Pick(ns, selected > 0 and selected or nil)
		ns.Group.Edit("Mira Vale", "air", "windfury")
		local picker, chips, choices = strip.picker.text_, Shown(strip), Choices(ns, "Mira Vale")
		for _, instance in ipairs({ 9999, 3052 }) do -- one the addon doesn't know, and The Barrow Deeps
			c.instance, c.difficulty, c.zone = instance, 242, "Somewhere New"
			c.target = "Creature-0-1-9999-1-123456-0000"
			c.mouseover = c.target
			c:Fire("PLAYER_ENTERING_WORLD", false, false)
			c:Fire("UPDATE_MOUSEOVER_UNIT")
			c:Fire("ENCOUNTER_START", 987654, "Someone New", 242, 20)
			c:Fire("ENCOUNTER_END", 987654, "Someone New", 242, 20, 1, {})
			ns.Window.Toggle()
			ns.Window.Toggle()
			lu.assertEquals(strip.picker.text_, picker)
			lu.assertEquals(Shown(strip), chips)
			lu.assertEquals(Choices(ns, "Mira Vale"), choices)
		end
	end
end

--- Each group-only totem is above the column of its element. Several of one element share the column.
function TestEncounters:testGroupTotemsLineUpWithTheirColumns()
	local _, ns = Raid()
	local list = TotemMootFrame.tabs[1].panel.list
	ns.Options.Set("totemsByGroup", true)
	local mostShared = 0
	for id in pairs(ns.Encounters.byId) do
		Pick(ns, id)
		local cells, sharing, right = {}, {}, {}
		for _, cell in ipairs(list.rows[1].cells) do
			cells[cell.element] = cell
		end
		for _, chip in ipairs(list.headings[1].chips) do
			if chip.shown then
				local element = ns.Totems.byKey[chip.advice.keys[1]].element
				local first, last = cells[element].point[2], cells[element].point[2] + cells[element].width
				lu.assertTrue(chip.point[2] >= (right[element] or first), "no overlap")
				right[element] = chip.point[2] + chip.width
				lu.assertTrue(right[element] <= last, "inside the column")
				local margin = chip.icon.point[2]
				lu.assertTrue(
					margin + chip.icon.width <= chip.width + chip.mark.point[2] - chip.mark.width,
					"the icon and the mark don't overlap"
				)
				sharing[element] = sharing[element] or {}
				table.insert(sharing[element], chip.label.text_)
			end
		end
		for _, labels in pairs(sharing) do
			mostShared = math.max(mostShared, #labels)
			lu.assertEquals(labels[1] ~= "", #labels == 1, "only a totem with the column to itself has a name")
		end
	end
	lu.assertEquals(mostShared, 3)
end

function TestEncounters:testATotemFlashesWhenItIsAssignedOrUnassigned()
	local _, ns, strip = Raid()
	Pick(ns, 3346)
	local tremor, windfury = Chip(strip, "tremor"), Chip(strip, "windfury")
	local flashes = {}
	for name, chip in pairs({ tremor = tremor, windfury = windfury }) do
		local color
		chip.glow.SetColorTexture = function(_, red, green)
			color = red > green and "red" or "green"
		end
		chip.flash.Play = function()
			flashes[#flashes + 1] = name .. " " .. color
		end
	end
	local function Flashes()
		local all = flashes
		flashes = {}
		return all
	end
	ns.Group.NotifyChanged()
	lu.assertEquals(Flashes(), {}, "not when an encounter is selected")
	ns.Group.Edit("Mira Vale", "earth", "tremor")
	lu.assertEquals(Flashes(), { "tremor green" }, "also if other groups still lack it")
	ns.Group.Edit("Mira Vale", "air", "windfury")
	lu.assertEquals(Flashes(), { "windfury green" })
	ns.Group.Edit("Thrainn Mysticae", "air", "windfury")
	ns.Group.NotifyChanged()
	lu.assertEquals(Flashes(), {}, "a second one is a problem")

	ns.Group.Edit("Thrainn Mysticae", "air", nil)
	lu.assertEquals(Flashes(), {}, "the raid still has the other one")
	ns.Group.Edit("Mira Vale", "fire", "flametongue")
	ns.Group.Edit("Mira Vale", "air", "graceofair")
	ns.Group.NotifyChanged()
	lu.assertEquals(Flashes(), {}, "the raid still has the alternative")
	ns.Group.Edit("Mira Vale", "fire", nil)
	lu.assertEquals(Flashes(), { "windfury red" })
	ns.Group.Edit("Mira Vale", "earth", nil)
	lu.assertEquals(Flashes(), { "tremor red" })

	for _, totem in ipairs({ "tremor", false }) do
		ns.Window.Toggle()
		ns.Group.Edit("Mira Vale", "earth", totem or nil)
		ns.Window.Toggle()
		lu.assertEquals(Flashes(), {}, "not for changes made while the window was closed")
	end
	Pick(ns, nil)
	ns.Group.Edit("Mira Vale", "earth", "tremor")
	Pick(ns, 1084)
	lu.assertEquals(Flashes(), {})
end

function TestEncounters:testATotemToAvoidDoesNotFlash()
	local _, ns, strip = Raid()
	Pick(ns, 3344) -- Ancient of Decay
	local chip = Chip(strip, "diseasecleansing")
	ns.Group.Edit("Mira Vale", "water", "diseasecleansing")
	ns.Group.Edit("Mira Vale", "water", nil)
	lu.assertNil(chip.flash.plays, "removing it is what the board asks for")
end

function TestEncounters:testPointingAtABossSelectsItWhenTurnedOn()
	local c, ns, strip = Raid()
	c.mouseover = "Creature-0-1-2981-1-" .. ns.Encounters.byId[3349].npcs[1] .. "-0000"
	c:Fire("UPDATE_MOUSEOVER_UNIT")
	lu.assertNil(ns.Settings.account.encounter, "off by default")

	ns.Options.Set("selectHovered", true)
	c.inCombat = true
	c:Fire("UPDATE_MOUSEOVER_UNIT")
	lu.assertNil(ns.Settings.account.encounter, "not in combat")
	c.inCombat = false
	Click(strip.picker)
	c:Fire("UPDATE_MOUSEOVER_UNIT")
	lu.assertNil(ns.Settings.account.encounter, "not while choosing from the list")
	Click(strip.picker)
	c:Fire("UPDATE_MOUSEOVER_UNIT")
	lu.assertEquals(ns.Settings.account.encounter, 3349)
	lu.assertEquals(strip.picker.text_, "The Wild King")
	lu.assertEquals(#c.addonMessages, 0, "nobody's totems change")

	ns.Options.Set("selectHovered", false)
	for _, frame in ipairs(c.frames) do
		lu.assertNil(frame.events.UPDATE_MOUSEOVER_UNIT)
	end
end

function TestEncounters:testPointingAtABossNeedsNoWindowAndOnlyWorksForLeaders()
	for _, rank in ipairs({ 0, 1 }) do
		local c, ns = shaman.Start(function(c)
			c.group = { { first = "Thrainn", surname = "Mysticae", class = "SHAMAN", rank = rank, group = 1 } }
			c.inGroup, c.inRaid, c.me = true, true, c.group[1]
		end)
		ns.Options.Set("selectHovered", true)
		c.mouseover = "Creature-0-1-2981-1-" .. ns.Encounters.byId[3349].npcs[1] .. "-0000"
		c:Fire("UPDATE_MOUSEOVER_UNIT")
		lu.assertEquals(ns.Settings.account.encounter, rank == 1 and 3349 or nil)
	end
end

function TestEncounters:testTheNextBossIsSelectedAfterAKill()
	local c, ns = Raid(0)
	local bosses = ns.Encounters.byId[3349].zone.encounters
	local function Kill(index, success)
		c:Fire("ENCOUNTER_END", bosses[index].id, "", 242, 20, success or 1, {})
	end
	ns.Settings.account.encounter = bosses[1].id
	Kill(1)
	lu.assertEquals(ns.Settings.account.encounter, bosses[1].id, "off by default")

	ns.Options.Set("selectNext", true)
	Kill(1, 0)
	lu.assertEquals(ns.Settings.account.encounter, bosses[1].id, "a wipe")
	Kill(3)
	lu.assertEquals(ns.Settings.account.encounter, bosses[1].id, "another boss")
	c.lockouts = { { instance = bosses[1].zone.instance, difficulty = 242, killed = { [bosses[2].id] = true } } }
	Kill(1)
	lu.assertEquals(ns.Settings.account.encounter, bosses[3].id, "skips the one killed earlier")

	ns.Settings.account.encounter = bosses[#bosses].id
	Kill(#bosses)
	lu.assertEquals(ns.Settings.account.encounter, bosses[1].id, "continues from the start")
end

function TestEncounters:testKillsInTheCurrentRaidCountBeforeTheLockoutIsListed()
	local c, ns = Raid(0)
	local bosses = ns.Encounters.byId[3349].zone.encounters
	ns.Settings.account.encounter = bosses[1].id
	ns.Options.Set("selectNext", true)
	c.instance, c.difficulty = bosses[1].zone.instance, 242
	c.lockouts = {}
	C_RaidLocks.IsEncounterComplete = function(instance, id, difficulty)
		return instance == c.instance and difficulty == 242 and id == bosses[2].id
	end
	c:Fire("ENCOUNTER_END", bosses[1].id, "", 242, 20, 1, {})
	lu.assertEquals(ns.Settings.account.encounter, bosses[3].id)
end
