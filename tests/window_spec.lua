--- Drives the window through its controls. The widgets are stand-ins, so this catches
-- script errors and wrong wiring, not how anything looks.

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
	lu.assertEquals(row.status.text.text_, self.ns.L.STATE_ok)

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

function TestWindow:testCallMenuListsOnlyLearnedCalls()
	lu.assertEquals(#self.window.call.page.options, 3) -- none, Elements, Ancestors
	Pick(self.window.rows[2].dropdown, "Strength")
	Pick(self.window.call.page, "Elements")
	lu.assertEquals(self.client.slots[134], 10442)
	lu.assertEquals(self.window.call.status.text.text_, self.ns.L.CALL_STATE_ok)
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

--- Every status the code can produce needs words; a missing one would show its key.
function TestWindow:testEveryStateHasText()
	for _, state in ipairs({ "nopick", "unknown", "toolong", "ok", "create", "update",
		"missing", "edited", "nametaken", "full" }) do
		lu.assertNotEquals(self.ns.L["STATE_" .. state], "STATE_" .. state)
	end
	for _, state in ipairs({ "nopick", "pending", "ok", "changed", "unknown", "notallowed" }) do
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
