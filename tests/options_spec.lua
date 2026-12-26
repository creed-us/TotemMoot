local lu = require("luaunit")
local client = require("client")

TestOptions = {}

local function Start(saved, class, savedForCharacter)
	local c, ns = require("shaman").Start(function(c)
		c.class = class or "SHAMAN"
		TotemMootDB, TotemMootCharDB = saved, savedForCharacter
		TotemMootMinimapButton, TotemMootFrame = nil, nil
	end)
	return c, ns, c.optionsPage
end

function TestOptions:testThePageHasEveryOption()
	local _, ns, page = Start()
	lu.assertEquals(page.name, "Totem Moot")
	local count = 0
	local defaults = {}
	for _, group in ipairs({ ns.Settings.DEFAULT_OPTIONS, ns.Settings.DEFAULT_CHARACTER_OPTIONS }) do
		for option, default in pairs(group) do
			defaults[option] = default
		end
	end
	for option, default in pairs(defaults) do
		count = count + 1
		local setting = page.settings["TOTEMMOOT_" .. option:upper()]
		lu.assertEquals(setting.name, ns.L["OPTION_" .. option])
		lu.assertEquals(setting:GetValue(), setting.default)
		if not ns.Options.CHECKLISTS[option] then
			lu.assertEquals(setting.default, default, option)
		end
		lu.assertTrue(#setting.name <= 28, "the page cuts off longer names: " .. setting.name)
		lu.assertEquals(setting.tooltip, ns.L["TIP_OPTION_" .. option])
		lu.assertNotStrContains(setting.tooltip, "TIP_OPTION_")
	end
	lu.assertEquals(#page.checkboxes + #page.dropdowns + #page.sliders, count)
	local buttons = {}
	for _, button in ipairs(page.buttons) do
		buttons[button.name] = button
	end
	for action in pairs(ns.Options.ACTIONS) do
		local button = buttons[ns.L["OPTION_" .. action]]
		lu.assertEquals(button.tooltip, ns.L["TIP_OPTION_" .. action])
		lu.assertNotStrContains(button.tooltip .. button.text, "_")
		lu.assertTrue(#button.name <= 28)
	end
	lu.assertEquals(#page.headings, #ns.Options.SECTIONS)
	for _, heading in ipairs(page.headings) do
		lu.assertNotStrContains(heading.heading, "SECTION_", "every heading has a text")
	end
	for _, dropdown in ipairs(page.dropdowns) do
		for _, entry in ipairs(dropdown.options) do
			lu.assertNotStrContains(entry.label, "_")
		end
	end
end

--- The chime's settings are below the option that turns it on, and grayed out while it is off.
function TestOptions:testTheChimeOnThePage()
	local _, ns, page = Start()
	local slider = page.sliders[1]
	lu.assertEquals(slider.setting.name, "Volume")
	lu.assertEquals(slider.options.format(50), "50%")
	local rows, sounds = { slider }, nil
	for _, list in ipairs({ page.dropdowns, page.buttons }) do
		for _, row in ipairs(list) do
			rows[#rows + 1] = row.parent and row.parent.setting.name == "Play a Chime" and row or nil
			sounds = row.setting and row.setting.name == "Sound" and row or sounds
		end
	end
	lu.assertEquals(#rows, 5)
	for _, isOn in ipairs({ false, true }) do
		ns.Options.Set("chime", isOn and "both" or "off")
		for _, row in ipairs(rows) do
			lu.assertEquals(row.isEnabled(), isOn)
		end
	end

	slider.setting:SetValue(34.999999)
	lu.assertEquals(ns.Options.Get("chimeVolume"), 35)
	lu.assertEquals(#sounds.options, 15)
	local labels = {}
	for index, entry in ipairs(sounds.options) do
		labels[index] = entry.label
	end
	local sorted = { unpack(labels) }
	table.sort(sorted)
	lu.assertEquals(labels, sorted)
	ns.Options.Set("chimeSound", 8960)
	lu.assertEquals(sounds.build()[16], { value = 8960, label = "Sound ID 8960" }, "a sound the player entered")
end

function TestOptions:testMenusOpenThePage()
	local c, ns = Start({ options = { minimapButton = true } })
	local function Entry()
		TotemMootMinimapButton.scripts.OnClick(TotemMootMinimapButton, "RightButton")
		lu.assertEquals(c.menu.options[1].label:match("%a+ Assignments"), "Pause Assignments")
		return c.menu.options[2]
	end
	lu.assertEquals(Entry().label, "Moot Options")
	Entry().pick()
	lu.assertEquals(c.openedPage, 7)

	c.openedPage = nil
	local opened = Entry()
	c.inCombat = true
	opened.pick()
	lu.assertNil(c.openedPage, "combat began while the menu was open")
	lu.assertFalse(Entry().enabled)
	c.inCombat = false

	ns.Window.ShowBoard()
	local gear = TotemMootFrame.tabs[1].panel.options
	gear:GenerateMenu()
	gear.options[#gear.options].pick()
	lu.assertEquals(c.openedPage, 7)
end

--- Clicks an entry of a checklist on the options page, as the game does it.
local function ClickEntry(page, option, index)
	local setting = page.settings["TOTEMMOOT_" .. option:upper()]
	local bit = 2 ^ (index - 1)
	local isTicked = math.floor(setting:GetValue() / bit) % 2 == 1
	setting:SetValue(setting:GetValue() + (isTicked and -bit or bit))
end

--- Returns the ticked entries of a checklist on the page, and its text when it is closed.
local function Ticked(page, option)
	for _, dropdown in ipairs(page.dropdowns) do
		if dropdown.setting == page.settings["TOTEMMOOT_" .. option:upper()] then
			local ticked = {}
			for _, entry in ipairs(dropdown.options) do
				if math.floor(dropdown.setting:GetValue() / 2 ^ (entry.value - 1)) % 2 == 1 then
					ticked[#ticked + 1] = entry.label
				end
			end
			return table.concat(ticked, "+"), dropdown.getSelectionTextFunc()
		end
	end
end

function TestOptions:testTheFollowChecklistOnThePage()
	local _, ns, page = Start()
	local option = "followInRaid"
	lu.assertEquals(
		{ Ticked(page, option) },
		{ "Leader+Assistants+Trusted", "Leader, Assistants, Trusted" },
		"by default"
	)
	ClickEntry(page, option, 6)
	lu.assertEquals({ Ticked(page, option) }, { "Leader+Assistants+Guild Members+Friends+Trusted+All", "All" })
	ClickEntry(page, option, 2)
	lu.assertEquals(
		{ Ticked(page, option) },
		{ "Leader+Guild Members+Friends+Trusted", "Leader, Guild Members, Friends, Trusted" },
		"All is cleared too"
	)
	lu.assertEquals(
		ns.Options.Get(option),
		{ leader = true, assistants = false, guild = true, friends = true, trusted = true }
	)
	ClickEntry(page, option, 2)
	lu.assertEquals(select(2, Ticked(page, option)), "All", "ticking the last one ticks All")
	ClickEntry(page, option, 6)
	lu.assertEquals({ Ticked(page, option) }, { "", "Nobody" })
	ClickEntry(page, option, 4)
	lu.assertEquals({ Ticked(page, option) }, { "Friends", "Friends" })
	ClickEntry(page, option, 6)
	lu.assertEquals(select(2, Ticked(page, option)), "All")

	ClickEntry(page, option, 1)
	local setting = page.settings.TOTEMMOOT_FOLLOWINRAID
	setting:SetValue(setting.default)
	lu.assertEquals(select(2, Ticked(page, option)), "Leader, Assistants, Trusted", "the page's Defaults button")
	setting:SetValue(0)
	setting:SetValue(setting.default)
	lu.assertEquals(select(2, Ticked(page, option)), "Leader, Assistants, Trusted")
	ClickEntry(page, "followInGroup", 5)
	lu.assertEquals(Ticked(page, "followInGroup"), "Leader+Guild Members+Friends+Trusted+All", "no assistants")
end

--- The options that only matter to shamans are on My Macros, the rest on the Moot Board.
function TestOptions:testEachTabHasItsOwnGearMenu()
	local _, ns = Start()
	ns.Window.Open("macros") -- a tab is created when it is first opened
	ns.Window.Open("board")
	local function Labels(tab)
		local gear, labels = TotemMootFrame.tabs[tab].panel.options, {}
		gear:GenerateMenu()
		for index, option in ipairs(gear.options) do
			labels[index] = option.label
		end
		return gear.titles, labels, gear.submenus
	end
	local titles, labels = Labels(1)
	lu.assertEquals(titles, { "Moot Board", "Encounters", "Window", "Minimap Button", "Chat" })
	lu.assertNotStrContains(table.concat(labels, "|"), "Trusted")
	lu.assertStrContains(table.concat(labels, "|"), "Fill Recommended")

	local submenus
	titles, labels, submenus = Labels(2)
	lu.assertEquals(titles, { "My Assignments" })
	lu.assertEquals(
		labels,
		{ "New Assignment Notification", "Ignore in Battlegrounds", "Trusted Players and Guilds", "Moot Options" }
	)
	lu.assertNil(submenus, "the follow checklists have their own dropdowns on this tab")
end

function TestOptions:testTheFollowChecklistOnMyMacros()
	local _, ns, page = Start()
	ns.Window.Open("macros")
	local dropdown = TotemMootFrame.tabs[2].panel.follow.inRaid
	local function Entry(label)
		dropdown:GenerateMenu()
		for _, option in ipairs(dropdown.options) do
			if option.label == label then
				return option
			end
		end
	end
	Entry("All").pick()
	Entry("All").pick()
	lu.assertEquals(Ticked(page, "followInRaid"), "")
	Entry("Guild Members").pick()
	lu.assertEquals(Ticked(page, "followInRaid"), "Guild Members")
	lu.assertTrue(Entry("Guild Members").selected)
	lu.assertFalse(Entry("All").selected)
	Entry("All").pick()
	lu.assertTrue(Entry("Leader").selected)
	lu.assertTrue(page.settings.TOTEMMOOT_FOLLOWINRAID.updates > 0, "an open page is told to redraw")
end

function TestOptions:testTheGearMenuExplainsEachOption()
	local _, ns = Start()
	ns.Window.Open("macros")
	ns.Window.Open("board")
	local shown = {}
	GameTooltip_SetTitle = function(_, text)
		shown.title = text
	end
	GameTooltip_AddNormalLine = function(_, text)
		shown.text = text
	end
	for tab = 1, 2 do
		local gear = TotemMootFrame.tabs[tab].panel.options
		gear:GenerateMenu()
		for index = 1, #gear.options - 1 do -- the last one opens the options page
			local option = gear.options[index]
			option.showTooltip()
			lu.assertEquals(shown.title, option.label)
			lu.assertNotStrContains(shown.text, "TIP_OPTION_")
		end
	end
	local follow = TotemMootFrame.tabs[2].panel.follow.inRaid
	follow:GenerateMenu()
	follow.options[1].showTooltip()
	lu.assertEquals(shown, { title = "Follow in Raids", text = ns.L.TIP_OPTION_followInRaid })
end

function TestOptions:testAChecklistIsSaved()
	local _, ns = Start(nil, "SHAMAN", { schema = 2, options = { followInRaid = { leader = false, guild = true } } })
	lu.assertEquals(
		ns.Options.Get("followInRaid"),
		{ leader = false, assistants = true, guild = true, friends = false, trusted = true }
	)
	lu.assertNotIs(ns.Options.Get("followInGroup"), ns.Settings.DEFAULT_CHARACTER_OPTIONS.followInGroup)
end

--- The checkbox in the Auto Fill panel keeps the player's last choice after a /reload.
function TestOptions:testFillRecommendedIsSaved()
	for _, choice in ipairs({ false, true }) do
		local _, ns = Start({ schema = 2, options = { fillRecommended = not choice } })
		ns.Window.ShowBoard()
		local checkbox = TotemMootFrame.tabs[1].panel.fill.popup.recommended
		checkbox:SetChecked(choice)
		checkbox.scripts.OnClick(checkbox)

		local saved = TotemMootDB
		_, ns = Start(saved)
		lu.assertIs(ns.Options.Get("fillRecommended"), choice)
	end
end

--- Up to 1.0.0-rc1, this wasn't one of the options.
function TestOptions:testPausedIsKeptFromAnOlderVersion()
	local _, ns, page =
		Start(nil, "SHAMAN", { schema = 2, paused = true, options = { followInRaid = { guild = true } } })
	lu.assertTrue(ns.Trust.IsPaused())
	lu.assertTrue(ns.Options.Get("followInRaid").guild)
	lu.assertNil(TotemMootCharDB.paused)
	page.settings.TOTEMMOOT_PAUSED:SetValue(false)
	lu.assertFalse(ns.Trust.IsPaused())
end

--- 1.0.0-beta2 had one checkbox for following the group.
function TestOptions:testTheOldFollowSettingIsKept()
	local _, ns = Start(nil, "SHAMAN", { schema = 1, followGroup = false, picks = { air = "windfury" } })
	lu.assertFalse(ns.Trust.FollowsSomeone("followInRaid"))
	lu.assertFalse(ns.Trust.FollowsSomeone("followInGroup"))
	ns.Trust.SetListed("players", "Mira Vale", true)
	lu.assertTrue(ns.Trust.FollowsSomeone("followInRaid"), "a player they add themselves is still followed")
	lu.assertEquals(ns.Loadout.Pick("air"), "windfury")
	lu.assertNil(TotemMootCharDB.followGroup)
	lu.assertEquals(TotemMootCharDB.schema, ns.Settings.SCHEMA)

	_, ns = Start(nil, "SHAMAN", { schema = 1, followGroup = true })
	lu.assertEquals(ns.Options.Get("followInRaid"), ns.Settings.DEFAULT_CHARACTER_OPTIONS.followInRaid)
	lu.assertEquals(ns.Options.Get("followInGroup"), ns.Settings.DEFAULT_CHARACTER_OPTIONS.followInGroup)
end

function TestOptions:testThePageAndTheGearMenuAgree()
	local _, ns, page = Start()
	ns.Window.ShowBoard()
	local gear = TotemMootFrame.tabs[1].panel
	local setting = page.settings.TOTEMMOOT_HIDEUNLEARNED

	setting:SetValue(true)
	gear.options:GenerateMenu()
	lu.assertTrue(gear.options.options[2].selected)
	lu.assertEquals(setting.updates, 0, "the page knows about its own changes")

	gear.options.options[2].pick()
	lu.assertFalse(setting:GetValue())
	lu.assertEquals(setting.updates, 1, "an open page is told to redraw")
end

function TestOptions:testThePageOpensTheWindow()
	local c, _, page = Start()
	page.buttons[1].click()
	lu.assertTrue(TotemMootFrame:IsVisible())
	lu.assertFalse(SettingsPanel.shown)
	page.buttons[1].click()
	lu.assertTrue(TotemMootFrame:IsVisible(), "a second click doesn't close it")

	TotemMootFrame:Hide()
	SettingsPanel:Show()
	c.inCombat = true
	page.buttons[1].click()
	lu.assertTrue(TotemMootFrame:IsVisible())
	lu.assertTrue(SettingsPanel.shown, "left open in combat")

	c.inCombat, c.unappliedSettings = false, true
	page.buttons[1].click()
	lu.assertTrue(SettingsPanel.shown, "left open while the player has changes to apply")
end

function TestOptions:testTheMinimapButtonIsOffUntilAskedFor()
	local _, ns, page = Start()
	lu.assertFalse(TotemMootMinimapButton.shown)
	page.settings.TOTEMMOOT_MINIMAPBUTTON:SetValue(true)
	lu.assertTrue(TotemMootMinimapButton.shown)
	ns.Options.Set("minimapButton", false)
	lu.assertFalse(TotemMootMinimapButton.shown)
end

function TestOptions:testTheMinimapButtonComesBackAndOpensTheWindow()
	for _, class in ipairs({ "SHAMAN", "WARRIOR" }) do
		Start({ options = { minimapButton = true } }, class)
		lu.assertTrue(TotemMootMinimapButton.shown)
		TotemMootMinimapButton.scripts.OnClick(TotemMootMinimapButton)
		lu.assertTrue(TotemMootFrame:IsVisible())
		TotemMootMinimapButton.scripts.OnClick(TotemMootMinimapButton)
		lu.assertFalse(TotemMootFrame:IsVisible())
	end
end

function TestOptions:testDraggingMovesTheButtonAndIsRemembered()
	local c = Start({ options = { minimapButton = true } })
	local button = TotemMootMinimapButton
	lu.assertNil(button.scripts.OnUpdate)
	button.scripts.OnDragStart(button)
	c.cursor = { 0, 600 } -- directly above the minimap
	button.scripts.OnUpdate(button)
	lu.assertAlmostEquals(TotemMootDB.minimapAngle, 90, 0.001)
	lu.assertAlmostEquals(button.point[4], 0, 0.001)
	lu.assertAlmostEquals(button.point[5], 105, 0.001)

	button:Hide() -- while dragging
	lu.assertNil(button.scripts.OnUpdate, "nothing runs per frame when not dragging")
end

--- EllesmereUI and similar addons collect minimap buttons at login and move them to their own
-- row.
function TestOptions:testTheButtonStaysWhereAnotherAddonPutsIt()
	local _, ns = Start()
	local button = TotemMootMinimapButton
	lu.assertNotNil(button, "there to be found at login, even while off")
	lu.assertNotNil(button.icon)

	local wasX = button.point[4]
	function Minimap:GetWidth()
		return 300
	end
	Minimap.scripts.OnSizeChanged(Minimap)
	lu.assertNotEquals(button.point[4], wasX, "follows the map while it's ours")

	local calls = {}
	for _, method in ipairs({ "Show", "Hide" }) do
		local original = button[method]
		button[method] = function(...)
			calls[#calls + 1] = method
			original(...)
		end
	end
	local row = client.NewWidget()
	button:SetParent(row)
	button:SetPoint("TOPLEFT", row, "TOPLEFT", 4, -4)
	ns.Options.Set("minimapButton", true)
	Minimap.scripts.OnSizeChanged(Minimap)
	lu.assertEquals(button.point, { "TOPLEFT", row, "TOPLEFT", 4, -4 })
	ns.Options.Set("minimapButton", false)
	lu.assertEquals(calls, { "Show", "Hide" }, "the methods those addons watch")
end

function TestOptions:testTheButtonFollowsTheEdgeOfRoundAndSquareMaps()
	local _, ns = Start()
	local x, y = ns.MinimapButton.Offset(45, 100, 100, true)
	lu.assertAlmostEquals(math.sqrt(x * x + y * y), 105, 0.001)
	x, y = ns.MinimapButton.Offset(45, 100, 100, false)
	lu.assertAlmostEquals(x, 105, 0.001)
	lu.assertAlmostEquals(y, 105, 0.001)
	x, y = ns.MinimapButton.Offset(180, 100, 80, false)
	lu.assertAlmostEquals(x, -105, 0.001)
	lu.assertAlmostEquals(y, 0, 0.001)
end

local function ClickMinimap(mouseButton)
	TotemMootMinimapButton.scripts.OnClick(TotemMootMinimapButton, mouseButton)
end

--- Selects an entry in the button's right-click menu. Returns the labels, with the selected one
-- marked.
local function ChooseTab(c, label)
	ClickMinimap("RightButton")
	local labels = {}
	for _, option in ipairs(c.menu.options) do
		if option.label == label then
			option.pick()
		end
		if not option.label:find("Assignments") and option.label ~= "Moot Options" then
			labels[#labels + 1] = option.label .. (option.selected and "*" or "")
		end
	end
	return labels
end

function TestOptions:testRightClickChoosesWhichTabTheButtonOpens()
	local c, ns, page = Start({ options = { minimapButton = true } })
	lu.assertEquals(ChooseTab(c, "Moot Board"), { "Last Used Tab*", "Moot Board", "My Macros" })
	lu.assertNil(TotemMootFrame, "choosing doesn't open the window")
	lu.assertEquals(page.settings.TOTEMMOOT_MINIMAPTAB:GetValue(), "board")

	ClickMinimap("LeftButton")
	lu.assertEquals(TotemMootFrame.current, 1, "although a shaman alone would start on macros")
	ClickMinimap("LeftButton")
	lu.assertFalse(TotemMootFrame:IsVisible())

	page.settings.TOTEMMOOT_MINIMAPTAB:SetValue("macros")
	lu.assertEquals(ChooseTab(c), { "Last Used Tab", "Moot Board", "My Macros*" })
	ClickMinimap("LeftButton")
	lu.assertEquals(TotemMootFrame.current, 2)
	ClickMinimap("LeftButton")

	ChooseTab(c, "Last Used Tab")
	ns.Window.ShowBoard()
	ClickMinimap("LeftButton")
	ClickMinimap("LeftButton")
	lu.assertEquals(TotemMootFrame.current, 1, "stays where it was")
end

function TestOptions:testOtherClassesFallBackToTheMootBoard()
	local c = Start({ options = { minimapButton = true, minimapTab = "macros" } }, "WARRIOR")
	lu.assertEquals(ChooseTab(c), { "Last Used Tab", "Moot Board", "My Macros (Shamans Only)*" })
	ClickMinimap("LeftButton")
	lu.assertTrue(TotemMootFrame:IsVisible())
	lu.assertEquals(TotemMootFrame.current, 1)
end

function TestOptions:testTheGearMenuHasTheChoicesToo()
	local _, ns = Start()
	ns.Window.ShowBoard()
	local gear = TotemMootFrame.tabs[1].panel.options
	gear:GenerateMenu()
	local choices = gear.submenus["Opens"].options
	choices[3].pick()
	lu.assertEquals(ns.Options.Get("minimapTab"), "macros")
end

function TestOptions:testTheGearMenuHasGroups()
	local _, ns = Start()
	ns.Window.ShowBoard()
	local gear = TotemMootFrame.tabs[1].panel.options
	gear:GenerateMenu()
	lu.assertEquals(gear.order, {
		"# Moot Board",
		"Group Totems by Effect",
		"Hide Unlearned Totems",
		"Recommendations by Group",
		"Shift-Click for Own Choice",
		"-",
		"# Encounters",
		"Select Next Boss After Kill",
		"Fill Recommended",
		"Ready Check Reminder >",
		"-",
		"# Window",
		"slider",
		"Remember Position",
		"Lock Position",
		"Create Macro",
		"-",
		"# Minimap Button",
		"Show",
		"Opens >",
		"-",
		"# Chat",
		"Startup Message",
		"-",
		"Moot Options",
	})
end

--- What the minimap button opens doesn't matter while it is hidden.
function TestOptions:testOptionsOfAHiddenMinimapButtonAreGray()
	local _, ns, page = Start()
	ns.Window.ShowBoard()
	local gear = TotemMootFrame.tabs[1].panel.options
	gear:GenerateMenu()
	local row
	for _, dropdown in ipairs(page.dropdowns) do
		row = dropdown.setting.name == "Opens" and dropdown or row
	end
	lu.assertEquals(row.parent.setting.name, "Show")
	for _, isShown in ipairs({ false, true, false }) do
		ns.Options.Set("minimapButton", isShown)
		lu.assertEquals(gear.submenus["Opens"].enabled(), isShown, "also while the menu is open")
		lu.assertEquals(row.isEnabled(), isShown)
	end
end

function TestOptions:testTheSizeSliderInTheGearMenu()
	local _, ns, page = Start({ options = { windowSize = 90 } })
	ns.Window.ShowBoard()
	local gear = TotemMootFrame.tabs[1].panel.options
	gear:GenerateMenu()
	local slider = gear.sliders[1]
	local frame = slider.frame
	frame:SetEnabled(false) -- as another menu may have left it
	slider:Draw()
	lu.assertTrue(frame.enabled)
	lu.assertEquals({ frame.low, frame.high, frame.step }, { 70, 140, 5 })
	lu.assertEquals(frame:Text(), "Size: 90%")

	frame:Drag(115)
	lu.assertEquals(frame:Text(), "Size: 115%")
	lu.assertEquals(TotemMootDB.options.windowSize, 115)
	lu.assertEquals(TotemMootFrame:GetScale(), 1.15, "changes while the slider is dragged")
	lu.assertEquals(page.settings.TOTEMMOOT_WINDOWSIZE:GetValue(), 115)

	slider:Draw() -- the menu does this when another option is clicked
	lu.assertEquals(frame.value, 115)
	slider:Close()
	frame:Drag(80)
	lu.assertEquals(ns.Options.Get("windowSize"), 115)
end

--- Otherwise the slider would move away from the mouse.
function TestOptions:testTheGearMenuStaysWhereItIsWhileTheWindowChangesItsSize()
	local _, ns = Start()
	ns.Window.ShowBoard()
	local gear = TotemMootFrame.tabs[1].panel.options
	gear.GetLeft, gear.GetTop, gear.GetWidth, gear.GetHeight =
		function()
			return 600
		end, function()
			return 400
		end, function()
			return 15
		end, function()
			return 16
		end
	ns.Options.Set("windowSize", 120)
	gear:GenerateMenu()
	local spot = gear.menuAnchor.relativeTo
	lu.assertTrue(spot.parent == UIParent) -- a failing assertIs would print every connected frame
	local function Where()
		local _, relativeTo, relativePoint, x, y = spot:GetPoint()
		lu.assertTrue(relativeTo == UIParent)
		lu.assertEquals(relativePoint, "BOTTOMLEFT")
		return { x, y, spot.width, spot.height }
	end
	lu.assertEquals(Where(), { 720, 480, 18, 19.2 })
	gear.sliders[1]:Draw()
	gear.sliders[1].frame:Drag(140)
	lu.assertEquals(Where(), { 720, 480, 18, 19.2 })
	gear:GenerateMenu()
	lu.assertEquals(Where()[1], 840, "it follows the gear the next time")
end

function TestOptions:testSoundsTheGameLacksAreReset()
	for saved, expected in pairs({ [353392] = 316447, [353428] = 316447, [316493] = 316493, [8960] = 8960 }) do
		local _, ns = Start({ schema = 3, options = { chimeSound = saved, selectHovered = true, selectNext = true } })
		lu.assertEquals(ns.Options.Get("chimeSound"), expected)
		lu.assertNil(TotemMootDB.options.selectHovered, "no longer an option")
		lu.assertTrue(ns.Options.Get("selectNext"), "other options are kept")
	end
end
