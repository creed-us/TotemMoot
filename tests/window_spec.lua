--- Tests the window by clicking its controls. The widgets are stubs, so these tests find script
-- errors and wrong connections but say nothing about the layout.

local lu = require("luaunit")
local shaman = require("shaman")

TestWindow = {}

function TestWindow:setUp()
	self.client, self.ns = shaman.Start()
	self.client.slots = {}
	SlashCmdList.TOTEMMOOT("")
	self.frame = TotemMootFrame
	self.window = self.frame.tabs[2].panel
end

local function Click(widget)
	widget.scripts.OnClick(widget)
end

local function Tick(checkbox, checked)
	checkbox.checked = checked
	Click(checkbox)
end

local function Pick(dropdown, label)
	for _, option in ipairs(dropdown.options) do
		if option.label:find(label, 1, true) then
			return option.pick()
		end
	end
	error("no menu option " .. label)
end

function TestWindow:testOpeningChangesNothing()
	lu.assertTrue(self.window:IsVisible(), "a shaman on their own starts on My Macros")
	lu.assertEquals(self.client.writes, 0)
	SlashCmdList.TOTEMMOOT("")
	lu.assertFalse(self.window:IsVisible())
end

function TestWindow:testPickThenOptInToOneMacro()
	local row = self.window.rows[2]
	Pick(row.dropdown, "Strength")
	lu.assertEquals(self.client.writes, 0)
	Tick(row.manage, true)
	lu.assertEquals(#self.client.macros, 1)
	lu.assertTrue(row.macro.shown)
	lu.assertEquals(row.status.text.text_, "", "nothing to say when all is well")

	row.macro.scripts.OnDragStart(row.macro)
	lu.assertEquals(self.client.pickedUp, "Moot Earth")
end

function TestWindow:testArrowsReorderAndHeadingsFollow()
	local rows = self.window.rows
	lu.assertEquals(self.ns.Loadout.Order(), { "air", "earth", "water", "fire" })
	lu.assertEquals(rows[1].header.text_, "Air")
	Click(rows[1].down)
	lu.assertEquals(self.ns.Loadout.Order(), { "earth", "air", "water", "fire" })
	lu.assertEquals(rows[1].header.text_, "Earth")
	lu.assertEquals(rows[2].header.text_, "Air")

	Click(rows[4].up)
	lu.assertEquals(rows[3].header.text_, "Fire")
	lu.assertFalse(rows[1].up.enabled)
	lu.assertFalse(rows[4].down.enabled)
end

function TestWindow:testReplacingAnEditedMacroAsksFirst()
	local row = self.window.rows[2]
	Pick(row.dropdown, "Strength")
	Tick(row.manage, true)
	self.client:SetMacro("Moot Earth", "/dance")
	self.client:Fire("UPDATE_MACROS")
	self.client:RunTimers()
	lu.assertTrue(row.status.fix.shown)

	Click(row.status.fix)
	lu.assertEquals(self.client.popup.text2, "/dance")
	lu.assertEquals(self.client:Macro("Moot Earth"), "/dance")

	StaticPopupDialogs[self.client.popup.which].OnAccept(nil, self.client.popup.data)
	lu.assertStrContains(self.client:Macro("Moot Earth"), "Strength of Earth")
end

function TestWindow:testRecreatingADeletedMacro()
	local row = self.window.rows[2]
	Pick(row.dropdown, "Strength")
	Tick(row.manage, true)
	self.client:DeleteMacro("Moot Earth")
	self.client:Fire("UPDATE_MACROS")
	self.client:RunTimers()
	lu.assertFalse(row.macro.shown)
	Click(row.status.fix)
	lu.assertNotNil(self.client:Macro("Moot Earth"))
end

function TestWindow:testSequenceWarnsAboutCooldowns()
	Pick(self.window.rows[1].dropdown, "Grounding")
	Tick(self.window.sequence.manage, true)
	lu.assertStrContains(self.window.sequence.status.text.text_, "Grounding Totem")
	Pick(self.window.sequence.reset, self.ns.L["15"])
	lu.assertStrContains(self.client:Macro("Moot Sequence"), "reset=15 ")
end

function TestWindow:testSequenceMentionsATotemWithACooldown()
	local sequence = self.window.sequence
	Pick(self.window.rows[2].dropdown, "Strength")
	Tick(sequence.manage, true)
	lu.assertEquals(sequence.status.text.text_, "")
	Pick(self.window.rows[1].dropdown, "Grounding")
	lu.assertEquals(sequence.status.text.text_, "Grounding Totem has a cooldown and can hold up the sequence.")
end

function TestWindow:testCallMenuListsOnlyLearnedCalls()
	lu.assertEquals(#self.window.call.page.options, 3) -- none, Elements, Ancestors
	Pick(self.window.rows[2].dropdown, "Strength")
	Pick(self.window.call.page, "Elements")
	lu.assertEquals(self.client.slots[134], 10442)
	lu.assertEquals(self.window.call.status.text.text_, "")
	Pick(self.window.call.page, self.ns.L.CALL_NONE)
	lu.assertNil(self.client.slots[134])
end

function TestWindow:testFooterExplainsWaitingAndShamanPower()
	self.client.otherAddon = "ShamanPower"
	Pick(self.window.call.page, "Elements")
	lu.assertEquals(self.window.footer.text_, self.ns.L.CALL_SHAMANPOWER)
	self.client:EnterCombat()
	Pick(self.window.rows[2].dropdown, "Strength")
	Tick(self.window.rows[2].manage, true)
	lu.assertEquals(self.window.footer.text_, self.ns.L.WAITING_combat)
	lu.assertEquals(self.window.rows[2].status.text.text_, self.ns.L.WAITING_combat)
end

--- Without a text for a status, the window would show the name of the missing key.
function TestWindow:testEveryStateHasText()
	for _, state in ipairs({
		"nopick",
		"unknown",
		"toolong",
		"create",
		"update",
		"missing",
		"edited",
		"nametaken",
		"full",
	}) do
		lu.assertNotEquals(self.ns.L["STATE_" .. state], "STATE_" .. state)
	end
	for _, state in ipairs({ "nopick", "pending", "changed", "unknown", "notallowed" }) do
		lu.assertNotEquals(self.ns.L["CALL_STATE_" .. state], "CALL_STATE_" .. state)
	end
end

function TestWindow:testListensOnlyWhileOpen()
	self.frame:Hide()
	for _, frame in ipairs(self.client.frames) do
		lu.assertNil(frame.events.UPDATE_MACROS)
		lu.assertNil(frame.events.ACTIONBAR_SLOT_CHANGED)
	end
end

local function DragTo(frame, left, top)
	frame.GetLeft = function()
		return left
	end
	frame.GetTop = function()
		return top
	end
	frame.scripts.OnDragStop(frame)
end

function TestWindow:testThePositionIsRememberedOnlyWhenTurnedOn()
	DragTo(self.frame, 100, 700)
	lu.assertNil(TotemMootDB.windowPosition)
	self.ns.Options.Set("rememberPosition", true)
	lu.assertEquals(TotemMootDB.windowPosition, { left = 100, top = 700 }, "where it is now")
	DragTo(self.frame, 250, 600)

	local saved = TotemMootDB
	local _, ns = shaman.Start(function()
		TotemMootDB = saved
	end)
	SlashCmdList.TOTEMMOOT("")
	local point, _, relativePoint, left, top = TotemMootFrame:GetPoint()
	lu.assertEquals({ point, relativePoint, left, top }, { "TOPLEFT", "BOTTOMLEFT", 250, 600 })
	ns.Options.Set("rememberPosition", false)
	lu.assertNil(saved.windowPosition)
end

function TestWindow:testTheWindowOpensInTheCenterUnlessItsPositionIsKept()
	local function Reopen(tab)
		DragTo(self.frame, 250, 600)
		self.ns.Window.Open(tab == "macros" and "board" or "macros")
		lu.assertEquals(self.frame:GetPoint(), "TOPLEFT", "not while it is open")
		self.ns.Window.Toggle()
		self.ns.Window.Toggle(tab)
		return (self.frame:GetPoint())
	end
	for _, tab in ipairs({ "board", "macros" }) do
		lu.assertEquals(Reopen(tab), "CENTER")
		for _, option in ipairs({ "rememberPosition", "lockPosition" }) do
			self.ns.Options.Set(option, true)
			lu.assertEquals(Reopen(tab), "TOPLEFT")
			self.ns.Options.Set(option, false)
			lu.assertEquals(self.frame:GetPoint(), "TOPLEFT", "it doesn't jump when the option is turned off")
			lu.assertEquals(Reopen(tab), "CENTER")
		end
	end
end

--- A locked window can't be dragged, and stays in place after a /reload even if the option to remember
-- the position is off.
function TestWindow:testTheWindowCanBeLocked()
	local moves = 0
	self.frame.StartMoving = function()
		moves = moves + 1
	end
	self.frame.scripts.OnDragStart(self.frame)
	lu.assertEquals(moves, 1, "not locked by default")
	DragTo(self.frame, 250, 600)
	self.ns.Options.Set("lockPosition", true)
	self.frame.scripts.OnDragStart(self.frame)
	lu.assertEquals(moves, 1)

	local saved = TotemMootDB
	local _, ns = shaman.Start(function()
		TotemMootDB = saved
	end)
	SlashCmdList.TOTEMMOOT("")
	local _, _, _, left, top = TotemMootFrame:GetPoint()
	lu.assertEquals({ left, top }, { 250, 600 })

	ns.Options.Set("rememberPosition", true)
	ns.Options.Set("lockPosition", false)
	lu.assertNotNil(saved.windowPosition, "the other option still needs it")
	ns.Options.Set("rememberPosition", false)
	lu.assertNil(saved.windowPosition)
end

--- The window grows and shrinks around its center. The saved position doesn't depend on the size.
function TestWindow:testTheWindowSize()
	self.frame.GetCenter = function()
		return 400, 300
	end
	self.ns.Options.Set("windowSize", 80)
	lu.assertEquals(self.frame:GetScale(), 0.8)
	lu.assertEquals({ self.frame:GetPoint() }, { "CENTER", UIParent, "BOTTOMLEFT", 500, 375 })
	lu.assertNil(TotemMootDB.windowPosition)

	self.ns.Options.Set("rememberPosition", true)
	DragTo(self.frame, 100, 700)
	lu.assertEquals(TotemMootDB.windowPosition, { left = 80, top = 560 })
	local saved = TotemMootDB
	saved.options.windowSize = 125
	local _, ns = shaman.Start(function()
		TotemMootDB = saved
	end)
	SlashCmdList.TOTEMMOOT("")
	lu.assertEquals(TotemMootFrame:GetScale(), 1.25)
	local _, _, _, left, top = TotemMootFrame:GetPoint()
	lu.assertEquals({ left, top }, { 64, 448 })
	ns.TrustedList.Toggle()
	lu.assertEquals(TotemMootTrustedFrame:GetScale(), 1.25)
	ns.Options.Set("windowSize", 100)
	lu.assertEquals(TotemMootTrustedFrame:GetScale(), 1)
end

function TestWindow:testANewerVersionIsMentionedInTheWindow()
	lu.assertEquals(self.frame.update.text_, "")
	self.ns.Version.Saw("1.3.0")
	self.ns.Group.NotifyChanged()
	lu.assertEquals(self.frame.update.text_, "Update: 1.3.0")
	SlashCmdList.TOTEMMOOT("status")
	lu.assertStrContains(self.client:ChatText(), "Version 1.3.0 is available.")
end

function TestWindow:testTheKeyBindingOpensAndClosesTheWindow()
	TotemMoot_Toggle()
	lu.assertFalse(self.frame:IsVisible())
	TotemMoot_Toggle()
	lu.assertTrue(self.frame:IsVisible())
end
