--- Tests locked slots: the toggles on My Macros, the Moot Board, everything that has to leave them
-- alone, and how they reach the rest of the group.

local lu = require("luaunit")
local shaman = require("shaman")
local Raid = require("raid")

TestLocks = {}

local MIRA, ME = "Mira Vale", "Thrainn Mysticae"
local WILD_KING, DECAY = 3349, 3344
local SETTLE = 40 -- seconds; longer than any delay in Sync/Group.lua

--- Opens the Moot Board as the leader of a raid with one other shaman.
local function Open(rank)
	local c, ns = shaman.Start(function(c)
		c.group = {
			{ first = "Thrainn", surname = "Mysticae", class = "SHAMAN", rank = rank or 2, group = 1 },
			{ first = "Mira", surname = "Vale", class = "SHAMAN", group = 2 },
		}
		c.inGroup, c.inRaid, c.me = true, true, c.group[1]
	end)
	ns.Window.ShowBoard()
	return c, ns, TotemMootFrame.tabs[1].panel
end

--- Locks slots as another shaman, with a message like the one their client sends.
local function Lock(c, ns, name, locked)
	local known = {}
	for key in pairs(ns.Totems.byKey) do
		known[key] = true
	end
	local hello = { known = known, follows = true, refused = {}, openTo = {}, locked = locked, version = "1.0.0" }
	c:Fire("CHAT_MSG_ADDON", ns.Transport.PREFIX, ns.Codec.EncodeHello(hello), "RAID", name)
	c:RunTimers()
end

--- Lets the player's own hello be sent, and returns the last message.
local function LastMessage(c)
	for _ = 1, 5 do
		c:RunTimers()
	end
	return c.addonMessages[#c.addonMessages]
end

local function Click(widget)
	widget.scripts.OnClick(widget)
end

local function Labels(menu)
	local labels = {}
	for index, option in ipairs(menu.options) do
		labels[index] = option.label:gsub("|T.-|t ?", "")
	end
	return labels
end

local function Choose(menu, label)
	for index, text in ipairs(Labels(menu)) do
		if text:find(label, 1, true) then
			return menu.options[index].pick()
		end
	end
	error("no menu option " .. label)
end

local function Tip(widget)
	local lines = {}
	GameTooltip.SetText = function(_, text)
		lines[#lines + 1] = text
	end
	GameTooltip.AddLine = GameTooltip.SetText
	widget.scripts.OnEnter(widget)
	return lines
end

local function Cell(ns, board, name, element)
	for _, row in ipairs(board.list.rows) do
		if row.shown and row.name == name then
			for column, other in ipairs(ns.Totems.ELEMENTS) do
				if other == element then
					return row.cells[column]
				end
			end
		end
	end
end

local function Choices(ns, name)
	local list = {}
	for index, element in ipairs(ns.Totems.ELEMENTS) do
		list[index] = ns.Group.Shown().plan:Choice(name, element)
	end
	return table.concat(list, ",")
end

-------------------------------------------------------------------------------
-- My Macros
-------------------------------------------------------------------------------

--- Row `position` of My Macros.
local function MacroRow(ns, position)
	ns.Window.Open("macros")
	return TotemMootFrame.tabs[2].panel.rows[position]
end

local function Tick(checkbox, checked)
	checkbox:SetChecked(checked)
	checkbox.scripts.OnClick(checkbox)
end

function TestLocks:testNothingIsLockedByDefault()
	local _, ns = Open()
	for position = 1, 4 do
		lu.assertFalse(MacroRow(ns, position).locked.checked)
	end
	lu.assertEquals(ns.Loadout.LockedChoices(), {})
end

function TestLocks:testALockedElementUsesThePreferenceUntilItIsUnlocked()
	local c, ns = Open(0)
	ns.Loadout.SetPick("air", "grounding")
	ns.MacroWriter.OptIn("air")
	c.group[2].rank = 2
	c:Fire("GROUP_ROSTER_UPDATE")
	c:RunTimers()
	local function Assign(at)
		ns.Group.Live().plan:Merge(ME, "air", { totem = "windfury", by = MIRA, at = at })
		ns.Apply.Request()
	end
	Assign(1)
	lu.assertStrContains(c:Macro("Moot Air"), "Windfury")

	local row = MacroRow(ns, 1)
	lu.assertTrue(row.difference.shown)
	lu.assertEquals(Tip(row.locked), { "Lock Air", ns.L.TIP_LOCK })
	Tick(row.locked, true)
	lu.assertStrContains(c:Macro("Moot Air"), "Grounding")
	lu.assertFalse(row.difference.shown, "nothing is assigned to a locked slot")
	lu.assertEquals(row.status.text.text_, "")
	Assign(2)
	lu.assertStrContains(c:Macro("Moot Air"), "Grounding")

	Tick(row.locked, false)
	lu.assertStrContains(c:Macro("Moot Air"), "Windfury") -- assignments are used again
	lu.assertEquals(ns.Settings.character.locked, {})
end

function TestLocks:testALockWaitsForTheEndOfCombat()
	local c, ns = Open(0)
	ns.Loadout.SetPick("air", "grounding")
	ns.MacroWriter.OptIn("air")
	ns.Group.Edit(ME, "air", "windfury")
	lu.assertStrContains(c:Macro("Moot Air"), "Windfury")
	c:EnterCombat()
	ns.Group.SetMyLock("air", true)
	lu.assertStrContains(c:Macro("Moot Air"), "Windfury")
	c:LeaveCombat()
	lu.assertStrContains(c:Macro("Moot Air"), "Grounding")
end

function TestLocks:testLocksWorkAloneAndAreKept()
	local _, ns = shaman.Start()
	Tick(MacroRow(ns, 1).locked, true)
	lu.assertEquals(ns.Loadout.LockedChoices(), { air = ns.Assignments.OWN_CHOICE }, "no preference")
	local saved = TotemMootCharDB
	_, ns = shaman.Start(function()
		TotemMootCharDB = saved
	end)
	lu.assertTrue(ns.Loadout.IsLocked("air"))
end

-------------------------------------------------------------------------------
-- The Moot Board
-------------------------------------------------------------------------------

function TestLocks:testALockedSlotOnTheBoard()
	local c, ns, board = Open()
	Lock(c, ns, MIRA, { water = "manaspring", air = "" })
	local cell = Cell(ns, board, MIRA, "water")
	lu.assertEquals(cell.label.text_, "Mana Spring")
	lu.assertTrue(cell.lock.shown)
	lu.assertEquals(cell.lock.atlas, "QuestSharing-Padlock")
	lu.assertFalse(cell.warning.shown)
	lu.assertFalse(cell.highlight.shown)
	lu.assertFalse(Cell(ns, board, MIRA, "earth").lock.shown)
	lu.assertEquals(Tip(cell), { "Mana Spring Totem", "Mira Vale, Water", ns.L.TIP_SLOT_LOCKED })
	Click(cell)
	lu.assertNil(c.menu, "not even for the leader")
	lu.assertFalse(ns.Group.Edit(MIRA, "water", "healingstream"))
	lu.assertEquals(Cell(ns, board, MIRA, "air").label.text_, ns.L.OWN_CHOICE)
	lu.assertTrue(Cell(ns, board, MIRA, "air").lock.shown)

	Click(Cell(ns, board, MIRA, "earth"))
	lu.assertNotNil(c.menu, "the other slots are as usual")
end

--- The lock takes the place of the warning sign, and the background keeps the warning's color.
function TestLocks:testALockedSlotKeepsTheColorOfAWarning()
	local c, ns, board = Open()
	local locked, open = Cell(ns, board, MIRA, "earth"), Cell(ns, board, ME, "earth")
	for _, cell in ipairs({ locked, open }) do
		cell.background.SetColorTexture = function(self, ...)
			self.color = { ... }
		end
	end
	Lock(c, ns, MIRA, { earth = "strength" })
	ns.Group.Edit(ME, "earth", "strength")
	for _, cell in ipairs({ locked, open }) do
		lu.assertEquals(cell.problem.severity, "high")
		lu.assertEquals(cell.background.color, ns.Widgets.PROBLEM_COLOR.high)
		lu.assertEquals(cell.lock.shown, cell == locked)
		lu.assertEquals(cell.warning.shown, cell == open)
	end
	lu.assertEquals(locked.label.width, open.label.width, "both leave room for the icon")
	lu.assertStrContains(table.concat(Tip(locked), "\n"), "Strength of Earth Totem")
	lu.assertEquals(board.status.text_, ns.L.CLASHES:format(2))
end

function TestLocks:testYourOwnLockedSlotChangesYourPreference()
	local c, ns, board = Open(0)
	ns.Loadout.SetPick("water", "manaspring")
	ns.Group.SetMyLock("water", true)
	lu.assertStrContains(LastMessage(c), ";lock=w5675")
	local cell = Cell(ns, board, ME, "water")
	lu.assertEquals(cell.label.text_, "Mana Spring")
	lu.assertTrue(cell.lock.shown and cell.highlight.shown)
	local lines = Tip(cell)
	lu.assertEquals({ lines[3], lines[4] }, { ns.L.TIP_SLOT_LOCKED_MINE, ns.L.TIP_CLICK })

	Click(cell)
	lu.assertEquals(Labels(c.menu)[1], ns.L.OWN_CHOICE, "without Not Set")
	Choose(c.menu, "healingstream") -- the client has no name for it
	lu.assertEquals(ns.Loadout.Pick("water"), "healingstream")
	lu.assertEquals(cell.label.text_, "healingstream")
	lu.assertStrContains(LastMessage(c), ";lock=w5394")

	Choose(c.menu, ns.L.OWN_CHOICE)
	lu.assertNil(ns.Loadout.Pick("water"))
	lu.assertEquals(cell.label.text_, ns.L.OWN_CHOICE)
	Choose(MacroRow(ns, 3).dropdown, "Mana Spring")
	lu.assertEquals(ns.Group.Shown().plan:Choice(ME, "water"), "manaspring", "from My Macros too")
	lu.assertNil(ns.Group.Shown().plan:Cell(ME, "water"), "it isn't an assignment")
end

function TestLocks:testTheExampleRaidHasALockedSlot()
	local _, ns = shaman.Start()
	ns.Loadout.SetPick("air", "grounding")
	ns.Group.SetMyLock("air", true)
	SlashCmdList.TOTEMMOOT("test")
	local locked = 0
	for _, row in ipairs(TotemMootFrame.tabs[1].panel.list.rows) do
		for _, cell in ipairs(row.cells) do
			locked = locked + (cell.lock.shown and 1 or 0)
		end
	end
	lu.assertEquals(locked, 1, "the player's own locks aren't part of the example")
	lu.assertFalse(ns.Group.Edit("Tidecaller Reedwind", "water", "healingstream"))
	lu.assertTrue(ns.Group.Edit("Tidecaller Reedwind", "air", "windfury"))
end

-------------------------------------------------------------------------------
-- Everything that assigns totems
-------------------------------------------------------------------------------

function TestLocks:testTheBoardButtonsLeaveLockedSlotsAlone()
	local c, ns, board = Open()
	Lock(c, ns, MIRA, { water = "manaspring", air = "" })
	ns.Loadout.SetPick("fire", "searing")
	ns.Group.SetMyLock("fire", true)
	local function Press(button)
		button.scripts.OnClick(button)
	end
	Press(board.bulk.fillOwn)
	lu.assertEquals(Choices(ns, MIRA), ",,manaspring,")
	lu.assertEquals(Choices(ns, ME), ",,,searing")
	Press(board.bulk.clearOwn)
	lu.assertEquals(Choices(ns, MIRA), ",none,manaspring,none")
	lu.assertEquals(Choices(ns, ME), "none,none,none,searing", "nor the player's own")
	lu.assertFalse(board.bulk.clearOwn.enabled, "only a locked one is left")
	ns.Group.Edit(MIRA, "earth", "tremor")
	Press(board.bulk.unsetAll)
	lu.assertEquals(Choices(ns, MIRA), ",none,manaspring,none")
	lu.assertFalse(board.bulk.unsetAll.enabled)
end

function TestLocks:testFillGapsLeavesLockedSlotsAlone()
	local c, ns, board = Open()
	Lock(c, ns, MIRA, { water = "healingstream", air = "graceofair", earth = "stoneskin" })
	ns.Settings.account.encounter = WILD_KING
	ns.Group.NotifyChanged()
	Click(board.fill)
	Click(board.fill.popup.accept)
	lu.assertEquals(Choices(ns, MIRA), "graceofair,stoneskin,healingstream,none")
	lu.assertStrContains(Choices(ns, ME), "windfury,strength", nil, "Grace of Air is covered already")
	lu.assertTrue(board.fill.enabled, "something is still missing")
end

function TestLocks:testRecommendedTotemsAreNotAssignedToLockedSlots()
	local c, ns, board = Open()
	ns.Options.Set("totemsByGroup", false)
	ns.Settings.account.encounter = DECAY
	Lock(c, ns, MIRA, { water = "diseasecleansing", earth = "tremor" })
	ns.Group.SetMyLock("earth", true)
	local chips = {}
	for _, chip in ipairs(board.encounter.chips) do
		chips[chip.shown and chip.advice.keys[1] or ""] = chip
	end
	Click(chips.windfury)
	lu.assertEquals(#c.menu.options, 3, "two shamans for Windfury, and Mira for Flametongue")
	c.menu = nil
	Click(chips.strength)
	lu.assertNil(c.menu, "both have locked Earth")
	Click(chips.diseasecleansing)
	lu.assertNil(c.menu, "a totem to avoid can't be taken away either")
	lu.assertEquals(chips.diseasecleansing.advice.avoid, true)
end

function TestLocks:testUndoAndSavedSetsLeaveLockedSlotsAlone()
	local c, ns = Open()
	local History = ns.History
	ns.Group.Edit(MIRA, "water", "poisoncleansing")
	ns.Group.EditAll({
		{ name = MIRA, element = "water", key = "manaspring" },
		{ name = MIRA, element = "earth", key = "strength" },
	}, "Two")
	History.OnBoardClosed()
	Lock(c, ns, MIRA, { water = "manaspring" })
	History.Undo()
	lu.assertEquals(Choices(ns, MIRA), "none,none,manaspring,none")
	lu.assertNil(History.UndoLabel(), "the first change can't be undone while the slot is locked")
	History.Redo()
	lu.assertEquals(Choices(ns, MIRA), "none,strength,manaspring,none")

	Lock(c, ns, MIRA, { water = "healingstream" })
	ns.Group.Edit(MIRA, "earth", nil)
	lu.assertEquals(#History.Changes(History.Saves()[1]), 1)
	History.Restore(History.Saves()[1])
	lu.assertEquals(Choices(ns, MIRA), "none,strength,healingstream,none")
end

function TestLocks:testUndoIsOffWhenItsOnlySlotIsLocked()
	local c, ns, board = Open()
	ns.Group.Edit(MIRA, "water", "manaspring")
	lu.assertTrue(board.undo.enabled)
	Lock(c, ns, MIRA, { water = "manaspring" })
	lu.assertFalse(board.undo.enabled)
	Lock(c, ns, MIRA, {})
	lu.assertTrue(board.undo.enabled)
end

--- Whatever assigns totems goes through EditAll.
function TestLocks:testNoFunctionCanAssignToALockedSlot()
	local c, ns = Open()
	Lock(c, ns, MIRA, { water = "manaspring" })
	ns.Group.SetMyLock("water", true)
	lu.assertFalse(ns.Group.EditAll({
		{ name = MIRA, element = "water", key = "healingstream" },
		{ name = ME, element = "water", key = "healingstream" },
	}, "Two"))
	lu.assertEquals(ns.Group.Live().plan.rows, {})
end

-------------------------------------------------------------------------------
-- The rest of the group
-------------------------------------------------------------------------------

local function NewRaid(seed)
	local raid = Raid.New({
		{ first = "Lead", surname = "One", class = "WARRIOR", rank = 2 },
		{ first = "Sham", surname = "Three" },
		{ first = "Other", surname = "Four", group = 2 },
	}, seed)
	raid:Run(SETTLE)
	return raid
end

local function Seen(raid, first)
	return raid.players[first].ns.Group.Shown().plan:Choice("Sham Three", "water")
end

local function LockWater(raid, key)
	local ns = raid.players.Sham.ns
	ns.Loadout.SetPick("water", key)
	ns.Group.SetMyLock("water", true)
end

function TestLocks:testEveryoneSeesALockAndNobodyCanChangeIt()
	local raid = NewRaid()
	local before = raid.sent
	LockWater(raid, "manaspring")
	raid:Run(3)
	lu.assertEquals(raid.sent - before, 1)
	lu.assertEquals(Seen(raid, "Lead"), "manaspring")
	lu.assertFalse(raid:Edit("Lead", "Sham", "water", "poisoncleansing"))
	lu.assertTrue(raid:Edit("Lead", "Sham", "air", "windfury"))

	raid:Join({ first = "Late", surname = "Seven", class = "PRIEST" })
	raid:Reload("Lead")
	raid:Run(SETTLE)
	lu.assertEquals(Seen(raid, "Late"), "manaspring")
	lu.assertEquals(Seen(raid, "Lead"), "manaspring")
	raid:Reload("Sham")
	raid:Run(SETTLE)
	lu.assertTrue(raid.players.Lead.ns.Group.IsLocked("Sham Three", "water"))

	raid.players.Sham.ns.Group.SetMyLock("water", false)
	raid:Run(3)
	lu.assertTrue(raid:Edit("Lead", "Sham", "water", "poisoncleansing"))
end

--- The leader changes the slot at the same moment, before their client knows about the lock.
function TestLocks:testALockHoldsAgainstAChangeMadeAtTheSameTime()
	for seed = 1, 20 do
		local raid = NewRaid(seed)
		local sham = raid.players.Sham
		sham.ns.MacroWriter.OptIn("water")
		LockWater(raid, "manaspring")
		lu.assertTrue(raid:Edit("Lead", "Sham", "water", "poisoncleansing"))
		raid:Run(5)
		for _, first in ipairs({ "Lead", "Sham", "Other" }) do
			lu.assertEquals(Seen(raid, first), "manaspring")
		end
		lu.assertStrContains(sham.client:Macro("Moot Water"), "Mana Spring")
		lu.assertEquals(sham.client.chat, {}, "and there is no notice")
		lu.assertEquals(raid.players.Lead.ns.Group.LatestChange(), nil)

		sham.ns.Group.SetMyLock("water", false)
		raid:Run(5)
		lu.assertEquals(Seen(raid, "Lead"), "poisoncleansing")
		lu.assertEquals(Seen(raid, "Sham"), "poisoncleansing")
	end
end

function TestLocks:testNoNoticeForASlotThatIsLockedRightAfterAChange()
	local raid = NewRaid()
	local sham = raid.players.Sham
	raid:Edit("Lead", "Sham", "water", "poisoncleansing")
	raid:Run(0.8)
	lu.assertEquals(Seen(raid, "Sham"), "poisoncleansing")
	sham.ns.Group.SetMyLock("water", true)
	raid:Run(5)
	lu.assertEquals(sham.client.chat, {})
end

--- The same for a guild member without a rank, whose changes are made by the shaman's client.
function TestLocks:testAMemberWithoutARankCannotChangeALockedSlot()
	local raid = NewRaid()
	for _, member in ipairs(raid.members) do
		member.guild = true
	end
	for _, player in pairs(raid.players) do
		player.ns.Options.Set("followInRaid", { leader = true, assistants = true, guild = true, friends = false })
	end
	raid:RosterChanged()
	raid:Run(SETTLE)
	lu.assertTrue(raid:Edit("Other", "Sham", "air", "windfury"))
	raid:Run(5)
	lu.assertEquals(raid.players.Lead.ns.Group.Shown().plan:Choice("Sham Three", "air"), "windfury")

	LockWater(raid, "manaspring")
	lu.assertTrue(raid:Edit("Other", "Sham", "water", "healingstream"), "they don't know yet")
	raid:Run(10)
	lu.assertEquals(Seen(raid, "Lead"), "manaspring")
	lu.assertNil(raid.players.Sham.ns.Group.Shown().plan:Cell("Sham Three", "water"))
	lu.assertNil(raid.players.Other.ns.Group.Unanswered(), "the lock is the answer")
	lu.assertFalse(raid:Edit("Other", "Sham", "water", "healingstream"))
end

function TestLocks:testLocksAreForgottenWhenTheShamanLeaves()
	local raid = NewRaid()
	LockWater(raid, "manaspring")
	raid:Run(3)
	raid:Leave("Sham")
	raid:Run(3)
	lu.assertEquals(raid.players.Lead.ns.Group.Live().plan.locks["Sham Three"], nil)
	lu.assertEquals(raid.players.Sham.ns.Group.Live().plan.locks["Other Four"], nil)
	lu.assertTrue(raid.players.Sham.ns.Loadout.IsLocked("water"), "but the shaman keeps them")
end
