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

--- The list has the same slider as the game's menu.
function TestGamepad:testChoosesTheWindowSize()
	self:Open()
	local gear = self.board.options
	gear:OpenMenu()
	local list = self:List()
	local slider = list.sliders[1]
	lu.assertTrue(slider:IsVisible())
	lu.assertEquals(slider:Text(), "Size: 100%")
	self:Select(slider.Back)
	Click(self:Press("RIGHT"))
	lu.assertEquals(slider:Text(), "Size: 105%")
	lu.assertEquals(self.window:GetScale(), 1.05)
	Click(self:Press("LEFT"))
	Click(self.c.selected)
	lu.assertEquals(self.window:GetScale(), 0.95)
	lu.assertTrue(list.shown, "stays open")

	slider:Drag(125) -- with the mouse
	lu.assertEquals(self.ns.Options.Get("windowSize"), 125)
	self.c:PressB()
	slider:CheckReleased()
	gear:OpenMenu()
	lu.assertEquals(slider:Text(), "Size: 125%")
	lu.assertEquals(#list.sliders, 1, "uses the same frame again")
	gear:OpenMenu()
	lu.assertFalse(list.shown)

	self.ns.Window.Open("macros")
	TotemMootFrame.tabs[2].panel.options:OpenMenu()
	lu.assertFalse(slider.shown, "other menus don't have it")
	lu.assertEquals(self.ns.Options.Get("windowSize"), 125)
end

--- Otherwise it would move away from the mouse while the slider is dragged.
function TestGamepad:testTheListStaysWhereItIsWhileTheWindowChangesItsSize()
	self:Open()
	local gear = self.board.options
	gear:OpenMenu()
	local list = self:List()
	local left, top, below = list:GetLeft(), list:GetTop(), gear:GetBottom()
	lu.assertAlmostEquals(left, gear:GetLeft(), 0.001)
	lu.assertAlmostEquals(top, below - 2, 0.001)
	gear:SetPoint("TOPRIGHT", -200, -100) -- stands for a change of the size
	lu.assertTrue(gear:GetBottom() < below)
	lu.assertEquals({ list:GetLeft(), list:GetTop() }, { left, top })
end

function TestGamepad:testTheDPadFollowsTheLinesOfAList()
	self:Open()
	self.board.options:OpenMenu()
	local slider = self:List().sliders[1]
	self.start = slider.Back
	local count = self:CheckEveryMove()
	lu.assertEquals(count, #self:Lines() + 2, "every line and both arrows")
	self:Select(slider.Back)
	local below = self:Press("DOWN")
	lu.assertEquals(below.label.text_, "Remember Position")
	Same(self:Press("UP"), slider.Back)

	-- The lines of a submenu use the same frames.
	self:Pick("Show")
	self:Pick("Opens")
	self.start = self.c.selected
	lu.assertEquals(self:CheckEveryMove(), #self:Lines())
	self.c:PressB()
	lu.assertEquals(self:Selected(), "Opens")
	lu.assertEquals(slider:Text(), "Size: 100%")
	self.start = slider.Back
	lu.assertEquals(self:CheckEveryMove(), count)
	self.c:PressB()

	Click(self:Slot(1, "earth"))
	self.start = self.c.selected
	lu.assertEquals(self:CheckEveryMove(), #self:Lines())
end

--- The game doesn't tell the addon when the D-pad stays on the same button.
function TestGamepad:testTheDPadKnowsTheLinesOfASubmenuThatStartsOnTheSameButton()
	self:Open()
	self.ns.Menus.Open(self.board.options, function(root)
		root:CreateButton("First", function() end)
		local submenu = root:CreateButton("Second")
		for index = 1, 3 do
			submenu:CreateButton("Entry " .. index, function() end)
		end
	end)
	local second = self:Press("DOWN")
	lu.assertEquals(self:Selected(), "Second")
	Click(second)
	Same(self.c.selected, second)
	lu.assertEquals(self:Selected(), "Entry 1")
	self:Press("DOWN")
	lu.assertEquals(self:Selected(), "Entry 2")
end

function TestGamepad:testAnEntryTurnsGrayWhileTheListIsOpen()
	self:Open()
	self.board.options:OpenMenu()
	local function Opens()
		for _, line in ipairs(self:List().lines) do
			if line.shown and line.label.text_ == "Opens" then
				return line.enabled
			end
		end
	end
	lu.assertFalse(Opens())
	self:Pick("Show")
	lu.assertTrue(Opens())
	self:Pick("Show")
	lu.assertFalse(Opens())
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

-------------------------------------------------------------------------------
-- Moving between buttons
-------------------------------------------------------------------------------

local OPPOSITE = { UP = "DOWN", DOWN = "UP", LEFT = "RIGHT", RIGHT = "LEFT" }

function TestGamepad:Select(button)
	SmartNavigation:SetTargetButtonForFrame(self.c.focus, button)
end

--- Chooses an encounter from the list, or none. The D-pad is back on the same button afterwards.
function TestGamepad:PickEncounter(id)
	local strip = self.board.encounter
	Click(strip.picker)
	for _, line in ipairs(strip.popup.list.lines) do
		if line.shown and line.id == id then
			Click(line)
			return
		end
	end
	error("not in the list")
end

--- Presses the D-pad several times and returns the button it is on.
function TestGamepad:Press(...)
	for _, direction in ipairs({ ... }) do
		self.c:Press(direction)
	end
	return self.c.selected
end

--- Goes to every button in the window that has the D-pad, tries all directions from there, and checks that the
-- D-pad follows the lines. `lineOf[button]` can be set to a line's name for buttons that are in a line, but not at the
-- same height as its other buttons.
function TestGamepad:CheckEveryMove(lineOf)
	local stops, scrolls = self.c:Stops(self.c.focus)
	local moves, reached, queue = {}, {}, {}
	local _, list = next(scrolls) -- there is one list at most

	-- The edges as if the whole list were in view and pushed down what is below it.
	local edges = {}
	for _, button in ipairs(stops) do
		local down = 0
		if scrolls[button] then
			down = list:GetVerticalScroll()
		elseif list and button:GetTop() < list:GetBottom() then
			down = list:GetVerticalScrollRange()
		end
		edges[button] = { button:GetLeft(), button:GetRight(), button:GetTop() - down, button:GetBottom() - down }
	end
	local function Edges(button)
		return unpack(edges[button])
	end
	local function Overlap(a, b)
		local left, right = Edges(a)
		local otherLeft, otherRight = Edges(b)
		return left < otherRight and otherLeft < right
	end

	for _, button in ipairs(stops) do
		moves[button] = {}
		for direction in pairs(OPPOSITE) do
			self:Select(button)
			lu.assertNotNil(button.jumps and button.jumps[SMART_NAV_INPUT_DIRECTION[direction]], "is in a line")
			moves[button][direction] = self:Press(direction)

			local scroll = scrolls[self.c.selected]
			if scroll then
				lu.assertTrue(self.c.selected:GetTop() <= scroll:GetTop() + 0.01, "in view")
				lu.assertTrue(self.c.selected:GetBottom() >= scroll:GetBottom() - 0.01, "in view")
			end
		end
	end

	for _, button in ipairs(stops) do
		local left, right, top, bottom = Edges(button)
		for direction, to in pairs(moves[button]) do
			local toLeft, toRight, toTop, toBottom = Edges(to)
			if to == button then
				-- There is nothing further in this direction.
			elseif direction == "LEFT" or direction == "RIGHT" then
				local isLevel = math.abs((toTop + toBottom) - (top + bottom)) < 8
				lu.assertTrue(isLevel or lineOf ~= nil and lineOf[to] == lineOf[button], "stays in its line")
				lu.assertTrue(direction == "LEFT" and toRight <= left or direction == "RIGHT" and toLeft >= right)
				Same(lineOf and lineOf[button] and button or moves[to][OPPOSITE[direction]], button, "and back")
			else
				local first, second = button, to
				if direction == "UP" then
					first, second = to, button
				end
				local _, _, _, firstBottom = Edges(first)
				local _, _, secondTop = Edges(second)
				lu.assertTrue(secondTop < firstBottom + 4, "goes up or down")
				for _, other in ipairs(stops) do
					local _, _, otherTop, otherBottom = Edges(other)
					if otherTop <= firstBottom and otherBottom >= secondTop then
						lu.assertFalse(Overlap(button, other), "passes over a button right above or below")
					end
				end
			end
		end
	end

	queue[1] = self.start
	reached[self.start] = true
	while #queue > 0 do
		for _, to in pairs(moves[table.remove(queue)]) do
			if not reached[to] then
				reached[to] = true
				queue[#queue + 1] = to
			end
		end
	end
	for _, button in ipairs(stops) do
		lu.assertTrue(reached[button], "can be reached")
	end
	return #stops
end

function TestGamepad:testStartsOnAUsefulButton()
	self:Open()
	Same(self.c.selected, self.board.encounter.picker)
	self.ns.Window.Toggle()
	self.ns.Window.Open("macros")
	self.macros = TotemMootFrame.tabs[2].panel
	Same(self.c.selected, self.macros.rows[1].dropdown)
end

function TestGamepad:testTheDPadFollowsTheLinesOfTheBoard()
	self:Open()
	self.ns.Board.TogglePreview()
	self.start = self.board.encounter.picker
	local ids = { false, 3349, ONYXIA }
	for id, encounter in pairs(self.ns.Encounters.byId) do
		if encounter.situational then -- with the information icon
			ids[4] = id
		end
	end
	for _, id in ipairs(ids) do
		self:PickEncounter(id or nil)
		lu.assertTrue(self:CheckEveryMove() > 50)
	end
	self.ns.Options.Set("totemsByGroup", false)
	self:CheckEveryMove()
	self.ns.Board.TogglePreview()
	self:CheckEveryMove()
end

function TestGamepad:testTheDPadFollowsTheLinesOfMyMacros()
	self:Open("macros")
	self.start = self.macros.rows[1].dropdown
	local lineOf = {}
	for _, row in ipairs(self.macros.rows) do
		lineOf[row.up], lineOf[row.down], lineOf[row.dropdown] = row, row, row
	end
	self:CheckEveryMove(lineOf)
	for _, row in ipairs(self.macros.rows) do
		row.manage:SetChecked(true)
		Click(row.manage)
	end
	self.c.macros = {} -- so that every row has a button to create its macro again
	self.c:Fire("UPDATE_MACROS")
	self.c:RunTimers()
	self:CheckEveryMove(lineOf)

	self:Select(self.macros.rows[2].up)
	Same(self:Press("DOWN"), self.macros.rows[2].down)
	Same(self:Press("RIGHT"), self.macros.rows[2].dropdown)
	Same(self:Press("LEFT"), self.macros.rows[2].up)
end

function TestGamepad:testTheDPadFollowsTheLinesOfTheTrustedList()
	self:Open("macros")
	for index = 1, 30 do
		self.ns.Trust.SetListed("players", ("Player%02d Name"):format(index), true)
	end
	self.ns.TrustedList.Toggle()
	self.start = TotemMootTrustedFrame.fromGroup
	Same(self.c.selected, self.start)
	lu.assertEquals(self:CheckEveryMove(), 35)
end

--- These are the moves that went wrong when the game chose the button.
function TestGamepad:testColumnsAndTheButtonsBelowTheBoard()
	self:Open()
	self.ns.Board.TogglePreview()
	local list, bulk = self.board.list, self.board.bulk
	local count = 0
	for _, row in ipairs(list.rows) do
		count = count + (row.shown and 1 or 0)
	end
	self:Select(list.rows[1].cells[1])
	for index = 2, count do
		Same(self:Press("DOWN"), list.rows[index].cells[1], "stays in the column, past the group headings")
	end
	Same(self:Press("RIGHT"), list.rows[count].cells[2], "not a button below the board")
	Same(self:Press("LEFT", "LEFT"), list.rows[count].nameArea)
	Same(self:Press("DOWN"), self.board.fill)
	Same(self:Press("RIGHT"), bulk.fillOwn)
	Same(self:Press("UP"), list.rows[count].cells[1])
	Same(self:Press("DOWN", "DOWN"), TotemMootFrame.tabs[2].button)

	self:Select(self.board.encounter.back)
	Same(self:Press("DOWN"), list.rows[1].nameArea, "the first row, although the list was scrolled down")
	Same(self:Press("UP"), self.board.encounter.picker, "above most of the name")
end

--- The board changes while the player stays on a button, for example with the arrows for the encounter.
function TestGamepad:testMovesAreUpdatedWhenTheBoardChanges()
	self:Open()
	local strip = self.board.encounter
	self:Select(strip.forward)
	self:PickEncounter(3349)
	local last = strip.chips[3]
	lu.assertTrue(strip.chips[4].shown)
	self:Select(last)
	Same(self:Press("RIGHT"), strip.chips[4])
	self:Select(last)
	self:PickEncounter(nil)
	lu.assertFalse(strip.chips[4].shown)
	Same(self:Press("RIGHT"), last)
end

function TestGamepad:testNothingIsSetInCombat()
	self:Open()
	self:Select(self:Slot(1, "air"))
	self.c:StartCombat()
	self.ns.Settings.account.encounter = 3349
	self.ns.Group.NotifyChanged() -- redraws the board; the simulated client raises an error for each blocked call
	self.ns.Window.Open("macros")
	self.c:EndCombat()
	self.ns.Window.Toggle()
	Same(self.c.focus, self.host)
end
