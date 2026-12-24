--- Tests the window for the trusted list, and the buttons that pause assignments.

local lu = require("luaunit")
local shaman = require("shaman")

TestTrustedList = {}

local function Start(class)
	local c, ns = shaman.Start(function(c)
		c.class = class or "SHAMAN"
		c.group = {
			{ first = "Thrainn", surname = "Mysticae", class = "SHAMAN", rank = 2, guildName = "Storm Riders" },
			{ first = "Mira", surname = "Vale", class = "SHAMAN", guildName = "Iron Tide" },
			{ first = "Bran", surname = "Holt", class = "MAGE", guildName = "Iron Tide" },
			{ first = "Bran", surname = "Ashe", class = "MAGE" },
		}
		c.inGroup, c.inRaid, c.me = true, true, c.group[1]
		TotemMootTrustedFrame, TotemMootFrame, TotemMootMinimapButton = nil, nil, nil
	end)
	return c, ns
end

local function Click(button, ...)
	button.scripts.OnClick(button, ...)
end

local function Type(text, button)
	local window = TotemMootTrustedFrame
	window.input:SetText(text)
	Click(window[button])
	return window.message.text_
end

--- Returns the lines the window shows, with the names that can be removed in brackets.
local function Lines()
	local lines = {}
	for _, line in ipairs(TotemMootTrustedFrame.list.lines) do
		if line.shown then
			lines[#lines + 1] = line.remove.shown and "[" .. line.text.text_ .. "]" or line.text.text_
		end
	end
	return table.concat(lines, " ")
end

function TestTrustedList:testOpensFromTheGearMenuAndTheOptionsPage()
	local c, ns = Start()
	c.optionsPage.buttons[2].click()
	local window = TotemMootTrustedFrame
	lu.assertTrue(window:IsVisible())
	lu.assertTrue(SettingsPanel.shown, "the options stay open")
	lu.assertTrue(window.empty.shown)
	c.optionsPage.buttons[2].click()
	lu.assertFalse(window:IsVisible())

	ns.Window.Open("macros")
	local gear = TotemMootFrame.tabs[2].panel.options
	gear:GenerateMenu()
	for _, option in ipairs(gear.options) do
		if option.label == "Trusted Players and Guilds" then
			option.pick()
		end
	end
	lu.assertTrue(window:IsVisible())
	lu.assertTrue(TotemMootFrame:IsVisible(), "the main window stays open")
end

function TestTrustedList:testAddingAndRemovingNames()
	local _, ns = Start()
	ns.TrustedList.Toggle()
	lu.assertEquals(Type("  gorak   stonehide ", "addPlayer"), "")
	lu.assertEquals(TotemMootTrustedFrame.input.text_, "", "ready for the next one")
	Type("Iron Tide", "addGuild")
	Type("Ember-Frost", "addPlayer")
	lu.assertEquals(Lines(), "Players [Ember Frost] [Gorak Stonehide] Guilds [Iron Tide]")
	lu.assertFalse(TotemMootTrustedFrame.empty.shown)

	Type("GORAK STONEHIDE", "addPlayer")
	Type("iron tide", "addGuild")
	Type("", "addGuild")
	lu.assertEquals(#ns.Trust.Listed("players") + #ns.Trust.Listed("guilds"), 3, "capitals make no difference")
	lu.assertEquals(TotemMootDB.trusted.players["ember frost"], "Ember Frost", "saved for every character")

	Click(TotemMootTrustedFrame.list.lines[2].remove)
	lu.assertStrContains(Lines(), "Players [GORAK STONEHIDE] Guilds")
	Click(TotemMootTrustedFrame.list.lines[2].remove)
	lu.assertEquals(Lines(), "Guilds [iron tide]")
end

function TestTrustedList:testAPlayerNeedsASurnameUnlessTheyAreInTheGroup()
	local _, ns = Start()
	ns.TrustedList.Toggle()
	lu.assertEquals(Type("Gorak", "addPlayer"), ns.L.TRUSTED_NEED_SURNAME)
	lu.assertEquals(TotemMootTrustedFrame.input.text_, "Gorak", "left there to be completed")
	lu.assertEquals(Type("mira", "addPlayer"), "")
	lu.assertEquals(ns.Trust.Listed("players"), { "Mira Vale" })
	lu.assertEquals(Type("Bran", "addPlayer"), ns.L.TRUSTED_NEED_SURNAME, "there are two of them")
	lu.assertEquals(Type("bran holt", "addPlayer"), "")
	lu.assertEquals(ns.Trust.Listed("players"), { "Bran Holt", "Mira Vale" })
end

--- The characters that addon messages use as separators can't be in a name.
function TestTrustedList:testSeparatorsAreRemoved()
	local _, ns = Start()
	ns.TrustedList.Toggle()
	Type("Iron,Tide|;x:y=z", "addGuild")
	lu.assertEquals(ns.Trust.Listed("guilds"), { "Iron Tide x y z" })
	Type("|,", "addGuild")
	lu.assertEquals(#ns.Trust.Listed("guilds"), 1)
end

function TestTrustedList:testAddingFromTheGroup()
	local c, ns = Start()
	ns.TrustedList.Toggle()
	local menu = TotemMootTrustedFrame.fromGroup
	menu:GenerateMenu()
	lu.assertEquals(menu.titles, { "Guilds", "Players" })
	local labels = {}
	for index, option in ipairs(menu.options) do
		labels[index] = option.label
	end
	lu.assertEquals(labels, { "Iron Tide", "Bran Ashe", "Bran Holt", "Mira Vale" })
	menu.options[1].pick()
	menu.options[2].pick()
	lu.assertEquals(Lines(), "Players [Bran Ashe] Guilds [Iron Tide]")
	menu:GenerateMenu()
	lu.assertTrue(menu.options[1].selected)
	menu.options[1].pick()
	lu.assertEquals(Lines(), "Players [Bran Ashe]")
	lu.assertEquals(menu.getText(), "From Group")

	c.inGroup, c.inRaid, c.group = false, false, {}
	c:Fire("GROUP_ROSTER_UPDATE")
	menu:GenerateMenu()
	lu.assertEquals(menu.titles, { "You're not in a group" })
	lu.assertEquals(#menu.options, 0)
end

function TestTrustedList:testEveryTextExists()
	local _, ns = Start()
	for _, path in ipairs({ "UI/TrustedList.lua", "UI/Widgets.lua", "UI/MinimapButton.lua", "Core/Options.lua" }) do
		local file = assert(io.open(path))
		for key in file:read("*a"):gmatch("L%.([%w_]+)") do
			lu.assertNotEquals(ns.L[key], key, path)
		end
		file:close()
	end
end

-------------------------------------------------------------------------------
-- Pausing
-------------------------------------------------------------------------------

local PAUSE, RESUME = "|cffff8080Pause Assignments|r", "|cff90ee90Resume Assignments|r"

local function MinimapMenu(c)
	Click(TotemMootMinimapButton, "RightButton")
	return c.menu.options
end

function TestTrustedList:testPausingFromBothPlaces()
	local c, ns = Start()
	ns.Window.Open("macros")
	local panel = TotemMootFrame.tabs[2].panel
	lu.assertEquals(panel.pause.text_, PAUSE)
	lu.assertEquals(MinimapMenu(c)[1].label, PAUSE)

	Click(panel.pause)
	lu.assertTrue(ns.Trust.IsPaused())
	lu.assertEquals(panel.pause.text_, RESUME)
	lu.assertEquals(panel.footer.text_, "Assignments are paused. Your macros use your own totems.")
	lu.assertTrue(TotemMootCharDB.options.paused)

	local lines = {}
	GameTooltip.AddLine = function(_, text)
		lines[#lines + 1] = text
	end
	TotemMootMinimapButton.scripts.OnEnter(TotemMootMinimapButton)
	lu.assertStrContains(table.concat(lines, "\n"), "Assignments are paused.")

	local entry = MinimapMenu(c)[1]
	lu.assertEquals(entry.label, RESUME)
	entry.pick()
	lu.assertFalse(ns.Trust.IsPaused())
	c:RunTimers()
	lu.assertEquals(panel.pause.text_, PAUSE, "an open window follows")
	lu.assertEquals(panel.footer.text_, "")
end

function TestTrustedList:testOtherClassesHaveNothingToPause()
	local c = Start("WARRIOR")
	for _, option in ipairs(MinimapMenu(c)) do
		lu.assertNotStrContains(option.label, "Assignments")
	end
end
