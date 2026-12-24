local lu = require("luaunit")
local shaman = require("shaman")

-- Call of the Elements uses actions 133-136 (Fire, Earth, Water, Air). Ancestors uses 137-140.
local FIRE, EARTH, AIR = 133, 134, 136
local ANCESTORS_EARTH = 138
local STRENGTH, TREMOR, WINDFURY, GROUNDING = 10442, 8143, 10614, 8177

TestCalls = {}

function TestCalls:setUp()
	self.client, self.ns = shaman.Start()
	self.loadout, self.calls = self.ns.Loadout, self.ns.CallWriter
	self.client.slots = { [EARTH] = TREMOR, [FIRE] = 999, [ANCESTORS_EARTH] = TREMOR }
	self.loadout.SetPick("earth", "strength")
	self.loadout.SetPick("air", "windfury")
end

function TestCalls:Choose(page)
	self.loadout.SetCallPage(page)
	self.ns.Apply.Request()
end

function TestCalls:testFillsOnlyTheChosenCallAndOnlyChosenElements()
	self:Choose(1)
	lu.assertEquals(self.client.slots, {
		[EARTH] = STRENGTH,
		[AIR] = WINDFURY,
		[FIRE] = 999,
		[ANCESTORS_EARTH] = TREMOR,
	})
end

function TestCalls:testTurningOffRestoresFilledAndEmptySlots()
	self:Choose(1)
	self:Choose(0)
	lu.assertEquals(self.client.slots, { [EARTH] = TREMOR, [FIRE] = 999, [ANCESTORS_EARTH] = TREMOR })
end

function TestCalls:testRestoresTheOriginalAfterSeveralChanges()
	self:Choose(1)
	self.loadout.SetPick("air", "grounding")
	self.ns.Apply.Request()
	lu.assertEquals(self.client.slots[AIR], GROUNDING)
	self:Choose(0)
	lu.assertNil(self.client.slots[AIR])
end

function TestCalls:testSwitchingCallsRestoresTheFirst()
	self:Choose(1)
	self:Choose(2)
	lu.assertEquals(self.client.slots[EARTH], TREMOR)
	lu.assertEquals(self.client.slots[ANCESTORS_EARTH], STRENGTH)
end

function TestCalls:testAPlayersOwnChangeIsKept()
	self:Choose(1)
	self.client.slots[EARTH] = TREMOR
	self.ns.Apply.Request()
	lu.assertEquals(self.calls.State("earth"), "changed")
	lu.assertEquals(self.client.slots[EARTH], TREMOR)

	self.calls.Reapply()
	self.ns.Apply.Request()
	lu.assertEquals(self.client.slots[EARTH], STRENGTH)
end

function TestCalls:testTurningOffKeepsAPlayersOwnChange()
	self:Choose(1)
	self.client.slots[AIR] = GROUNDING
	self:Choose(0)
	lu.assertEquals(self.client.slots[AIR], GROUNDING)
end

function TestCalls:testNoPreferenceGivesTheSlotBack()
	self:Choose(1)
	self.loadout.SetPick("earth", nil)
	self.ns.Apply.Request()
	lu.assertEquals(self.client.slots[EARTH], TREMOR)
end

function TestCalls:testCombatDelaysBothFillingAndRestoring()
	self.client:EnterCombat()
	self:Choose(1)
	lu.assertEquals(self.client.slots[EARTH], TREMOR)
	self.client:LeaveCombat()
	lu.assertEquals(self.client.slots[EARTH], STRENGTH)

	self.client:EnterCombat()
	self:Choose(0)
	self.client:LeaveCombat()
	lu.assertEquals(self.client.slots[EARTH], TREMOR)
end

function TestCalls:testNothingIsRewrittenWhenUpToDate()
	self:Choose(1)
	local writes = self.client.writes
	self.ns.Apply.Request()
	lu.assertEquals(self.client.writes, writes)
end

--- The spellbook may still be loading at login, which looks the same as unlearned totems.
function TestCalls:testAnUnknownTotemChangesNothing()
	self:Choose(1)
	self.client.forgotten[8075] = true
	self.ns.Apply.Request()
	lu.assertEquals(self.calls.State("earth"), "unknown")
	lu.assertEquals(self.client.slots[EARTH], STRENGTH)
end

function TestCalls:testALowerRankIsReplacedAfterTraining()
	self:Choose(1)
	TotemMootCharDB.call.written.earth = 8075
	self.client.slots[EARTH] = 8075
	self.client:Fire("SPELLS_CHANGED")
	self.client:RunTimers()
	lu.assertEquals(self.client.slots[EARTH], STRENGTH)
	self:Choose(0)
	lu.assertEquals(self.client.slots[EARTH], TREMOR)
end
