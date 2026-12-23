local lu = require("luaunit")
local client = require("client")

TestOptions = {}

local function Start(saved, class)
	local c = client.New()
	c.class = class or "SHAMAN"
	TotemMootDB = saved
	local ns = c:Load("TotemMoot", client.TocFiles("TotemMoot.toc"))
	c:Fire("ADDON_LOADED", "TotemMoot")
	TotemMootMinimapButton, TotemMootFrame = nil, nil
	c:Fire("PLAYER_LOGIN")
	return c, ns, c.optionsPage
end

function TestOptions:testThePageHasEveryOption()
	local _, ns, page = Start()
	lu.assertEquals(page.name, "Totem Moot")
	local count = 0
	for option, default in pairs(ns.Settings.DEFAULT_OPTIONS) do
		count = count + 1
		local setting = page.settings["TOTEMMOOT_" .. option:upper()]
		lu.assertEquals(setting.name, ns.L["OPTION_" .. option])
		lu.assertEquals(setting.default, default)
		lu.assertEquals(setting:GetValue(), default)
	end
	lu.assertEquals(#page.checkboxes + #page.dropdowns, count)
	lu.assertEquals(#ns.Options.LIST, count)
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
	c.cursor = { 0, 600 } -- straight above the map
	button.scripts.OnUpdate(button)
	lu.assertAlmostEquals(TotemMootDB.minimapAngle, 90, 0.001)
	lu.assertAlmostEquals(button.point[4], 0, 0.001)
	lu.assertAlmostEquals(button.point[5], 105, 0.001)

	button:Hide() -- mid-drag
	lu.assertNil(button.scripts.OnUpdate, "nothing runs per frame when not dragging")
end

--- EllesmereUI and others gather buttons at login and move them into a row of their own.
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

--- Picks from the button's right-click menu. Returns the labels, with the chosen one marked.
local function ChooseTab(c, label)
	ClickMinimap("RightButton")
	local labels = {}
	for _, option in ipairs(c.menu.options) do
		if option.label == label then option.pick() end
		labels[#labels + 1] = option.label .. (option.selected and "*" or "")
	end
	return labels
end

function TestOptions:testRightClickChoosesWhichTabTheButtonOpens()
	local c, ns, page = Start({ options = { minimapButton = true } })
	lu.assertEquals(ChooseTab(c, "Raid Board"), { "Last used tab*", "Raid Board", "My Macros" })
	lu.assertNil(TotemMootFrame, "choosing doesn't open the window")
	lu.assertEquals(page.settings.TOTEMMOOT_MINIMAPTAB:GetValue(), "board")

	ClickMinimap("LeftButton")
	lu.assertEquals(TotemMootFrame.current, 1, "although a shaman alone would start on macros")
	ClickMinimap("LeftButton")
	lu.assertFalse(TotemMootFrame:IsVisible())

	page.settings.TOTEMMOOT_MINIMAPTAB:SetValue("macros")
	lu.assertEquals(ChooseTab(c), { "Last used tab", "Raid Board", "My Macros*" })
	ClickMinimap("LeftButton")
	lu.assertEquals(TotemMootFrame.current, 2)
	ClickMinimap("LeftButton")

	ChooseTab(c, "Last used tab")
	ns.Window.ShowBoard()
	ClickMinimap("LeftButton")
	ClickMinimap("LeftButton")
	lu.assertEquals(TotemMootFrame.current, 1, "stays where it was")
end

function TestOptions:testOtherClassesFallBackToTheRaidBoard()
	local c = Start({ options = { minimapButton = true, minimapTab = "macros" } }, "WARRIOR")
	lu.assertEquals(ChooseTab(c), { "Last used tab", "Raid Board", "My Macros (shamans only)*" })
	ClickMinimap("LeftButton")
	lu.assertTrue(TotemMootFrame:IsVisible())
	lu.assertEquals(TotemMootFrame.current, 1)
end

function TestOptions:testTheGearMenuHasTheChoicesToo()
	local _, ns = Start()
	ns.Window.ShowBoard()
	local gear = TotemMootFrame.tabs[1].panel.options
	gear:GenerateMenu()
	local choices = gear.submenus["Minimap button opens"].options
	choices[3].pick()
	lu.assertEquals(ns.Options.Get("minimapTab"), "macros")
end
