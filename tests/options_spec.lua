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
			lu.assertEquals(setting.default, default)
		end
		lu.assertTrue(#setting.name <= 28, "the page cuts off longer names: " .. setting.name)
		lu.assertEquals(setting.tooltip, ns.L["TIP_OPTION_" .. option])
		lu.assertNotStrContains(setting.tooltip, "TIP_OPTION_")
	end
	lu.assertEquals(#page.checkboxes + #page.dropdowns, count)
	for action in pairs(ns.Options.ACTIONS) do
		local button = page.buttons[2]
		lu.assertEquals(button.name, ns.L["OPTION_" .. action])
		lu.assertEquals(button.tooltip, ns.L["TIP_OPTION_" .. action])
		lu.assertTrue(#button.name <= 28)
	end
	lu.assertEquals(#page.headings, #ns.Options.SECTIONS)
	for _, heading in ipairs(page.headings) do
		lu.assertNotStrContains(heading.heading, "SECTION_", "every heading has a text")
	end
	for _, dropdown in ipairs(page.dropdowns) do
		for _, entry in ipairs(dropdown.options) do
			lu.assertNotStrContains(entry.label, "CHOICE_")
		end
	end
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
	lu.assertEquals({ Ticked(page, option) }, { "Leader+Assistants+Trusted", "Leader, Assistants, Trusted" },
		"by default")
	ClickEntry(page, option, 6)
	lu.assertEquals({ Ticked(page, option) }, { "Leader+Assistants+Guild Members+Friends+Trusted+All", "All" })
	ClickEntry(page, option, 2)
	lu.assertEquals({ Ticked(page, option) },
		{ "Leader+Guild Members+Friends+Trusted", "Leader, Guild Members, Friends, Trusted" }, "All is cleared too")
	lu.assertEquals(ns.Options.Get(option),
		{ leader = true, assistants = false, guild = true, friends = true, trusted = true })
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

function TestOptions:testTheFollowChecklistInTheGearMenu()
	local _, ns, page = Start()
	ns.Window.ShowBoard()
	local gear = TotemMootFrame.tabs[1].panel.options
	local function Entry(label)
		gear:GenerateMenu()
		local menu = gear.submenus[ns.L.OPTION_followInRaid]
		for _, option in ipairs(menu.options) do
			if option.label == label then return option end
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
	ns.Window.ShowBoard()
	local gear = TotemMootFrame.tabs[1].panel.options
	gear:GenerateMenu()
	local shown = {}
	GameTooltip_SetTitle = function(_, text) shown.title = text end
	GameTooltip_AddNormalLine = function(_, text) shown.text = text end
	for _, option in ipairs(gear.options) do
		option.showTooltip()
		lu.assertEquals(shown.title, option.label)
		lu.assertNotStrContains(shown.text, "TIP_OPTION_")
	end
	gear.submenus["Follow in Raids"].options[1].showTooltip()
	lu.assertEquals(shown, { title = "Follow in Raids", text = ns.L.TIP_OPTION_followInRaid })
end

function TestOptions:testAChecklistIsSaved()
	local _, ns = Start(nil, "SHAMAN",
		{ schema = 2, options = { followInRaid = { leader = false, guild = true } } })
	lu.assertEquals(ns.Options.Get("followInRaid"),
		{ leader = false, assistants = true, guild = true, friends = false, trusted = true })
	lu.assertNotIs(ns.Options.Get("followInGroup"), ns.Settings.DEFAULT_CHARACTER_OPTIONS.followInGroup)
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
	function Minimap:GetWidth() return 300 end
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
		if option.label == label then option.pick() end
		if not option.label:find("Assignments") then
			labels[#labels + 1] = option.label .. (option.selected and "*" or "")
		end
	end
	return labels
end

function TestOptions:testRightClickChoosesWhichTabTheButtonOpens()
	local c, ns, page = Start({ options = { minimapButton = true } })
	lu.assertEquals(ChooseTab(c, "Raid Board"), { "Last Used Tab*", "Raid Board", "My Macros" })
	lu.assertNil(TotemMootFrame, "choosing doesn't open the window")
	lu.assertEquals(page.settings.TOTEMMOOT_MINIMAPTAB:GetValue(), "board")

	ClickMinimap("LeftButton")
	lu.assertEquals(TotemMootFrame.current, 1, "although a shaman alone would start on macros")
	ClickMinimap("LeftButton")
	lu.assertFalse(TotemMootFrame:IsVisible())

	page.settings.TOTEMMOOT_MINIMAPTAB:SetValue("macros")
	lu.assertEquals(ChooseTab(c), { "Last Used Tab", "Raid Board", "My Macros*" })
	ClickMinimap("LeftButton")
	lu.assertEquals(TotemMootFrame.current, 2)
	ClickMinimap("LeftButton")

	ChooseTab(c, "Last Used Tab")
	ns.Window.ShowBoard()
	ClickMinimap("LeftButton")
	ClickMinimap("LeftButton")
	lu.assertEquals(TotemMootFrame.current, 1, "stays where it was")
end

function TestOptions:testOtherClassesFallBackToTheRaidBoard()
	local c = Start({ options = { minimapButton = true, minimapTab = "macros" } }, "WARRIOR")
	lu.assertEquals(ChooseTab(c), { "Last Used Tab", "Raid Board", "My Macros (Shamans Only)*" })
	ClickMinimap("LeftButton")
	lu.assertTrue(TotemMootFrame:IsVisible())
	lu.assertEquals(TotemMootFrame.current, 1)
end

function TestOptions:testTheGearMenuHasTheChoicesToo()
	local _, ns = Start()
	ns.Window.ShowBoard()
	local gear = TotemMootFrame.tabs[1].panel.options
	gear:GenerateMenu()
	local choices = gear.submenus["Minimap Button Opens"].options
	choices[3].pick()
	lu.assertEquals(ns.Options.Get("minimapTab"), "macros")
end
