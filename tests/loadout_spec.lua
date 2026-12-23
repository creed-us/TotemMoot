local lu = require("luaunit")
local shaman = require("shaman")

TestLoadout = {}

function TestLoadout:setUp()
	self.client, self.ns = shaman.Start()
	self.loadout = self.ns.Loadout
end

--- Without the player turning something on, the addon must not write anything.
function TestLoadout:testEverythingStartsOff()
	for _, kind in ipairs(self.loadout.MACRO_KINDS) do
		lu.assertFalse(self.loadout.IsManaged(kind))
	end
	lu.assertEquals(self.loadout.CallPage(), 0)
	lu.assertFalse(self.loadout.ManagesAnything())
end

function TestLoadout:testChoosingTotemsAloneWritesNothing()
	self.loadout.SetPick("earth", "strength")
	self.loadout.SetPick("air", "windfury")
	self.ns.Apply.Request()
	lu.assertEquals(self.client.writes, 0)
end

function TestLoadout:testMove()
	self.loadout.Move(4, 1)
	lu.assertEquals(self.loadout.Order(), { "fire", "air", "earth", "water" })
	self.loadout.Move(1, 0)
	self.loadout.Move(4, 5)
	lu.assertEquals(self.loadout.Order(), { "fire", "air", "earth", "water" })
end

function TestLoadout:testSequenceFollowsOrderAndSkipsWhatDoesNotApply()
	self.loadout.SetPick("earth", "strength")
	self.loadout.SetPick("fire", "searing")
	self.loadout.SetPick("water", "manaspring")
	self.loadout.Move(3, 1) -- water first; no totem is chosen for air
	self.loadout.SetInSequence("fire", false)
	lu.assertEquals(self.loadout.SequenceKeys(), { "manaspring", "strength" })
	self.client.forgotten[5675] = true
	lu.assertEquals(self.loadout.SequenceKeys(), { "strength" })
end

function TestLoadout:testATotemMustMatchItsElement()
	lu.assertError(self.loadout.SetPick, "earth", "windfury")
end

function TestLoadout:testTotemDataIsConsistent()
	local spells = {}
	for key, totem in pairs(self.ns.Totems.byKey) do
		lu.assertEquals(totem.key, key)
		lu.assertNotNil(self.ns.Totems.SLOT[totem.element])
		lu.assertNil(spells[totem.spell], "two totems share a spell ID")
		spells[totem.spell] = true
	end
end

--- Mana Tide could be selected before 1.0.0-beta1.
function TestLoadout:testASavedTotemTheAddonNoLongerHasIsForgotten()
	self.ns.Settings.character.picks.water = "manatide"
	lu.assertNil(self.ns.Loadout.Pick("water"))
	lu.assertNil(self.ns.Loadout.Current("water"))
end
