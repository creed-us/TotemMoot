--- Tests the Moot Board by clicking its controls.

local lu = require("luaunit")
local shaman = require("shaman")

TestBoard = {}

local function Open(group, inRaid)
	local c, ns = shaman.Start(function(c)
		if group then
			c.group, c.inGroup, c.inRaid = group, true, inRaid
			c.me = group[1]
		end
	end)
	SlashCmdList.TOTEMMOOT("")
	return c, ns, TotemMootFrame.tabs[1].panel
end

local function SmallGroup()
	return Open({
		{ first = "Thrainn", surname = "Mysticae", class = "SHAMAN", rank = 2 },
		{ first = "Mira", surname = "Vale", class = "SHAMAN" },
		{ first = "Bran", surname = "Holt", class = "MAGE" },
	}, false)
end

local function Click(widget)
	widget.scripts.OnClick(widget)
end

local function Choose(client, label)
	for _, option in ipairs(client.menu.options) do
		if option.label:find(label, 1, true) then
			return option.pick()
		end
	end
	error("no menu option " .. label)
end

function TestBoard:testGroupShowsShamansAndAppliesAChoice()
	local c, ns, board = SmallGroup()
	lu.assertTrue(board:IsVisible(), "in a group the board comes first")
	lu.assertEquals(#board.list.rows, 2)
	lu.assertEquals(#board.list.headings, 0)
	lu.assertEquals(board.list.rows[1].label.text_, "Mira")

	local cell = board.list.rows[1].cells[1]
	lu.assertEquals(cell.label.text_, ns.L.NOT_SET)
	Click(cell)
	Choose(c, "Windfury")
	lu.assertEquals(cell.label.text_, "Windfury")
	lu.assertStrContains(c.addonMessages[#c.addonMessages], "Mira Vale:a,8512")
	lu.assertStrContains(board.latest.text_, "Mira, Air: Windfury Totem, by Thrainn")

	Click(cell)
	Choose(c, ns.L.OWN_CHOICE)
	lu.assertEquals(cell.label.text_, ns.L.OWN_CHOICE)
end

function TestBoard:testTheColumnsFillTheBoard()
	local _, ns, board = SmallGroup()
	local scroll = board.list.parent
	local inset = scroll.parent
	local _, right = scroll:GetPoint() -- the bottom right corner is set last
	local _, insetRight = inset:GetPoint()
	local left = 8 + 6 -- of the inset, and of the list in it
	lu.assertEquals(left + board.list.width, ns.Board.WIDTH + insetRight + right)
	lu.assertTrue(-right >= 6 + 8, "room for the scroll bar")
end

--- The board follows the game's color-blind mode, also when it is switched while the board is open.
function TestBoard:testColorBlindMode()
	local c, ns, board = SmallGroup()
	for _, name in ipairs({ "Mira Vale", "Thrainn Mysticae" }) do
		ns.Group.Edit(name, "air", "windfury")
	end
	local cell = board.list.rows[1].cells[1]
	local color
	cell.background.SetColorTexture = function(_, ...)
		color = { ... }
	end
	for _, isOn in ipairs({ true, false }) do
		c.colorblind = isOn
		c:Fire("CVAR_UPDATE", "colorblindMode", isOn and "1" or "0")
		lu.assertEquals(color, isOn and { 1, 0.55, 0, 0.55 } or { 0.9, 0.15, 0.1, 0.35 })
	end
	color = nil
	c:Fire("CVAR_UPDATE", "Sound_MasterVolume", "1")
	lu.assertNil(color, "other settings don't redraw the board")
end

function TestBoard:testShiftClickSetsOwnChoiceOnlyWhenTurnedOn()
	local c, ns, board = SmallGroup()
	local cell = board.list.rows[1].cells[1]
	ns.Group.Edit("Mira Vale", "air", "windfury")
	c.shift = true
	Click(cell)
	lu.assertNotNil(c.menu, "off by default, so it opens the menu as usual")
	lu.assertEquals(cell.label.text_, "Windfury")

	ns.Options.Set("shiftOwnChoice", true)
	c.menu = nil
	Click(cell)
	lu.assertNil(c.menu)
	lu.assertEquals(ns.Group.Shown().plan:Choice("Mira Vale", "air"), ns.Assignments.OWN_CHOICE)
	c.shift = false
	Click(cell)
	lu.assertNotNil(c.menu)

	c.menu, c.shift = nil, true
	ns.Group.Edit("Mira Vale", "air", "windfury")
	c.group[1].rank = 0
	c:Fire("GROUP_ROSTER_UPDATE")
	c:RunTimers()
	Click(cell)
	lu.assertEquals(cell.label.text_, "Windfury", "not on a slot we can't edit")
end

function TestBoard:testLockedCellsDoNotOpenAMenu()
	local c, _, board = Open({
		{ first = "Thrainn", surname = "Mysticae", class = "SHAMAN" },
		{ first = "Mira", surname = "Vale", class = "SHAMAN", rank = 2 },
	}, true)
	Click(board.list.rows[1].cells[1]) -- Mira's slot
	lu.assertNil(c.menu)
	Click(board.list.rows[2].cells[1]) -- the player's own slot
	lu.assertNotNil(c.menu)
end

--- A member sees a lock beside the shamans they can't edit. Those slots don't react to the mouse.
function TestBoard:testLockedRowsLookLocked()
	local _, ns, board = Open({
		{ first = "Thrainn", surname = "Mysticae", class = "SHAMAN", rank = 0, group = 1 },
		{ first = "Mira", surname = "Vale", class = "SHAMAN", rank = 2, group = 1 },
	}, true)
	local function Row(name)
		for _, row in ipairs(board.list.rows) do
			if row.name == name then
				return row
			end
		end
	end
	local mine, theirs = Row("Thrainn Mysticae"), Row("Mira Vale")
	lu.assertFalse(mine.lock.shown)
	lu.assertTrue(theirs.lock.shown)
	lu.assertEquals(theirs.lock.atlas, "QuestSharing-Padlock")
	lu.assertTrue(mine.cells[1].highlight.shown)
	lu.assertFalse(theirs.cells[1].highlight.shown)
	lu.assertTrue(theirs.label.width < mine.label.width, "the name leaves room for the lock")

	local lines
	GameTooltip.SetText = function()
		lines = {}
	end
	GameTooltip.AddLine = function(_, text)
		lines[#lines + 1] = text
	end
	for _, frame in ipairs({ theirs.cells[1], theirs.nameArea }) do
		frame.scripts.OnEnter(frame)
		lu.assertEquals(lines[#lines], ns.L.TIP_LOCKED)
	end
	mine.cells[1].scripts.OnEnter(mine.cells[1])
	lu.assertEquals(lines[#lines], ns.L.TIP_CLICK)
	mine.nameArea.scripts.OnEnter(mine.nameArea)
	lu.assertNotEquals(lines[#lines], ns.L.TIP_LOCKED)
end

function TestBoard:testClashesAreMarkedAndExplained()
	local c, ns, board = SmallGroup()
	ns.Group.Edit("Mira Vale", "earth", "strength")
	ns.Group.Edit("Thrainn Mysticae", "earth", "strength")
	lu.assertEquals(board.status.text_, ns.L.CLASHES:format(2))
	local cell = board.list.rows[1].cells[2]
	lu.assertTrue(cell.warning.shown)

	local lines = {}
	GameTooltip.AddLine = function(_, text)
		lines[#lines + 1] = text
	end
	cell.scripts.OnEnter(cell)
	lu.assertStrContains(table.concat(lines, "\n"), "Already covered by Thrainn. Choose another.")
	lu.assertStrContains(table.concat(lines, "\n"), "Changed by Thrainn at")
	lu.assertNotNil(c)
end

function TestBoard:testWindfuryAndFlametongueWarningNamesTheOther()
	local _, ns, board = SmallGroup()
	ns.Group.Edit("Mira Vale", "air", "windfury")
	ns.Group.Edit("Thrainn Mysticae", "fire", "flametongue")
	local lines = {}
	GameTooltip.AddLine = function(_, text)
		lines[#lines + 1] = text
	end
	local cell = board.list.rows[2].cells[4]
	cell.scripts.OnEnter(cell)
	lu.assertItemsEquals({ lines[2] }, { "Overwrites Mira's Windfury. Use only one." })
end

--- Raid-wide clashes are red, others are orange, and a repeated Tremor only gets the icon.
function TestBoard:testWarningColors()
	local _, ns, board = SmallGroup()
	local cell = board.list.rows[1].cells[2]
	local color, text
	cell.background.SetColorTexture = function(_, ...)
		color = { ... }
	end
	GameTooltip.AddLine = function(_, line, ...)
		if line:find("Choose another") or line:find("wasted") then
			text = { line, ... }
		end
	end
	local function Assign(key)
		ns.Group.Edit("Mira Vale", "earth", key)
		ns.Group.Edit("Thrainn Mysticae", "earth", key)
		cell.scripts.OnEnter(cell)
		return cell.warning.shown
	end
	ns.Group.Edit("Mira Vale", "earth", "earthbind")
	local normal = color
	lu.assertFalse(cell.warning.shown)

	lu.assertTrue(Assign("strength"))
	lu.assertEquals(color, { 0.9, 0.15, 0.1, 0.35 })
	lu.assertEquals({ unpack(text, 2, 4) }, { 1, 0.3, 0.3 })
	lu.assertTrue(Assign("stoneskin"))
	lu.assertEquals(color, { 1, 0.6, 0.1, 0.3 })
	lu.assertEquals({ unpack(text, 2, 4) }, { 1, 0.6, 0.2 })
	lu.assertTrue(Assign("tremor"))
	lu.assertEquals(color, normal, "only the icon")
	lu.assertEquals(text[1], "Thrainn has the same totem in this group. The second one may be wasted.")
	lu.assertEquals(board.status.text_, ns.L.CLASHES:format(2))
	lu.assertFalse(Assign("stoneclaw"))
	lu.assertEquals(color, normal)
end

function TestBoard:testRolesAreShownAndFollowChanges()
	local c, _, board = SmallGroup()
	local row = board.list.rows[1]
	lu.assertFalse(row.role.shown, "no role assigned")

	c.group[2].role = "HEALER"
	c:Fire("PLAYER_ROLES_ASSIGNED")
	c:RunTimers()
	lu.assertTrue(row.role.shown)
	lu.assertEquals(row.role.atlas, "icon-HEALER")
	c.group[2].role = "TANK"
	c:Fire("PLAYER_ROLES_ASSIGNED")
	c:RunTimers()
	lu.assertEquals(row.role.atlas, "icon-TANK", "a shaman may tank")
	c.group[2].role = "HEALER"
	c:Fire("PLAYER_ROLES_ASSIGNED")
	c:RunTimers()

	local lines = {}
	GameTooltip.SetText = function(_, text)
		lines[#lines + 1] = text
	end
	GameTooltip.AddLine = GameTooltip.SetText
	row.nameArea.scripts.OnEnter(row.nameArea)
	lu.assertEquals(lines, { "Mira Vale", "Healer" })
end

function TestBoard:testTheExampleIsAFiveGroupRaidWithoutShamanTanks()
	local _, ns = Open()
	SlashCmdList.TOTEMMOOT("test")
	local seen = {}
	for _, row in ipairs(TotemMootFrame.tabs[1].panel.list.rows) do
		lu.assertTrue(row.role.shown)
		seen[row.role.atlas] = true
	end
	lu.assertEquals(seen, { ["icon-HEALER"] = true, ["icon-DAMAGER"] = true })
	lu.assertEquals(#TotemMootFrame.tabs[1].panel.list.headings, 5)

	local group, kinds = ns.Group.Shown(), {}
	for _, row in pairs((ns.Conflicts.Find(group.roster.shamans, group.plan, group.known))) do
		for _, problem in pairs(row) do
			kinds[problem.kind] = problem.severity
		end
	end
	lu.assertEquals(kinds, { duplicate = "high", exclusive = "high", unknown = "medium", repeated = "low" })
end

function TestBoard:testTotemMenusAreGroupedByEffect()
	local c, ns, board = SmallGroup()
	Click(board.list.rows[1].cells[1])
	lu.assertEquals(c.menu.titles, { "Mira: Air", "Raid", "Group", "Damage & Utility" })
	Click(TotemMootFrame.tabs[2].button)
	local macros = TotemMootFrame.tabs[2].panel
	lu.assertEquals(macros.rows[1].dropdown.titles, { "Raid", "Group" }, "no heading without totems under it")

	board.options.options[1].pick()
	lu.assertFalse(ns.Settings.account.options.groupByEffect)
	lu.assertFalse(TotemMootDB.options.groupByEffect, "remembered")
	Click(board.list.rows[1].cells[1])
	lu.assertEquals(c.menu.titles, { "Mira: Air" })
	lu.assertEquals(#c.menu.options, 8, "grouping never loses a totem")
end

function TestBoard:testEveryTotemHasAnEffectHeading()
	local _, ns = Open()
	local expected = { searing = true, magma = true, stoneclaw = true, earthbind = true, sentry = true }
	for key, totem in pairs(ns.Totems.byKey) do
		local effect = ns.Totems.Effect(totem)
		lu.assertNotEquals(ns.L["EFFECT_" .. effect], "EFFECT_" .. effect)
		lu.assertEquals(effect == "other", expected[key] or false, key)
	end
end

function TestBoard:testUnlearnedTotemsCanBeHidden()
	local c, ns, board = SmallGroup()
	ns.Group.Shown().known["Mira Vale"] = { windfury = true }
	ns.Group.Edit("Mira Vale", "air", "sentry")
	Click(board.list.rows[1].cells[1])
	lu.assertEquals(#c.menu.options, 8)
	board.options.options[2].pick()
	Click(board.list.rows[1].cells[1])
	lu.assertEquals(#c.menu.options, 4, "not set, own choice, Windfury, and the one already assigned")
end

function TestBoard:testEveryOptionHasText()
	local _, ns = Open()
	for option in pairs(ns.Settings.account.options) do
		lu.assertNotEquals(ns.L["OPTION_" .. option], "OPTION_" .. option)
	end
end

function TestBoard:testSharedFirstNamesAreShownInFull()
	local _, ns = SmallGroup()
	local roster = { members = { ["Mira Vale"] = {}, ["Mira Stone"] = {}, ["Bran Holt"] = {} } }
	lu.assertEquals(ns.Roster.ShortName(roster, "Mira Vale"), "Mira Vale")
	lu.assertEquals(ns.Roster.ShortName(roster, "Bran Holt"), "Bran")
	lu.assertEquals(ns.Roster.ShortName(roster, "Gone Away"), "Gone")
end

function TestBoard:testExampleRaidIsNeverSentSavedOrUsed()
	local c, ns = Open()
	ns.MacroWriter.OptIn("air")
	SlashCmdList.TOTEMMOOT("test")
	local board = TotemMootFrame.tabs[1].panel
	lu.assertTrue(board:IsVisible())
	lu.assertEquals(#board.list.rows, 7)
	lu.assertEquals(#board.list.headings, 5)
	lu.assertFalse(board.list.headings[1].bar.shown, "only between groups")
	lu.assertTrue(board.list.headings[2].bar.shown)
	lu.assertEquals(board.status.text_, ns.L.BOARD_PREVIEW)

	lu.assertTrue(ns.Group.Edit("Thrainn Mysticae", "air", "windfury"))
	ns.Apply.Request()
	c:RunTimers()
	lu.assertEquals(c.addonMessages, {})
	lu.assertEquals(c.writes, 0)
	lu.assertEquals(TotemMootCharDB.group.rows, {})

	Click(board.preview)
	lu.assertFalse(ns.Group.IsPreview())
	lu.assertEquals(board.empty.text_, ns.L.BOARD_SOLO)
	lu.assertFalse(board.list.rows[1].shown)
end

function TestBoard:testTheExampleRaidShowsEveryGroupCondition()
	local _, ns = Open()
	SlashCmdList.TOTEMMOOT("test")
	local group, board = ns.Group.Shown(), TotemMootFrame.tabs[1].panel
	local perGroup, missing = ns.EncounterStrip.PerGroup(), {}
	lu.assertEquals(#perGroup, 3)
	for index in ipairs(board.list.headings) do
		missing[index] = #perGroup
		for _, advice in ipairs(perGroup) do
			local isAssigned = false
			for _, shaman in ipairs(group.roster.shamans) do
				local key = group.plan:Totem(shaman.name, ns.Totems.byKey[advice.keys[1]].element)
				isAssigned = isAssigned or shaman.group == index and key == advice.keys[1]
			end
			missing[index] = missing[index] - (isAssigned and 1 or 0)
		end
	end
	lu.assertEquals(missing, { 3, 1, 3, 1, 0 })
	for index, heading in ipairs(board.list.headings) do
		lu.assertEquals(heading.note.text_, index == 3 and ns.L.GROUP_NO_SHAMAN or "")
	end
end

function TestBoard:testTheExampleRaidHasToScroll()
	local _, ns = Open()
	SlashCmdList.TOTEMMOOT("test")
	local board = TotemMootFrame.tabs[1].panel
	local visible = ns.Board.HEIGHT - 108 - 74 - 10 -- without the space above, below and inside the inset
	local ownRow = 30 -- a player who isn't a shaman has no row
	lu.assertTrue(board.list.height - ownRow > visible)
end

function TestBoard:testJoiningAGroupEndsTheExample()
	local c, ns = Open()
	SlashCmdList.TOTEMMOOT("test")
	local board = TotemMootFrame.tabs[1].panel
	c.group = { c.me, { first = "Mira", surname = "Vale", class = "SHAMAN", rank = 2 } }
	c.me.class, c.inGroup = "SHAMAN", true
	c:Fire("GROUP_ROSTER_UPDATE")
	c:RunTimers()
	lu.assertFalse(ns.Group.IsPreview())
	lu.assertEquals(board.list.rows[1].label.text_, "Mira")
end

function TestBoard:testShamansNotFollowingAreGreyedOutButCanBeAssigned()
	local c, ns, board = SmallGroup()
	local row = board.list.rows[1]
	ns.Group.Shown().notFollowing["Mira Vale"] = true
	Click(row.cells[1])
	Choose(c, "Windfury")
	lu.assertEquals(row.note.text_, ns.L.NOTE_IGNORES)
	lu.assertEquals(row.cells[1].label.text_, "Windfury")
	lu.assertTrue(row.cells[1].icon.desaturated)
	lu.assertFalse(board.list.rows[2].cells[1].icon.desaturated or false)
	lu.assertEquals(board.list.rows[2].note.text_, "")
end

--- Opens My Macros as Mira, after the leader has assigned one of Mira's totems.
local function AssignedByTheLeader(element, key)
	local c, ns = Open({
		{ first = "Mira", surname = "Vale", class = "SHAMAN" },
		{ first = "Bran", surname = "Holt", class = "MAGE", rank = 2 },
	}, false)
	ns.Group.Live().plan:Set("Mira Vale", element, key, "Bran Holt", 1)
	ns.Window.Open("macros")
	return c, ns, TotemMootFrame.tabs[2].panel
end

--- Clears the leader's entry in the dropdown for groups.
local function FollowNobody(macros)
	local dropdown = macros.follow.inGroup
	lu.assertEquals(dropdown.getText(), "Leader, Trusted")
	lu.assertTrue(dropdown.options[1].selected)
	dropdown.options[1].pick()
	lu.assertEquals(dropdown.getText(), "Trusted") -- the trusted list is empty
	lu.assertFalse(dropdown.options[1].selected)
end

function TestBoard:testMyMacrosPointsOutADifferentAssignment()
	local c, ns, macros = AssignedByTheLeader("air", "windfury")
	ns.Loadout.SetPick("air", "grounding")
	macros:Refresh()
	local tip, lines = macros.rows[1].difference, {}
	GameTooltip.SetText = function(_, text)
		lines = { text }
	end
	GameTooltip.AddLine = function(_, text)
		table.insert(lines, text)
	end
	lu.assertTrue(tip.shown)
	lu.assertFalse(macros.rows[2].difference.shown, "nothing assigned")
	tip.scripts.OnEnter(tip)
	lu.assertEquals(lines, { "Bran Holt assigned Windfury Totem.", "Your macros use it instead of Grounding Totem." })

	FollowNobody(macros)
	lu.assertTrue(tip.shown, "also when it isn't used")
	tip.scripts.OnEnter(tip)
	lu.assertEquals(lines[2], "You're not following group assignments. Your macros use Grounding Totem.")

	ns.Loadout.SetPick("air", "windfury")
	macros:Refresh()
	lu.assertFalse(tip.shown, "no difference")

	-- The player follows nobody, and the leader changes what they set on the board themselves.
	ns.Group.Edit("Mira Vale", "air", "grounding")
	ns.Settings.character.group.replaced.air = { ["Mira Vale"] = ns.Group.Live().plan:Cell("Mira Vale", "air") }
	ns.Group.Live().plan:Set("Mira Vale", "air", "windfury", "Bran Holt", 1)
	macros:Refresh()
	lu.assertTrue(tip.shown)
	tip.scripts.OnEnter(tip)
	lu.assertEquals(lines[2], "You're not following group assignments. Your macros use Grounding Totem.")
end

function TestBoard:testMyMacrosSaysWhoAssignedATotem()
	local c, _, macros = AssignedByTheLeader("earth", "strength")
	lu.assertTrue(macros:IsVisible())
	lu.assertFalse(TotemMootFrame.tabs[1].panel:IsVisible())
	lu.assertStrContains(macros.rows[2].status.text.text_, "Bran Holt assigned Strength of Earth Totem")

	FollowNobody(macros)
	lu.assertEquals(macros.rows[2].status.text.text_, "")
	lu.assertEquals(c.writes, 0)
end

--- Without a text for a warning, the board would show the name of the missing key.
function TestBoard:testEveryBoardMessageHasText()
	local _, ns = Open()
	for _, key in ipairs({
		"PROBLEM_duplicate",
		"PROBLEM_exclusive",
		"PROBLEM_unknown",
		"PROBLEM_avoid",
		"PROBLEM_repeated",
		"SHARING_blocked",
		"SHARING_failed",
	}) do
		lu.assertNotEquals(ns.L[key], key)
	end
	for _, file in ipairs({ "UI/Board.lua", "UI/MyMacros.lua", "UI/Window.lua", "Sync/Group.lua", "Core/Addon.lua" }) do
		local handle = assert(io.open(file))
		for key in handle:read("*a"):gmatch("L%.([%w_]+)") do
			lu.assertNotEquals(ns.L[key], key, file)
		end
		handle:close()
	end
end
