local lu = require("luaunit")
local client = require("client")

TestAddon = {}

local function Start(class)
	local c = client.New()
	c.class = class or "SHAMAN"
	local ns = c:Load("TotemMoot", client.TocFiles("TotemMoot.toc"))
	return c, ns
end

function TestAddon:testSettingsWaitForOurOwnSavedVariables()
	local c, ns = Start()
	c:Fire("ADDON_LOADED", "SomeOtherAddon")
	lu.assertNil(ns.Settings.account)
	c:Fire("ADDON_LOADED", "TotemMoot")
	lu.assertNotNil(ns.Settings.account)
end

function TestAddon:testLoadsQuietly()
	local c = Start()
	c:Fire("ADDON_LOADED", "TotemMoot")
	lu.assertEquals(c.chat, {})
end

function TestAddon:testTheStartupMessageIsOptional()
	for _, isOn in ipairs({ false, true }) do
		local c = require("shaman").Start(function()
			TotemMootDB = { options = { startupMessage = isOn } }
		end)
		local expected = isOn and { "|cff0070ddTotem Moot|r loaded. Type /moot to open the window." } or {}
		lu.assertEquals(c.chat, expected)
	end
	local c = require("shaman").Start(function()
		TotemMootDB = nil
	end)
	lu.assertEquals(c.chat, {}, "off for new players")
end

function TestAddon:testStatusCommand()
	local c, ns = Start("WARRIOR")
	c.inGroup, c.inRaid = true, true
	SlashCmdList.TOTEMMOOT("status")
	lu.assertStrContains(c:ChatText(), "1.2.3")
	lu.assertStrContains(c:ChatText(), ns.L.STATUS_GROUP_RAID)
	lu.assertStrContains(c:ChatText(), ns.L.STATUS_ROLE_OTHER)
end

function TestAddon:testCommandsIgnoreCaseAndReportTypos()
	local c, ns = Start()
	SlashCmdList.TOTEMMOOT("HELP")
	lu.assertStrContains(c:ChatText(), ns.L.COMMAND_HELP)
	SlashCmdList.TOTEMMOOT("hlep")
	lu.assertStrContains(c:ChatText(), "hlep")
end

function TestAddon:testOtherClassesGetOnlyTheBoard()
	local c = Start("WARRIOR")
	c:Fire("ADDON_LOADED", "TotemMoot")
	c:Fire("PLAYER_ENTERING_WORLD", true, false)
	SlashCmdList.TOTEMMOOT("")
	lu.assertTrue(TotemMootFrame:IsVisible())
	lu.assertEquals(#TotemMootFrame.tabs, 1)
end
