--- Tests controller support. The simulated client raises an error if the addon opens one of the game's own
-- menus with a controller, or registers anything in combat.

local lu = require("luaunit")
local shaman = require("shaman")

TestGamepad = {}

local MIRA = "Mira Vale"
local ONYXIA = 1084

--- Opens the window on a tab, in a raid with two shamans.
function TestGamepad:Open(tab, hasController)
	local c, ns = shaman.Start(function(c)
		c.gamepad = hasController ~= false
		c.group = {
			{ first = "Thrainn", surname = "Mysticae", class = "SHAMAN", rank = 2, group = 1 },
			{ first = "Mira", surname = "Vale", class = "SHAMAN", group = 1 },
			{ first = "Aldric", surname = "Dawn", class = "PALADIN", group = 2 },
		}
		c.inGroup, c.inRaid, c.me = true, true, c.group[1]
		TotemMootFrame, TotemMootTrustedFrame, TotemMootMinimapButton = nil, nil, nil
	end)
	ns.Window.Open(tab or "board")
	self.c, self.ns = c, ns
	self.window, self.host = TotemMootFrame, TotemMootFrame.parent
	self.board = TotemMootFrame.tabs[1].panel
	self.macros = TotemMootFrame.tabs[2].panel
end

--- Compares two frames. LuaUnit's own functions would print every connected frame if they differ, which
-- takes minutes.
local function Same(actual, expected, message)
	lu.assertTrue(actual == expected, message or "a different frame")
end

local function Click(button, ...)
	button.scripts.OnClick(button, ...)
end

--- Returns the open list: the only child of the host that has the D-pad.
function TestGamepad:List()
	local list = self.c.focus.children[1]
	lu.assertTrue(list.shown and list.lines ~= nil, "a list has the D-pad")
	return list
end

--- Returns the text of the lines in the open list. The ones that are ticked start with a star.
function TestGamepad:Lines()
	local lines = {}
	for _, line in ipairs(self:List().lines) do
		if line.shown then
			lines[#lines + 1] = (line.tick.shown and "*" or "") .. line.label.text_:gsub("|T.-|t ", "")
		end
	end
	return lines
end

--- Clicks the line whose text contains `text`.
function TestGamepad:Pick(text)
	for _, line in ipairs(self:List().lines) do
		if line.shown and line.label.text_:find(text, 1, true) then
			lu.assertTrue(line.enabled)
			Click(line)
			return
		end
	end
	error("no line " .. text)
end

--- Returns the text of the line that the D-pad was moved to.
function TestGamepad:Selected()
	return (self.c.selected.label.text_:gsub("|T.-|t ", ""))
end

function TestGamepad:Slot(row, element)
	for column, name in ipairs(self.ns.Totems.ELEMENTS) do
		if name == element then
			return self.board.list.rows[row].cells[column]
		end
	end
end

function TestGamepad:testNothingChangesWithAMouse()
	self:Open("board", false)
	Click(self:Slot(1, "air"))
	lu.assertStrContains(self.c.menu.options[1].label, "Not Set")
	self.ns.Window.Open("macros")
	local dropdown = TotemMootFrame.tabs[2].panel.rows[1].dropdown
	dropdown:OpenMenu()
	lu.assertTrue(dropdown.opened, "the game's own menu")
	Click(self.board.fill)
	lu.assertTrue(self.board.fill.popup.shown)
	self.ns.TrustedList.Toggle()
	self.c:StartCombat()
	self.ns.Window.Toggle()
	lu.assertEquals(#self.c.shownFrames, 0)
	Same(next(self.c.skipped), nil)
end

function TestGamepad:testTheWindowGetsTheDPadAndBClosesIt()
	self:Open()
	Same(self.c.focus, self.host)
	lu.assertTrue(self.host.shown)
	self.c:PressB()
	lu.assertFalse(self.window.shown)
	Same(self.c.focus, nil)
	lu.assertTrue(self.host.shown, "hiding it in combat would raise an error in the game")

	self.ns.Window.Toggle()
	Same(self.c.focus, self.host)
	self.ns.Window.Toggle()
	lu.assertFalse(self.window.shown)
end

function TestGamepad:testChoosesATotemFromTheList()
	self:Open()
	local slot = self:Slot(1, "air")
	Click(slot)
	local lines = self:Lines()
	lu.assertEquals({ lines[1], lines[2] }, { "*Not Set", "Own Choice" })
	lu.assertEquals(self:List().titles[1].text_, "Mira: Air")
	lu.assertEquals(self:Selected(), "Not Set", "starts on the current choice")

	self:Pick("Windfury")
	lu.assertEquals(self.ns.Group.Shown().plan:Totem(MIRA, "air"), "windfury")
	Same(self.c.focus, self.host, "back on the board")
	lu.assertEquals(#self.c.shownFrames, 1)

	Click(slot)
	lu.assertStrContains(self:Selected(), "Windfury")
	self.c:PressB()
	Same(self.c.focus, self.host)
	lu.assertTrue(self.window.shown, "B only closed the list")
end

function TestGamepad:testClickingTheOwnerAgainClosesTheList()
	self:Open()
	local slot = self:Slot(1, "air")
	Click(slot)
	Click(slot)
	Same(self.c.focus, self.host)
	Click(slot)
	Click(self:Slot(1, "earth"))
	lu.assertEquals(self:List().titles[1].text_, "Mira: Earth")
	lu.assertEquals(#self.c.shownFrames, 2, "one list at a time")
end

function TestGamepad:testCheckboxesKeepTheListOpen()
	self:Open()
	Click(self.board.encounter.chips[1])
	lu.assertEquals(self:Lines()[1], "Mira, group 1")
	self:Pick("Mira")
	lu.assertEquals(self:Lines()[1], "*Mira, group 1")
	lu.assertEquals(self.ns.Group.Shown().plan:Totem(MIRA, "air"), "windfury")
	self:Pick("Mira")
	lu.assertEquals(self:Lines()[1], "Mira, group 1")
end

function TestGamepad:testSubmenusAndTheWayBack()
	self:Open()
	self.board.options:OpenMenu()
	lu.assertNil(self.board.options.opened)
	local before = self:Lines()
	self:Pick("Ready Check")
	local lines = self:Lines()
	lu.assertEquals({ lines[1], lines[2] }, { "Back", "*Off" })
	lu.assertEquals(self:Selected(), "Off")

	self.c:PressB()
	lu.assertEquals(self:Lines(), before)
	lu.assertStrContains(self:Selected(), "Ready Check")

	self:Pick("Ready Check")
	self:Pick("Back")
	lu.assertEquals(self:Lines(), before)
	self:Pick("Ready Check")
	self:Pick("Basic")
	lu.assertEquals(self.ns.Options.Get("readyCheck"), "essentials")
	Same(self.c.focus, self.host)
end

function TestGamepad:testDropdownsUseTheList()
	self:Open("macros")
	local row = self.macros.rows[1]
	row.dropdown:OpenMenu()
	lu.assertEquals(self:Lines()[1], "*No Preference")
	self:Pick("Windfury")
	lu.assertEquals(self.ns.Loadout.Pick("air"), "windfury")
	lu.assertNil(row.dropdown.opened)
end

--- The game's own menus update the dropdown's text after each choice. The list has to do it itself.
function TestGamepad:testAChoiceUpdatesTheTextOfTheDropdown()
	self:Open()
	local value, built = "a", nil
	local dropdown = self.ns.Widgets.NewDropdown(self.window, 0, 0, 100, function(root)
		built = value
		for _, each in ipairs({ "a", "b" }) do
			root:CreateRadio("Entry " .. each, function()
				return value == each
			end, function()
				value = each
			end)
		end
	end)
	dropdown:OpenMenu()
	self:Pick("Entry b")
	lu.assertEquals(built, "b")
end

--- Every menu is built once, so a function that the list doesn't have raises an error.
function TestGamepad:testAllMenusOpen()
	self:Open()
	self.ns.Window.Open("macros")
	local macros = self.macros or TotemMootFrame.tabs[2].panel
	local dropdowns = { self.board.options, macros.options, macros.rows[2].dropdown, macros.sequence.reset }
	dropdowns[#dropdowns + 1] = macros.follow.inRaid
	dropdowns[#dropdowns + 1] = macros.follow.inGroup
	for _, dropdown in ipairs(dropdowns) do
		dropdown:OpenMenu()
		lu.assertTrue(#self:Lines() > 0)
		self.c:PressB()
	end
	Click(TotemMootMinimapButton, "RightButton")
	lu.assertTrue(#self:Lines() > 0)
	self.c:PressB()
	self.ns.TrustedList.Toggle()
	TotemMootTrustedFrame.fromGroup:OpenMenu()
	lu.assertEquals(self:Lines(), { "Aldric Dawn", "Mira Vale" })
end

function TestGamepad:testCombatGivesTheDPadBackToTheGame()
	self:Open()
	Click(self:Slot(1, "air"))
	self.c:StartCombat()
	lu.assertEquals(#self.c.shownFrames, 0)
	lu.assertTrue(self.window.shown, "the window stays open")

	-- The simulated client raises an error if any of this is registered.
	Click(self:Slot(1, "earth"))
	self.ns.Window.Toggle()
	lu.assertFalse(self.window.shown)
	self.ns.Window.Toggle()
	lu.assertTrue(self.window.shown)
	lu.assertEquals(#self.c.shownFrames, 0)
end

function TestGamepad:testTheWindowGetsTheDPadAgainAfterCombat()
	self:Open()
	self.c:StartCombat()
	self.c:EndCombat()
	lu.assertEquals(#self.c.shownFrames, 0, "not by itself, because the player may be moving")
	self.ns.Window.Toggle()
	Same(self.c.focus, self.host)
	lu.assertTrue(self.window.shown)
	self.ns.Window.Toggle()
	lu.assertFalse(self.window.shown)
end

function TestGamepad:testPanelsOpenAboveTheWindow()
	self:Open()
	local popup = self.board.fill.popup
	Click(self.board.fill)
	Same(self.c.focus, popup.parent)
	Same(self.c.selected, popup.accept)
	self.c:PressB()
	lu.assertFalse(popup.shown)
	Same(self.c.focus, self.host)

	Click(self.board.fill)
	self.window:Hide()
	lu.assertFalse(popup.shown, "closes with the window")
	lu.assertEquals(#self.c.shownFrames, 0)
	self.ns.Window.Open()
	lu.assertFalse(popup.shown)
end

function TestGamepad:testPanelsHaveTheSizeOfTheWindow()
	self:Open("board", false)
	self.ns.Options.Set("windowSize", 130)
	Click(self.board.fill)
	lu.assertAlmostEquals(self.board.fill.popup:GetEffectiveScale(), 1.3, 0.001)
	self.ns.Options.Set("windowSize", 80)
	lu.assertAlmostEquals(self.board.fill.popup:GetEffectiveScale(), 0.8, 0.001, "also while it is open")
	self.ns.Options.Set("windowSize", 130)
	Click(self.board.encounter.picker)
	lu.assertAlmostEquals(self.board.encounter.popup:GetEffectiveScale(), 1.3, 0.001)
end

function TestGamepad:testChoosesAnEncounter()
	self:Open()
	local strip, focused = self.board.encounter, false
	strip.popup.search.SetFocus = function()
		focused = true
	end
	Click(strip.picker)
	lu.assertFalse(focused, "the D-pad starts in the list, not in the search box")
	Same(self.c.focus, strip.popup.parent)
	Same(self.c.selected, strip.popup.list.lines[strip.popup.index])
	for _, line in ipairs(strip.popup.list.lines) do
		if line.id == ONYXIA then
			Click(line)
			break
		end
	end
	lu.assertEquals(self.ns.EncounterStrip.Selected().id, ONYXIA)
	Same(self.c.focus, self.host)
end

--- Without a mouse, Undo can't be right-clicked.
function TestGamepad:testSavedTotemsAreInTheGearMenu()
	self:Open()
	self.board.options:OpenMenu()
	lu.assertNotStrContains(table.concat(self:Lines()), "Restore Totems", "nothing is saved yet")
	self.c:PressB()

	self.ns.Group.Edit(MIRA, "air", "windfury")
	self.ns.Window.Toggle()
	self.ns.Window.Toggle()
	self.ns.Group.Edit(MIRA, "air", "grounding")
	self.board.options:OpenMenu()
	self:Pick("Restore Totems")
	self:Pick("Board Closed")
	lu.assertEquals(self.ns.Group.Shown().plan:Totem(MIRA, "air"), "windfury")
end

function TestGamepad:testShamanNamesCanBeReachedAndScrollBarsAreSkipped()
	self:Open()
	lu.assertTrue(self.c.stops[self.board.list.rows[1].nameArea])
	lu.assertTrue(self.c.skipped[self.board.list.parent.ScrollBar])
end

function TestGamepad:testChangingToTheKeyboardWhileTheWindowIsOpen()
	self:Open()
	Click(self:Slot(1, "air"))
	self.c.gamepad = false
	self.c:Fire("INPUT_DEVICE_INTERFACE_TRANSITION", 0, 1)
	self.c.shownFrames, self.c.focus = {}, nil -- the game forgets them too
	self.ns.Window.Toggle()
	lu.assertFalse(self.window.shown)

	self.c.gamepad = true
	self.c:Fire("INPUT_DEVICE_INTERFACE_TRANSITION", 1, 0)
	self.ns.Window.Toggle()
	Same(self.c.focus, self.host)
end

function TestGamepad:testTheTrustedListReturnsToTheWindow()
	self:Open("macros")
	self.macros.options:OpenMenu()
	self:Pick("Trusted Players")
	Same(self.c.focus, TotemMootTrustedFrame.parent)
	self.c:PressB()
	lu.assertFalse(TotemMootTrustedFrame.shown)
	Same(self.c.focus, self.host)
end

function TestGamepad:testCreatesAMacroThatOpensTheWindow()
	self:Open()
	local create = self.ns.Options.ACTIONS.openMacro.open
	self.c.inCombat = true
	create()
	lu.assertEquals(self.c.accountMacros, {})
	self.c.inCombat = false
	self.c.fullAccount = true
	create()
	lu.assertEquals(self.c.accountMacros, {})
	self.c.fullAccount = false

	create()
	lu.assertEquals(self.c.accountMacros, { { name = "Totem Moot", body = "/moot" } })
	lu.assertEquals(self.c.macros, {}, "for all characters")
	create()
	lu.assertEquals(#self.c.accountMacros, 1)
	lu.assertStrContains(self.c.chat[#self.c.chat], "already have")
end

function TestGamepad:testReplacingAMacroAsksInAPanelOfOurOwn()
	self:Open("macros")
	local row = self.macros.rows[2]
	self.ns.Loadout.SetPick("earth", "strength")
	row.manage:SetChecked(true)
	Click(row.manage)
	self.c:SetMacro("Moot Earth", "/dance")
	self.c:Fire("UPDATE_MACROS")
	self.c:RunTimers()

	Click(row.status.fix)
	local popup = self.macros.replace
	Same(self.c.focus, popup.parent)
	Same(self.c.selected, popup.cancel, "pressing A twice replaces nothing")
	lu.assertStrContains(popup.title.text_, "/dance")
	self.c:PressB()
	lu.assertEquals(self.c:Macro("Moot Earth"), "/dance")

	Click(row.status.fix)
	Click(popup.accept)
	lu.assertFalse(popup.shown)
	Same(self.c.focus, self.host)
	lu.assertStrContains(self.c:Macro("Moot Earth"), "Strength of Earth")
end

function TestGamepad:testEnteringASoundNeedsAKeyboard()
	self:Open()
	self.ns.Options.ACTIONS.chimeSoundID.open()
	lu.assertStrContains(self.c.chat[#self.c.chat], self.ns.L.CHIME_KEYBOARD)
end

function TestGamepad:testAMacroIconStaysOutOfTheCursor()
	self:Open("macros")
	self.c:SetMacro("Moot Earth", "/dance")
	local icon = self.macros.rows[2].macro
	Click(icon)
	lu.assertNil(self.c.pickedUp)
	self.c.gamepad = false
	Click(icon)
	lu.assertEquals(self.c.pickedUp, "Moot Earth")
end
