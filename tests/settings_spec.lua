local lu = require("luaunit")
local client = require("client")

TestSettings = {}

function TestSettings:setUp()
	self.settings = client.New():Load("TotemMoot", { "Core/Settings.lua" }).Settings
end

function TestSettings:testFillsGapsButKeepsSavedValues()
	local saved = { kept = false, nested = { a = 1 } }
	local result = self.settings.ApplyDefaults(saved, { kept = true, added = 5, nested = { a = 9, b = 2 } })
	lu.assertIs(result, saved)
	lu.assertEquals(result, { kept = false, added = 5, nested = { a = 1, b = 2 } })
end

function TestSettings:testSavedDataNeverSharesATableWithTheDefaults()
	local defaults = { list = {} }
	local result = self.settings.ApplyDefaults(nil, defaults)
	result.list.changed = true
	lu.assertNil(defaults.list.changed)
end

function TestSettings:testInitializeCreatesBothTables()
	self.settings.Initialize()
	lu.assertEquals(TotemMootDB.schema, self.settings.SCHEMA)
	lu.assertIs(self.settings.account, TotemMootDB)
	lu.assertIs(self.settings.character, TotemMootCharDB)
end
