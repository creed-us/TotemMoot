local lu = require("luaunit")
local shaman = require("shaman")

local STRENGTH = "#showtooltip\n/cast Strength of Earth Totem"

TestMacros = {}

function TestMacros:setUp()
	self.client, self.ns = shaman.Start()
	self.loadout, self.writer = self.ns.Loadout, self.ns.MacroWriter
	self.loadout.SetPick("earth", "strength")
	self.loadout.SetPick("air", "windfury")
end

function TestMacros:OptIn(kind)
	self.writer.OptIn(kind)
	self.ns.Apply.Request()
end

function TestMacros:testOnlyTheMacroAskedForIsCreated()
	self.client:SetMacro("My own", "/dance")
	self:OptIn("earth")
	lu.assertEquals(#self.client.macros, 2)
	lu.assertEquals(self.client:Macro("Moot Earth"), STRENGTH)
	lu.assertEquals(self.client:Macro("My own"), "/dance")
end

function TestMacros:testSequenceText()
	self:OptIn("sequence")
	lu.assertEquals(
		self.client:Macro("Moot Sequence"),
		"#showtooltip\n/castsequence reset=combat/15 Windfury Totem, Strength of Earth Totem"
	)
end

function TestMacros:testANewChoiceUpdatesTheMacroOnce()
	self:OptIn("earth")
	self.loadout.SetPick("earth", "tremor")
	self.ns.Apply.Request()
	self.ns.Apply.Request()
	lu.assertEquals(self.client:Macro("Moot Earth"), "#showtooltip\n/cast Tremor Totem")
	lu.assertEquals(self.client.writes, 2)
end

function TestMacros:testAnEditedMacroIsLeftAloneUntilConfirmed()
	self:OptIn("earth")
	self.client:SetMacro("Moot Earth", STRENGTH .. "\n/say Totem!")
	self.loadout.SetPick("earth", "tremor")
	self.ns.Apply.Request()
	lu.assertEquals(self.writer.State("earth"), "edited")
	lu.assertStrContains(self.client:Macro("Moot Earth"), "/say Totem!")

	self.writer.Overwrite("earth")
	self.ns.Apply.Request()
	lu.assertEquals(self.client:Macro("Moot Earth"), "#showtooltip\n/cast Tremor Totem")
end

function TestMacros:testAPlayersMacroWithOurNameIsLeftAlone()
	self.client:SetMacro("Moot Earth", "/dance")
	self:OptIn("earth")
	lu.assertEquals(self.writer.State("earth"), "nametaken")
	lu.assertEquals(self.client:Macro("Moot Earth"), "/dance")
end

function TestMacros:testADeletedMacroStaysDeletedUntilAskedFor()
	self:OptIn("earth")
	self.client:DeleteMacro("Moot Earth")
	self.ns.Apply.Request()
	lu.assertEquals(self.writer.State("earth"), "missing")
	lu.assertNil(self.client:Macro("Moot Earth"))

	self.writer.Overwrite("earth")
	self.ns.Apply.Request()
	lu.assertEquals(self.client:Macro("Moot Earth"), STRENGTH)
end

function TestMacros:testTurningOffKeepsTheMacroAndStopsUpdating()
	self:OptIn("earth")
	self.loadout.SetManaged("earth", false)
	self.loadout.SetPick("earth", "tremor")
	self.ns.Apply.Request()
	lu.assertEquals(self.client:Macro("Moot Earth"), STRENGTH)

	self:OptIn("earth")
	lu.assertEquals(self.client:Macro("Moot Earth"), "#showtooltip\n/cast Tremor Totem")
end

function TestMacros:testTickingAgainAfterDeletingMakesANewOne()
	self:OptIn("earth")
	self.loadout.SetManaged("earth", false)
	self.client:DeleteMacro("Moot Earth")
	self:OptIn("earth")
	lu.assertEquals(self.client:Macro("Moot Earth"), STRENGTH)
end

function TestMacros:testNoTotemChosenMeansNoMacroAndNoChange()
	self:OptIn("water")
	lu.assertEquals(self.client.writes, 0)
	self:OptIn("earth")
	self.loadout.SetPick("earth", nil)
	self.ns.Apply.Request()
	lu.assertEquals(self.client:Macro("Moot Earth"), STRENGTH)
end

function TestMacros:testAFullMacroListIsReported()
	self.client.fullMacros = true
	self:OptIn("earth")
	lu.assertEquals(self.writer.State("earth"), "full")
	lu.assertEquals(self.client.writes, 0)
end

function TestMacros:testCombatDelaysTheWrite()
	self.client:EnterCombat()
	self:OptIn("earth")
	lu.assertEquals(self.ns.Apply.WaitingFor(), "combat")
	lu.assertEquals(self.client.writes, 0)
	self.client:LeaveCombat()
	lu.assertNil(self.ns.Apply.WaitingFor())
	lu.assertEquals(self.client:Macro("Moot Earth"), STRENGTH)
end

function TestMacros:testAnIdleMacroWindowDoesNotDelayTheWrite()
	self.client:OpenMacroWindow()
	self:OptIn("earth")
	lu.assertEquals(self.client:Macro("Moot Earth"), STRENGTH)
end

function TestMacros:testUnsavedTextDelaysTheWriteUntilSaved()
	self.client:OpenMacroWindow()
	MacroFrameText:SetText("/dance\n/cheer")
	self:OptIn("earth")
	lu.assertEquals(self.ns.Apply.WaitingFor(), "macrowindow")
	lu.assertEquals(self.client.writes, 0)

	self.client:SetMacro("A mine", "/dance\n/cheer")
	self.client:Fire("UPDATE_MACROS")
	lu.assertEquals(self.client.writes, 0, "must not write while the window is still saving")
	self.client:RunTimers()
	lu.assertEquals(self.client:Macro("Moot Earth"), STRENGTH)
end

function TestMacros:testUnsavedTextDelaysTheWriteUntilClosed()
	self.client:OpenMacroWindow()
	MacroFrameText:SetText("/dance\n/cheer")
	self:OptIn("earth")
	MacroFrame:Hide()
	self.client:RunTimers()
	lu.assertEquals(self.client:Macro("Moot Earth"), STRENGTH)
end

function TestMacros:testTheNameAndIconPopupDelaysTheWrite()
	self.client:OpenMacroWindow()
	MacroPopupFrame:Show()
	self:OptIn("earth")
	lu.assertEquals(self.client.writes, 0)
	MacroPopupFrame:Hide()
	self.client:RunTimers()
	lu.assertEquals(self.client:Macro("Moot Earth"), STRENGTH)
end

--- A difference introduced by the game when saving must not count as an edit by the player.
function TestMacros:testTextTheGameAltersIsNotTreatedAsAnEdit()
	local original = CreateMacro
	CreateMacro = function(name, icon, body, perCharacter)
		return original(name, icon, body .. " ;", perCharacter)
	end
	self:OptIn("earth")
	self.ns.Apply.Request()
	lu.assertEquals(self.writer.State("earth"), "ok")
	lu.assertEquals(self.client.writes, 1)
end

function TestMacros:testLongNamesDropTheTooltipThenGiveUp()
	local text = self.ns.MacroText
	local name = ("x"):rep(245)
	self.ns.Spells.Name = function()
		return name
	end
	lu.assertEquals(text.For("earth"), "/cast " .. name)
	name = ("x"):rep(250)
	local body, reason = text.For("earth")
	lu.assertNil(body)
	lu.assertEquals(reason, "toolong")
end
