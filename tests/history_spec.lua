--- Tests the Undo and Redo buttons and the saved totem sets.

local lu = require("luaunit")
local shaman = require("shaman")
local Raid = require("raid")

TestHistory = {}

local MIRA, ME = "Mira Vale", "Thrainn Mysticae"
local ONYXIA, KATHRIS, CHILLHOWL, WILD_KING = 1084, 3346, 3491, 3349

--- Opens the Moot Board in a raid with two shamans. `saved` is optional, for a /reload.
function TestHistory:Open(rank, saved)
	local c, ns = shaman.Start(function(c)
		c.group = {
			{ first = "Thrainn", surname = "Mysticae", class = "SHAMAN", rank = rank or 2, group = 1 },
			{ first = "Mira", surname = "Vale", class = "SHAMAN", group = 1 },
		}
		c.inGroup, c.inRaid, c.me = true, true, c.group[1]
		c.reloading = saved ~= nil
		TotemMootCharDB = saved
	end)
	ns.Window.ShowBoard()
	self.c, self.ns, self.panel = c, ns, TotemMootFrame.tabs[1].panel
	self.undo, self.redo = self.panel.undo, self.panel.redo
end

function TestHistory:Click(mouseButton)
	self.c.menu = nil
	self.undo.scripts.OnClick(self.undo, mouseButton or "LeftButton")
end

function TestHistory:Choices(name)
	local list = {}
	for index, element in ipairs(self.ns.Totems.ELEMENTS) do
		list[index] = self.ns.Group.Shown().plan:Choice(name, element)
	end
	return table.concat(list, ",")
end

function TestHistory:Redo()
	self.redo.scripts.OnClick(self.redo, "LeftButton")
end

--- Returns the lines of the tooltip of Undo, or of another button.
function TestHistory:Tip(button)
	button = button or self.undo
	local lines = {}
	GameTooltip.SetText = function(_, text)
		lines[#lines + 1] = text
	end
	GameTooltip.AddLine = GameTooltip.SetText
	button.scripts.OnEnter(button)
	return lines
end

--- Closes and opens the board, a minute later.
function TestHistory:Reopen()
	self.c.now = self.c.now + 60
	self.ns.Window.Toggle()
	self.ns.Window.Toggle()
end

function TestHistory:Pull(id, name)
	self.c.now = self.c.now + 60
	self.c:Fire("ENCOUNTER_START", id, name or "Localized", 242, 20)
end

--- Returns the entries of the restore menu without their times, such as "Onyxia (1 change)".
function TestHistory:Entries()
	self:Click("RightButton")
	local labels = {}
	for index, option in ipairs(self.c.menu.options) do
		labels[index] = option.label:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub(", %d%d:%d%d", "")
	end
	return labels
end

function TestHistory:testUndoGoesBackOneStepAtATime()
	self:Open()
	local Edit = self.ns.Group.Edit
	lu.assertFalse(self.undo.enabled)
	lu.assertEquals(self:Tip(), { "Undo", self.ns.L.UNDO_NOTHING, self.ns.L.UNDO_NO_SAVES })

	Edit(MIRA, "air", "windfury")
	lu.assertTrue(self.undo.enabled)
	Edit(MIRA, "air", "graceofair")
	self.panel.bulk.fillOwn.scripts.OnClick()
	lu.assertEquals(self:Choices(MIRA), "graceofair,,,")
	lu.assertEquals(self:Tip()[2], "Undoes your last change: Fill Own Choice.")

	local redraws = 0
	self.ns.Group.OnChange(function()
		redraws = redraws + 1
	end)
	self:Click()
	lu.assertEquals(redraws, 1)
	lu.assertEquals(self:Choices(MIRA), "graceofair,none,none,none")
	lu.assertEquals(self:Choices(ME), "none,none,none,none")
	lu.assertEquals(self:Tip()[2], "Undoes your last change: Mira, Air.")
	self:Click()
	lu.assertEquals(self:Choices(MIRA), "windfury,none,none,none")
	self:Click()
	lu.assertEquals(self:Choices(MIRA), "none,none,none,none")
	lu.assertFalse(self.undo.enabled)
end

function TestHistory:testRedoGoesForwardAgain()
	self:Open()
	local Edit, L = self.ns.Group.Edit, self.ns.L
	Edit(MIRA, "air", "windfury")
	Edit(MIRA, "air", "graceofair")
	self.panel.bulk.fillOwn.scripts.OnClick()
	lu.assertFalse(self.redo.enabled)
	lu.assertEquals(self:Tip(self.redo), { "Redo", L.REDO_NOTHING })

	for _ = 1, 3 do
		self:Click()
	end
	lu.assertEquals(self:Choices(MIRA), "none,none,none,none")
	lu.assertTrue(self.redo.enabled)
	lu.assertEquals(self:Tip(self.redo), { "Redo", "Redoes the last change you undid: Mira, Air." })
	self:Redo()
	lu.assertEquals(self:Choices(MIRA), "windfury,none,none,none")
	self:Redo()
	lu.assertEquals(self:Choices(MIRA), "graceofair,none,none,none")
	lu.assertEquals(self:Tip(self.redo)[2], "Redoes the last change you undid: Fill Own Choice.")
	self:Redo()
	lu.assertEquals(self:Choices(MIRA), "graceofair,,,")
	lu.assertEquals(self:Choices(ME), ",,,")
	lu.assertFalse(self.redo.enabled)

	self:Click()
	lu.assertEquals(self:Choices(MIRA), "graceofair,none,none,none", "what was redone can be undone")
	lu.assertEquals(self:Tip()[2], "Undoes your last change: Mira, Air.")
end

function TestHistory:testANewChangeEndsRedo()
	self:Open()
	self.ns.Group.Edit(MIRA, "air", "windfury")
	self:Click()
	lu.assertTrue(self.redo.enabled)
	self.ns.Group.Edit(MIRA, "earth", "tremor")
	lu.assertFalse(self.redo.enabled)
	self:Redo()
	lu.assertEquals(self:Choices(MIRA), "none,tremor,none,none")
end

function TestHistory:testRedoLeavesWhatSomeoneElseChanged()
	self:Open()
	local function Set(name, choice)
		self.c.now = self.c.now + 5
		self.ns.Group.Live().plan:Set(name, "air", choice, MIRA, self.c.now)
		self.ns.Group.NotifyChanged()
	end
	-- Mira clears a slot, so that Undo has nothing to do there. Redo must not fill it again.
	self.panel.bulk.fillOwn.scripts.OnClick()
	Set(MIRA, "none")
	self:Click()
	lu.assertEquals(self:Choices(MIRA), "none,none,none,none")
	Set(ME, "windfury")
	self:Redo()
	lu.assertEquals(self:Choices(MIRA), "none,,,")
	lu.assertEquals(self:Choices(ME), "windfury,,,", "changed after Undo")

	self.ns.Group.Edit(ME, "air", "graceofair")
	self:Click()
	lu.assertTrue(self.redo.enabled)
	Set(ME, "natureresist")
	lu.assertFalse(self.redo.enabled, "nothing left to redo")
	lu.assertFalse(self.ns.History.Redo())
	lu.assertEquals(self:Choices(ME), "natureresist,,,")
end

function TestHistory:testAutoFillIsUndoneInOneStep()
	self:Open()
	local fill = self.panel.fill
	self.ns.Group.Edit(MIRA, "earth", "tremor")
	fill.scripts.OnClick(fill)
	fill.popup.accept.scripts.OnClick(fill.popup.accept)
	lu.assertNotEquals(self:Choices(ME), "none,none,none,none")
	lu.assertEquals(self:Tip()[2], "Undoes your last change: Auto Fill.")
	self:Click()
	lu.assertEquals(self:Choices(ME), "none,none,none,none")
	lu.assertEquals(self:Choices(MIRA), "none,tremor,none,none")
end

function TestHistory:testUndoLeavesWhatSomeoneElseChangedSince()
	self:Open()
	self.panel.bulk.fillOwn.scripts.OnClick()
	self.ns.Group.Live().plan:Set(MIRA, "air", "windfury", MIRA, self.c.now + 5)
	self:Click()
	lu.assertEquals(self:Choices(MIRA), "windfury,none,none,none")
	lu.assertEquals(self:Choices(ME), "none,none,none,none")
	lu.assertFalse(self.undo.enabled)
end

function TestHistory:testOnlyTheLatestStepsAreKept()
	self:Open()
	for index = 1, 30 do
		self.ns.Group.Edit(MIRA, "air", index % 2 == 1 and "windfury" or "graceofair")
	end
	local count = 0
	while self.ns.History.Undo() do
		count = count + 1
	end
	lu.assertEquals(count, 20)
end

function TestHistory:testTheExampleRaidHasItsOwnHistory()
	self:Open()
	self.ns.Group.Edit(MIRA, "air", "windfury")
	self:Reopen()
	SlashCmdList.TOTEMMOOT("test")
	lu.assertFalse(self.undo.enabled, "nothing from the real raid")
	lu.assertFalse(self.redo.enabled)
	local before = self:Choices("Rainsong Palehoof")
	self.panel.bulk.unsetAll.scripts.OnClick()
	self:Click()
	lu.assertEquals(self:Choices("Rainsong Palehoof"), before)
	self.ns.Group.Edit("Rainsong Palehoof", "air", "windfury")
	self:Reopen()
	self:Pull(ONYXIA)
	lu.assertEquals(#self.ns.History.Saves(), 0)

	SlashCmdList.TOTEMMOOT("test")
	lu.assertEquals(self.ns.History.UndoLabel(), "Mira, Air")
	for _, save in ipairs(self.ns.History.Saves()) do
		lu.assertNil(save.rows["Rainsong Palehoof"])
	end
end

function TestHistory:testSetsAreSavedForEncountersAndWhenTheBoardCloses()
	self:Open()
	self:Reopen()
	self:Pull(ONYXIA)
	lu.assertEquals(#self.ns.History.Saves(), 0, "nothing to save yet")
	lu.assertFalse(self.undo.enabled)

	self.ns.Group.Edit(MIRA, "air", "windfury")
	self:Pull(ONYXIA)
	self.ns.Group.Edit(MIRA, "earth", "tremor")
	self:Pull(KATHRIS)
	self:Pull(KATHRIS)
	self:Reopen()
	lu.assertEquals(self:Entries(), {
		"Board Closed (no changes)",
		"Kathris the Haunted (no changes)",
		"Onyxia (1 change)",
	}, "latest first")
	lu.assertFalse(self.c.menu.options[1].enabled)
	lu.assertTrue(self.c.menu.options[3].enabled)

	self.ns.Group.Edit(MIRA, "earth", "strength")
	self:Pull(987654, "Someone New")
	self.ns.Group.Edit(MIRA, "earth", nil)
	issecretvalue = function(value)
		return value == CHILLHOWL
	end
	self:Pull(CHILLHOWL)
	issecretvalue = function()
		return false
	end
	lu.assertEquals(self:Entries(), {
		"Encounter (no changes)",
		"Someone New (1 change)",
		"Board Closed (1 change)",
		"Kathris the Haunted (1 change)",
	}, "the last three encounters")
end

--- Closing a board that someone has ruined must not replace the only good set.
function TestHistory:testSeveralSetsFromClosingTheBoardAreKept()
	self:Open()
	self.panel.bulk.fillOwn.scripts.OnClick()
	self.ns.Group.Edit(MIRA, "air", "windfury")
	self:Reopen()
	self.ns.Group.Live().plan:Set(MIRA, "air", "none", MIRA, self.c.now + 5)
	for _ = 1, 5 do
		self:Reopen()
	end
	lu.assertEquals(self:Entries(), { "Board Closed (no changes)", "Board Closed (1 change)" })
	self.c.menu.options[2].pick()
	lu.assertEquals(self:Choices(MIRA), "windfury,,,")
end

function TestHistory:testRestoringCanBeUndone()
	self:Open()
	self.ns.Group.Edit(MIRA, "air", "windfury")
	self.ns.Group.Edit(MIRA, "fire", "")
	self:Pull(WILD_KING)
	self.panel.bulk.unsetAll.scripts.OnClick()
	self.ns.Group.Edit(ME, "earth", "strength")
	lu.assertEquals(self:Entries(), { "The Wild King (3 changes)" })

	local lines = {}
	GameTooltip_SetTitle = function(_, text)
		lines[#lines + 1] = text
	end
	GameTooltip_AddNormalLine = GameTooltip_SetTitle
	self.c.menu.options[1].showTooltip(GameTooltip)
	lu.assertEquals(lines, { "The Wild King", "Mira: Windfury, Own Choice", "Thrainn: Not Set" })

	self.c.menu.options[1].pick()
	lu.assertEquals(self:Choices(MIRA), "windfury,none,none,")
	lu.assertEquals(self:Choices(ME), "none,none,none,none")
	lu.assertEquals(self:Tip()[2], "Undoes your last change: Restore Totems.")
	self:Click()
	lu.assertEquals(self:Choices(MIRA), "none,none,none,none")
	lu.assertEquals(self:Choices(ME), "none,strength,none,none")
	lu.assertEquals(self:Tip(self.redo)[2], "Redoes the last change you undid: Restore Totems.")
	self:Redo()
	lu.assertEquals(self:Choices(MIRA), "windfury,none,none,")
end

function TestHistory:testAClickOpensTheListWhenThereIsNothingToUndo()
	self:Open(0)
	self.ns.Group.Live().plan:Set(MIRA, "air", "windfury", MIRA, 5)
	self.ns.Group.Live().plan:Set(ME, "air", "graceofair", MIRA, 5)
	self:Reopen()
	lu.assertTrue(self.undo.enabled)
	lu.assertEquals(self:Tip(), { "Undo", self.ns.L.UNDO_NOTHING, self.ns.L.UNDO_CLICK })
	for _, name in ipairs({ MIRA, ME }) do
		self.ns.Group.Live().plan:Set(name, "air", "none", MIRA, 6)
	end
	self:Click()
	lu.assertStrContains(self.c.menu.options[1].label, "(1 change)", "only the slots this player may edit")
	self.c.menu.options[1].pick()
	lu.assertEquals(self:Choices(ME), "graceofair,none,none,none")
	lu.assertEquals(self:Choices(MIRA), "none,none,none,none")
	lu.assertEquals(self:Tip()[3], self.ns.L.UNDO_RIGHT_CLICK)
end

function TestHistory:testSetsSurviveAReloadAndEndWithTheGroup()
	self:Open()
	self.ns.Group.Edit(MIRA, "air", "windfury")
	self:Pull(ONYXIA)
	self:Open(2, TotemMootCharDB)
	self.ns.Group.Edit(MIRA, "air", nil)
	lu.assertEquals(self:Entries(), { "Onyxia (1 change)" })
	self.c.menu.options[1].pick()
	lu.assertEquals(self:Choices(MIRA), "windfury,none,none,none")

	self.c.group, self.c.inGroup, self.c.inRaid = {}, false, false
	self.c:Fire("GROUP_ROSTER_UPDATE")
	lu.assertEquals(TotemMootCharDB.group.saves, {})
	lu.assertFalse(self.undo.enabled)
	lu.assertFalse(self.redo.enabled)
end

--- An assistant clears everyone's totems. The leader restores them, and every client agrees.
function TestHistory:testTheLeaderRestoresWhatAnAssistantCleared()
	local raid = Raid.New({
		{ first = "Lead", surname = "One", class = "WARRIOR", rank = 2 },
		{ first = "Assist", surname = "Two", rank = 1, group = 2 },
		{ first = "Sham", surname = "Three" },
		{ first = "Other", surname = "Four", group = 2 },
	})
	raid:Run(40)
	raid:Edit("Lead", "Sham", "air", "windfury")
	raid:Edit("Lead", "Other", "air", "graceofair")
	raid:Edit("Assist", "Assist", "earth", "strength")
	raid:Run(10)
	for _, player in pairs(raid.players) do
		player.client:Fire("ENCOUNTER_START", ONYXIA, "Onyxia", 242, 20)
	end

	local assist, lead = raid.players.Assist.ns, raid.players.Lead.ns
	local edits = {}
	for _, member in ipairs({ "Assist Two", "Sham Three", "Other Four" }) do
		for _, element in ipairs(assist.Totems.ELEMENTS) do
			edits[#edits + 1] = { name = member, element = element, key = "none" }
		end
	end
	assist.Group.EditAll(edits, "Unset All")
	raid:Run(10)
	local function Totems(first)
		local plan, list = raid.players[first].ns.Group.Live().plan, {}
		for _, name in ipairs({ "Sham Three", "Other Four" }) do
			list[#list + 1] = plan:Totem(name, "air") or "-"
		end
		list[#list + 1] = plan:Totem("Assist Two", "earth") or "-"
		return table.concat(list, " ")
	end
	lu.assertEquals(Totems("Lead"), "- - -")

	local save = lead.History.Saves()[1]
	lu.assertEquals(save.name, "Onyxia")
	lu.assertEquals(#lead.History.Changes(save), 3)
	lead.History.Restore(save)
	raid:Run(20)
	for first in pairs(raid.players) do
		lu.assertEquals(Totems(first), "windfury graceofair strength", first)
	end
end
