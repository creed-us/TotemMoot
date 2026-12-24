--- Tests that the probe restores the Call slot and macros it changes.

local lu = require("luaunit")
local client = require("client")

local SLOT = 133 -- first action of the Call bar when it is on bar 12

TestProbe = {}

function TestProbe:setUp()
	local c = client.New()
	self.client = c
	c.slots = { [SLOT] = 100 }
	c.canWrite = true
	c.macros = {}

	Enum = {
		SpellBookSpellBank = { Player = 0 },
		AddOnRestrictionType = { Combat = 0 },
	}
	Constants = { MacroConsts = { MAX_CHARACTER_MACROS = 30 } }
	C_RestrictedActions = {
		IsAddOnRestrictionActive = function()
			return false
		end,
	}
	C_ActionBar = {
		GetMultiCastBarIndex = function()
			return 12
		end,
	}
	C_Spell = {
		GetSpellName = function(id)
			return "Spell " .. id
		end,
		GetSpellLevelLearned = function()
			return 20
		end,
	}
	C_ChatInfo = {
		RegisterAddonMessagePrefix = function() end,
		InChatMessagingLockdown = function()
			return c.locked == true
		end,
		SendAddonMessage = function()
			c.sent = (c.sent or 0) + 1
			return 0
		end,
	}
	C_UnitAuras = {
		GetAuraDataByIndex = function(unit, index)
			return (c.auras[unit] or {})[index]
		end,
	}
	GetActionInfo = function(action)
		if c.slots[action] then
			return "spell", c.slots[action]
		end
	end
	GetMultiCastTotemSpells = function(slot)
		if slot == 1 then
			return 100, 200
		end
	end
	SetMultiCastSpell = function(action, spell)
		if c.canWrite then
			c.slots[action] = spell
		end
	end
	GetBuildInfo = function()
		return "1.60.1", "71542"
	end
	date = function()
		return "now"
	end
	CopyTable = function(t)
		local copy = {}
		for key, value in pairs(t) do
			copy[key] = value
		end
		return copy
	end
	UnitFullName = function()
		return "Me", "Realm"
	end
	UnitIsUnit = function(a, b)
		return a == b
	end
	GetInstanceInfo = function()
		return "World", "none"
	end
	GetNumSubgroupMembers = function()
		return 1
	end
	GetMacroIndexByName = function(name)
		return c.macros[name] and 121 or 0
	end
	GetNumMacros = function()
		return 0, 0
	end
	CreateMacro = function(name, _, body)
		c.macros[name] = body
		return 121
	end
	EditMacro = function(_, _, _, body)
		c.macros.MootProbe = body:sub(1, 255)
		return 121
	end
	GetMacroInfo = function()
		return "MootProbe", 1, c.macros.MootProbe
	end
	DeleteMacro = function()
		c.macros.MootProbe = nil
	end

	c:Load("TotemMootProbe", { "tools/Probe/Probe.lua" })
	c:Fire("ADDON_LOADED", "TotemMootProbe")
	self.run = SlashCmdList.TOTEMMOOTPROBE
end

function TestProbe:LastEntry()
	return TotemMootProbeDB.log[#TotemMootProbeDB.log]
end

function TestProbe:testCallWriteIsRecordedThenUndone()
	self.run("call")
	lu.assertEquals(self.client.slots[SLOT], 200)
	self.client:RunTimers()
	lu.assertTrue(self:LastEntry().data.changed)
	lu.assertEquals(self.client.slots[SLOT], 100)
	self.client:RunTimers()
	lu.assertNil(TotemMootProbeCharDB.restore)
end

function TestProbe:testRestoreBlockedByCombatHappensAfterwards()
	self.client.inCombat = true
	self.run("call")
	self.client.canWrite = false
	self.client:RunTimers()
	self.client:RunTimers()
	lu.assertEquals(self.client.slots[SLOT], 200)

	self.client.inCombat, self.client.canWrite = false, true
	self.client:Fire("PLAYER_REGEN_ENABLED")
	lu.assertEquals(self.client.slots[SLOT], 100)
end

function TestProbe:testCombatEndingMidTestDoesNotSpoilTheResult()
	self.client.inCombat = true
	self.run("call")
	self.client.inCombat = false
	self.client:Fire("PLAYER_REGEN_ENABLED")
	self.client:RunTimers()
	local entry
	for _, logged in ipairs(TotemMootProbeDB.log) do
		if logged.test == "call-combat" then
			entry = logged
		end
	end
	lu.assertTrue(entry.data.changed)
	lu.assertEquals(self.client.slots[SLOT], 100)
end

function TestProbe:testMacroTestLeavesNothingBehind()
	self.run("macro")
	lu.assertEquals(self:LastEntry().data.savedLength, 255)
	lu.assertEquals(self.client.macros, {})
end

function TestProbe:testMacroTestRefusesToTouchAnExistingMacro()
	self.client.macros.MootProbe = "mine"
	self.run("macro")
	lu.assertEquals(self.client.macros.MootProbe, "mine")
end

function TestProbe:testBuffsReportsOnlyWhatIsNew()
	local old = { spellId = 1, name = "Old" }
	self.client.auras = { player = { old }, party1 = { old } }
	self.run("before")
	self.client.auras.party1 = { old, { spellId = 2, name = "Totem" }, { spellId = 2, name = "Totem" } }
	self.run("after strength")
	local units = self:LastEntry().data.units
	lu.assertEquals(units[1].gained, {})
	lu.assertEquals(units[2].gained["2:Totem"].count, 2)
	lu.assertNil(units[2].gained["1:Old"])
end

function TestProbe:testMessageChecksOnlySendWhenTheLockChanges()
	self.client:Fire("PLAYER_REGEN_DISABLED")
	self.client:Fire("PLAYER_REGEN_ENABLED")
	lu.assertEquals(self.client.sent, 1)
	self.client.locked = true
	self.client:Fire("ENCOUNTER_START")
	lu.assertEquals(self.client.sent, 2)
	lu.assertTrue(self:LastEntry().data.locked)
end
