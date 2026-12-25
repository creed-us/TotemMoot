--- Tests the whispers to shamans without the addon.

local lu = require("luaunit")
local Raid = require("raid")
local shaman = require("shaman")

TestWhispers = {}

local SETTLE = 40 -- seconds; longer than any delay in Sync/Group.lua

function TestWhispers:setUp()
	self.raid = Raid.New({
		{ first = "Lead", surname = "One", class = "WARRIOR", rank = 2 },
		{ first = "Assist", surname = "Two", rank = 1, group = 2 },
		{ first = "Sham", surname = "Three" },
		{ first = "Quiet", surname = "Six", addon = false },
		{ first = "Silent", surname = "Eight", addon = false, group = 2 },
	})
	self.raid:Run(SETTLE)
end

--- Clicks the button for one player and returns the whispers that this sent.
function TestWhispers:Send(first)
	local player = self.raid.players[first]
	local before = #player.client.whispers
	player.ns.Whispers.Send()
	local sent = {}
	for index = before + 1, #player.client.whispers do
		sent[#sent + 1] = table.concat(player.client.whispers[index], " <- ")
	end
	return sent
end

function TestWhispers:Problem(first)
	return (self.raid.players[first].ns.Whispers.Problem())
end

function TestWhispers:testOnlyShamansWithoutTheAddonAreTold()
	lu.assertEquals(self:Problem("Lead"), "nothing")
	lu.assertEquals(self:Send("Lead"), {})
	self.raid:Edit("Lead", "Quiet", "earth", "tremor")
	self.raid:Edit("Lead", "Quiet", "air", "windfury")
	self.raid:Edit("Lead", "Quiet", "fire", "none") -- Own Choice
	self.raid:Edit("Lead", "Sham", "air", "grounding")
	self.raid:Run(5)
	lu.assertEquals(self:Send("Lead"), { "Quiet Six <- [Totem Moot] Your totems: Windfury, Tremor" })
end

--- Clicking again and again sends nothing until a minute has passed and something has changed.
function TestWhispers:testRepeatedClicksSendNothing()
	self.raid:Edit("Lead", "Quiet", "air", "windfury")
	lu.assertEquals(#self:Send("Lead"), 1)
	self.raid:Edit("Lead", "Quiet", "earth", "tremor")
	for _ = 1, 59 do
		lu.assertEquals(self:Problem("Lead"), "wait")
		lu.assertEquals(self:Send("Lead"), {})
		self.raid:Run(1)
	end
	self.raid:Run(1)
	lu.assertEquals(self:Send("Lead"), { "Quiet Six <- [Totem Moot] Your totems: Windfury, Tremor" })
	self.raid:Run(120)
	lu.assertEquals(self:Problem("Lead"), "told")
	lu.assertEquals(self:Send("Lead"), {})

	self.raid:Edit("Lead", "Silent", "air", "windfury")
	lu.assertEquals(self:Send("Lead"), { "Silent Eight <- [Totem Moot] Your totems: Windfury" }, "only who is affected")
end

function TestWhispers:testAssistantsDoNotRepeatEachOther()
	self.raid:Edit("Lead", "Quiet", "air", "windfury")
	self.raid:Run(5)
	lu.assertNil(self:Problem("Assist"))
	lu.assertEquals(#self:Send("Lead"), 1)
	self.raid:Run(5)
	lu.assertEquals(self:Problem("Assist"), "wait")
	self.raid:Run(60)
	lu.assertEquals(self:Problem("Assist"), "told")
	self.raid:Edit("Assist", "Quiet", "air", "grounding")
	lu.assertEquals(self:Send("Assist"), { "Quiet Six <- [Totem Moot] Your totems: Grounding" })
end

function TestWhispers:testAReloadDoesNotResetTheLimits()
	self.raid:Edit("Lead", "Quiet", "air", "windfury")
	self:Send("Lead")
	self.raid:Reload("Lead")
	self.raid:Run(SETTLE)
	lu.assertEquals(self:Problem("Lead"), "wait")
	self.raid:Run(60)
	lu.assertEquals(self:Problem("Lead"), "told")
end

function TestWhispers:testAShamanIsToldWhenTheirTotemsAreRemoved()
	self.raid:Edit("Lead", "Quiet", "air", "windfury")
	self:Send("Lead")
	self.raid:Run(61)
	self.raid:Edit("Lead", "Quiet", "air", nil)
	lu.assertEquals(self:Send("Lead"), { "Quiet Six <- [Totem Moot] You no longer have any assigned totems." })
	self.raid:Run(61)
	lu.assertEquals(self:Send("Lead"), {})
end

function TestWhispers:testAShamanWhoComesBackIsToldAgain()
	self.raid:Edit("Lead", "Quiet", "air", "windfury")
	self:Send("Lead")
	self.raid:Leave("Quiet")
	self.raid:Run(61)
	lu.assertNil(self.raid.players.Lead.env.TotemMootCharDB.group.told["Quiet Six"])
	lu.assertFalse(self:Problem("Lead") == nil, "they aren't in the group")
	self.raid:Join({ first = "Quiet", surname = "Six", addon = false })
	self.raid:Run(SETTLE)
	lu.assertEquals(#self:Send("Lead"), 1)
end

function TestWhispers:testNotInCombatOrWhileChatIsBlocked()
	self.raid:Edit("Lead", "Quiet", "air", "windfury")
	local client = self.raid.players.Lead.client
	client.inCombat = true
	lu.assertEquals(self:Problem("Lead"), "combat")
	lu.assertEquals(self:Send("Lead"), {})
	client.inCombat, client.locked = false, true
	lu.assertEquals(self:Problem("Lead"), "blocked")
	lu.assertEquals(self:Send("Lead"), {})
	client.locked = false
	lu.assertEquals(#self:Send("Lead"), 1)
end

function TestWhispers:testMembersWithoutARankCannotWhisper()
	self.raid:Edit("Lead", "Quiet", "air", "windfury")
	self.raid:Run(5)
	local sham, lead = self.raid.players.Sham.ns, self.raid.players.Lead
	lu.assertFalse(sham.Whispers.IsAvailable())
	lu.assertEquals(self:Send("Sham"), {})
	sham.Transport.Send("forged", function()
		return { "1W:Quiet Six" }
	end)
	self.raid:Run(5)
	lu.assertEquals(lead.env.TotemMootCharDB.group.told, {}, "and can't stop others from doing it")
	lu.assertNil(self:Problem("Lead"))
end

function TestWhispers:testTheMessageToTheGroup()
	local codec = self.raid.players.Lead.ns.Codec
	lu.assertEquals(codec.EncodeWhispered({ "Mira Vale", "Bran Holt" }), { "1W:Mira Vale,Bran Holt" })
	lu.assertEquals(
		codec.Decode("1W:Mira Vale,Bran Holt"),
		{ kind = "whispered", names = { "Mira Vale", "Bran Holt" } }
	)
end

-------------------------------------------------------------------------------
-- The button
-------------------------------------------------------------------------------

local function Open(rank, class)
	local c, ns = shaman.Start(function(c)
		c.group = {
			{ first = "Thrainn", surname = "Mysticae", class = "SHAMAN", rank = rank },
			{ first = "Mira", surname = "Vale", class = class or "SHAMAN" },
		}
		c.me, c.inGroup = c.group[1], true
	end)
	ns.Window.Open("board")
	c.now = c.now + 20 -- Mira's client has had time to answer
	ns.Group.NotifyChanged()
	return c, ns, TotemMootFrame.tabs[1].panel.whisper
end

local function Tooltip(button)
	local lines = {}
	GameTooltip.SetText = function(_, text)
		lines[#lines + 1] = text
	end
	GameTooltip.AddLine = GameTooltip.SetText
	button.scripts.OnEnter(button)
	return lines
end

function TestWhispers:testTheButtonIsShownOnlyWhenItIsNeeded()
	local _, ns, button = Open(2)
	lu.assertTrue(button:IsVisible())
	lu.assertFalse(button.enabled)
	lu.assertEquals(Tooltip(button), { "Whisper Totems", ns.L.WHISPER_nothing })
	SlashCmdList.TOTEMMOOT("test")
	lu.assertFalse(button:IsVisible(), "nothing is sent from the example raid")
	ns.Whispers.Send()

	local _, _, withoutRank = Open(0)
	lu.assertFalse(withoutRank:IsVisible())
	local _, _, withoutShaman = Open(2, "MAGE")
	lu.assertFalse(withoutShaman:IsVisible())
end

function TestWhispers:testTheButton()
	local c, ns, button = Open(2)
	ns.Group.Edit("Mira Vale", "air", "windfury")
	lu.assertTrue(button.enabled)
	lu.assertEquals(Tooltip(button), { "Whisper Totems", ns.L.WHISPER_TIP, "Mira: Windfury" })

	c.inCombat = true
	c:Fire("PLAYER_REGEN_DISABLED")
	c:RunTimers()
	lu.assertFalse(button.enabled)
	c.inCombat = false
	c:Fire("PLAYER_REGEN_ENABLED")
	c:RunTimers()
	lu.assertTrue(button.enabled)

	button.scripts.OnClick(button)
	lu.assertEquals(c.whispers, { { "Mira Vale", "[Totem Moot] Your totems: Windfury" } })
	lu.assertFalse(button.enabled)
	lu.assertEquals(Tooltip(button), { "Whisper Totems", "You can whisper again in 60 sec." })
	ns.Group.Edit("Mira Vale", "air", "grounding")
	lu.assertFalse(button.enabled)
	c.now = c.now + 60
	c:RunTimers()
	lu.assertTrue(button.enabled, "without another change to the board")

	TotemMootFrame:Hide()
	for _, frame in ipairs(c.frames) do
		lu.assertNil(frame.events.PLAYER_REGEN_DISABLED, "it listens only while it is visible")
	end
end

function TestWhispers:testEveryReasonHasText()
	local ns = self.raid.players.Lead.ns
	for _, problem in ipairs({ "combat", "blocked", "wait", "told", "nothing" }) do
		lu.assertNotEquals(ns.L["WHISPER_" .. problem], "WHISPER_" .. problem)
	end
end
