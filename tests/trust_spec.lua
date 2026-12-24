--- Tests whose assignments a shaman follows, and what the others see of it.

local lu = require("luaunit")
local Raid = require("raid")

TestTrust = {}

local SETTLE = 40 -- seconds; longer than any delay in Sync/Group.lua

function TestTrust:setUp()
	self.raid = Raid.New({
		{ first = "Lead", surname = "One", class = "WARRIOR", rank = 2 },
		{ first = "Assist", surname = "Two", rank = 1, group = 2 },
		{ first = "Sham", surname = "Three" },
	})
	self.raid:Run(SETTLE)
	self.sham = self.raid.players.Sham
	self.sham.ns.Loadout.SetPick("air", "grounding")
end

function TestTrust:Used(element)
	return (self.sham.ns.Loadout.Current(element or "air"))
end

function TestTrust:Set(option, value)
	self.sham.ns.Options.Set(option, value)
	self.raid:Run(5)
end

--- Ticks only the values given.
function TestTrust:Follow(option, ...)
	local ticked = {}
	for _, value in ipairs(self.sham.ns.Options.CHECKLISTS[option]) do
		ticked[value] = false
	end
	for _, value in ipairs({ ... }) do
		ticked[value] = true
	end
	self:Set(option, ticked)
end

--- What the leader's board shows for the shaman, as seen by the editor.
function TestTrust:SeenByLead(editor)
	return (self.raid.players.Lead.ns.Group.IgnoresAssignments("Sham Three", editor))
end

--- Changes who a player's friends are, as the client reports it.
function TestTrust:SetFriends(first, ...)
	local client = self.raid.players[first].client
	client.friends = { ... }
	client:Fire("FRIENDLIST_UPDATE")
end

function TestTrust:testTheLeaderAndAssistantsAreFollowedByDefault()
	self.raid:Edit("Lead", "Sham", "air", "windfury")
	self.raid:Run(5)
	lu.assertEquals(self:Used(), "windfury")
	lu.assertFalse(self:SeenByLead())
end

function TestTrust:testOnlyGuildMembersAndFriendsInARaid()
	self.raid:Edit("Lead", "Sham", "air", "windfury")
	self.raid:Edit("Assist", "Sham", "earth", "tremor")
	self.raid:Run(5)
	self:SetFriends("Sham", "Assist Two")
	self:Follow("followInRaid", "guild", "friends")
	lu.assertEquals(self:Used("air"), "grounding", "the leader is a stranger")
	lu.assertEquals(self:Used("earth"), "tremor", "the assistant is a friend")
	lu.assertTrue(self:SeenByLead("Lead One"))
	lu.assertFalse(self:SeenByLead("Assist Two"))
	lu.assertFalse((self.raid.players.Assist.ns.Group.IgnoresAssignments("Sham Three")))

	self.raid:Edit("Sham", "Sham", "air", "graceofair")
	lu.assertEquals(self:Used("air"), "graceofair", "their own changes always count")
	self:Follow("followInRaid", "leader", "assistants")
	lu.assertFalse(self:SeenByLead("Lead One"))
end

function TestTrust:testOnlyTheLeader()
	self:Follow("followInRaid", "leader")
	self.raid:Edit("Lead", "Sham", "air", "windfury")
	self.raid:Edit("Assist", "Sham", "earth", "tremor")
	self.raid:Run(5)
	lu.assertEquals(self:Used("air"), "windfury")
	lu.assertNil(self:Used("earth"))
	lu.assertFalse(self:SeenByLead("Lead One"))
	lu.assertTrue(self:SeenByLead("Assist Two"))

	self.raid:Member("Lead").rank = 0
	self.raid:SetRank("Assist", 2)
	self.raid:Run(5)
	lu.assertEquals(self:Used("air"), "windfury", "the previous leader's assignments stay")
	lu.assertEquals(self:Used("earth"), "tremor", "and the new leader's count")
end

function TestTrust:testNobody()
	self:Follow("followInRaid")
	self.raid:Edit("Lead", "Sham", "air", "windfury")
	self.raid:Edit("Sham", "Sham", "earth", "strength")
	self.raid:Run(5)
	lu.assertEquals(self:Used("air"), "grounding")
	lu.assertEquals(self:Used("earth"), "strength", "their own always count")
end

--- Someone who left can still have assigned a slot, and the board shows that it isn't used.
function TestTrust:testARefusedEditorWhoLeftIsStillShown()
	self:Follow("followInRaid", "guild")
	self.raid:Edit("Assist", "Sham", "air", "windfury")
	self.raid:Run(5)
	self.raid:SetRank("Assist", 0)
	self.raid:Run(5)
	lu.assertTrue(self:SeenByLead("Assist Two"))
end

function TestTrust:testTheDungeonOptionDoesNotAffectRaids()
	self.raid:Edit("Lead", "Sham", "air", "windfury")
	self:Follow("followInGroup", "guild", "friends")
	lu.assertEquals(self:Used(), "windfury")
	self.sham.client.inRaid = false
	self.sham.client:Fire("GROUP_ROSTER_UPDATE")
	self.raid:Run(1)
	lu.assertEquals(self:Used(), "grounding")
end

function TestTrust:testBattleNetFriendsAndGuildMembersCount()
	self:Follow("followInRaid", "guild", "friends")
	self.raid:Edit("Lead", "Sham", "air", "windfury")
	self.raid:Run(5)
	lu.assertEquals(self:Used(), "grounding")
	self.sham.client.accountFriend = "Lead One"
	self.sham.client:Fire("BN_FRIEND_LIST_SIZE_CHANGED")
	lu.assertEquals(self:Used(), "windfury")

	self.sham.client.accountFriend = nil
	self.sham.client:Fire("BN_FRIEND_LIST_SIZE_CHANGED")
	self.raid:Member("Assist").guild = true
	self.raid:RosterChanged()
	self.raid:Edit("Assist", "Sham", "air", "windfury")
	self.raid:Edit("Assist", "Sham", "earth", "tremor")
	self.raid:Run(5)
	lu.assertEquals(self:Used("earth"), "tremor")
end

--- The friends list can load after the player joined the group.
function TestTrust:testMacrosUpdateWhenAFriendIsRecognized()
	self.sham.ns.Loadout.SetManaged("air", true)
	self:Follow("followInRaid", "guild", "friends")
	self.raid:Edit("Lead", "Sham", "air", "windfury")
	self.raid:Run(5)
	lu.assertStrContains(self.sham.client.macros[1].body, "Grounding")
	self:SetFriends("Sham", "Lead One")
	self.raid:Run(5)
	lu.assertStrContains(self.sham.client.macros[1].body, "Windfury")
	lu.assertFalse(self:SeenByLead())
end

function TestTrust:testAFriendIsRememberedAfterLeavingUntilTheGroupEnds()
	self:SetFriends("Sham", "Lead One")
	self:Follow("followInRaid", "guild", "friends")
	self.raid:Edit("Lead", "Sham", "air", "windfury")
	self.raid:Run(5)
	self.raid:Leave("Lead")
	self.raid:Run(5)
	self.raid:Reload("Sham")
	self.sham = self.raid.players.Sham
	self:Follow("followInRaid", "guild", "friends")
	self.raid:Run(5)
	lu.assertEquals(self:Used(), "windfury")
	self.raid:Leave("Sham")
	self.raid:Run(5)
	lu.assertEquals(self.sham.ns.Settings.character.group.editors, {})
end

function TestTrust:testQueuedGroupsAreIgnoredUnlessTurnedOff()
	self.raid:Edit("Lead", "Sham", "air", "windfury")
	self.raid:Run(5)
	local chat = #self.sham.client.chat
	for _, player in pairs(self.raid.players) do
		player.client.queued = true
	end
	self.raid:RosterChanged()
	self.raid:Run(5)
	lu.assertEquals(self:Used(), "grounding")
	lu.assertTrue(self:SeenByLead())
	self.raid:Edit("Lead", "Sham", "air", "graceofair")
	self.raid:Run(5)
	lu.assertEquals(#self.sham.client.chat, chat, "and not announced")

	self:Set("ignoreQueued", false)
	lu.assertEquals(self:Used(), "graceofair")
	lu.assertFalse(self:SeenByLead())
end

function TestTrust:testTheReasonIsGiven()
	local group = self.sham.ns.Group
	self:Follow("followInRaid", "guild", "friends")
	lu.assertEquals({ group.IgnoresAssignments("Sham Three", "Lead One") }, { true, "refused" })
	self:Follow("followInRaid")
	lu.assertEquals({ group.IgnoresAssignments("Sham Three", "Lead One") }, { true, "off" })
	for _, reason in ipairs({ "off", "queued", "refused" }) do
		lu.assertNotEquals(self.sham.ns.L["IGNORING_" .. reason], "IGNORING_" .. reason)
	end
end

-------------------------------------------------------------------------------
-- Guild members and friends without a rank
-------------------------------------------------------------------------------

--- Adds a warrior without a rank.
function TestTrust:JoinPal()
	self.raid:Join({ first = "Pal", surname = "Four", class = "WARRIOR" })
	self.raid:Run(SETTLE)
	return self.raid.players.Pal
end

function TestTrust:Choices(first)
	local plan = self.raid.players[first].ns.Group.Shown().plan
	local choices = {}
	for _, element in ipairs({ "air", "earth", "water", "fire" }) do
		choices[#choices + 1] = plan:Choice("Sham Three", element)
	end
	return table.concat(choices, " ")
end

function TestTrust:testAGuildMemberCanAssignWithoutARank()
	self.raid:Member("Sham").guild = true
	local pal = self:JoinPal()
	self.raid:Member("Pal").guild = true
	self.raid:RosterChanged()
	self.raid:Run(1)
	lu.assertFalse(pal.ns.Group.CanEdit("Sham Three"), "not allowed by default")
	lu.assertFalse(self.raid:Edit("Pal", "Sham", "air", "windfury"))

	self.sham.ns.Loadout.SetManaged("air", true)
	self:Follow("followInRaid", "guild")
	lu.assertTrue(pal.ns.Group.CanEdit("Sham Three"))
	lu.assertFalse(pal.ns.Group.CanEdit("Assist Two"), "Assist Two hasn't allowed it")
	local sent = self.raid.sent
	lu.assertTrue(pal.ns.Group.EditAll({
		{ name = "Sham Three", element = "air", key = "windfury" },
		{ name = "Sham Three", element = "earth", key = "tremor" },
		{ name = "Assist Two", element = "air", key = "windfury" },
	}))
	self.raid:Run(5)
	lu.assertEquals(self.raid.sent - sent, 2, "one message to ask and one with the new row")
	for _, first in ipairs({ "Lead", "Assist", "Sham", "Pal" }) do
		lu.assertEquals(self:Choices(first), "windfury tremor none none", first)
		lu.assertEquals(self.raid.players[first].ns.Group.Shown().plan:Cell("Sham Three", "air").by, "Pal Four")
		lu.assertNil(self.raid.players[first].ns.Group.Shown().plan.rows["Assist Two"])
	end
	lu.assertStrContains(self.sham.client.macros[1].body, "Windfury")
	lu.assertEquals(#self.sham.client.chat, 1)
	lu.assertStrContains(self.sham.client.chat[1], "Pal Four")
	lu.assertNil(pal.ns.Group.Unanswered())

	lu.assertTrue(self.raid:Edit("Pal", "Sham", "air", nil))
	lu.assertTrue(self.raid:Edit("Pal", "Sham", "earth", ""))
	self.raid:Run(5)
	lu.assertEquals(self:Choices("Lead"), "none  none none", "slots can be cleared and set to Own Choice")
	lu.assertFalse(self.raid:Edit("Pal", "Sham", "earth", ""), "nothing to change")

	self:Follow("followInRaid", "leader")
	lu.assertFalse(pal.ns.Group.CanEdit("Sham Three"))
end

function TestTrust:testAFriendCanAssignInAGroupThatIsNotARaid()
	local pal = self:JoinPal()
	self:SetFriends("Sham", "Pal Four")
	self:SetFriends("Pal", "Sham Three")
	self:Follow("followInRaid", "friends")
	self:Follow("followInGroup", "leader")
	lu.assertTrue(pal.ns.Group.CanEdit("Sham Three"))
	for _, player in pairs(self.raid.players) do
		player.client.inRaid = false
		player.client:Fire("GROUP_ROSTER_UPDATE")
	end
	self.raid:Run(5)
	lu.assertFalse(pal.ns.Group.CanEdit("Sham Three"), "each kind of group has its own setting")
	self:Follow("followInGroup", "friends")
	lu.assertTrue(self.raid:Edit("Pal", "Sham", "air", "windfury"))
	self.raid:Run(5)
	lu.assertEquals(self:Used(), "windfury")
end

--- Someone can have the shaman on their friends list without being on the shaman's.
function TestTrust:testOnlyTheShamansOwnFriendsListCounts()
	local pal = self:JoinPal()
	self:SetFriends("Pal", "Sham Three")
	self:Follow("followInRaid", "guild", "friends")
	lu.assertTrue(self.raid:Edit("Pal", "Sham", "air", "windfury"))
	lu.assertNil(pal.ns.Group.Unanswered())
	self.raid:Run(10)
	lu.assertEquals(self:Choices("Sham"), "none none none none")
	lu.assertEquals(self:Choices("Pal"), "none none none none")
	lu.assertEquals(pal.ns.Group.Unanswered(), "Sham Three")

	self:SetFriends("Sham", "Pal Four")
	self.raid:Edit("Pal", "Sham", "air", "windfury")
	lu.assertNil(pal.ns.Group.Unanswered())
	self.raid:Run(10)
	lu.assertEquals(self:Choices("Lead"), "windfury none none none")
	lu.assertNil(pal.ns.Group.Unanswered())
end

-------------------------------------------------------------------------------
-- Assignments by someone the shaman doesn't follow
-------------------------------------------------------------------------------

--- Only the leader and assistants can still ask for a totem.
function TestTrust:testWhoCanAssignAShamanWhoDoesNotFollowThem()
	local pal = self:JoinPal()
	self:Follow("followInRaid")
	for _, first in ipairs({ "Lead", "Assist" }) do
		lu.assertTrue(self.raid.players[first].ns.Group.CanEdit("Sham Three"), first)
	end
	lu.assertFalse(pal.ns.Group.CanEdit("Sham Three"))
	lu.assertFalse(self.raid:Edit("Pal", "Sham", "air", "windfury"))
	lu.assertTrue(self.raid:Edit("Lead", "Sham", "air", "windfury"))
	self.raid:Run(5)
	for _, first in ipairs({ "Lead", "Assist", "Sham", "Pal" }) do
		lu.assertEquals(self:Choices(first), "windfury none none none", first)
	end
	lu.assertTrue(self:SeenByLead("Lead One"))
	lu.assertEquals(self:Used(), "grounding")
	lu.assertEquals(self.sham.client.chat, {})
end

function TestTrust:testTheyDoNotChangeWhatTheMacrosUse()
	self:Follow("followInRaid", "assistants")
	self.sham.ns.Loadout.SetManaged("air", true)
	self.raid:Edit("Assist", "Sham", "air", "windfury")
	self.raid:Edit("Sham", "Sham", "earth", "tremor")
	self.raid:Run(5)
	local chat = #self.sham.client.chat
	self.raid:Edit("Lead", "Sham", "air", "graceofair")
	self.raid:Edit("Lead", "Sham", "earth", "strength")
	self.raid:Run(5)
	lu.assertEquals(self:Choices("Sham"), "graceofair strength none none", "the board shows what the leader wants")
	lu.assertEquals({ self.sham.ns.Loadout.Current("air") }, { "windfury", "Assist Two" })
	lu.assertEquals({ self.sham.ns.Loadout.Current("earth") }, { "tremor", "Sham Three" })
	lu.assertStrContains(self.sham.client.macros[1].body, "Windfury")
	self.raid:Edit("Lead", "Sham", "air", nil)
	self.raid:Run(5)
	lu.assertEquals(self:Used(), "windfury", "clearing the slot doesn't change it either")
	lu.assertEquals(#self.sham.client.chat, chat)

	self.raid:Reload("Sham")
	self.raid:Run(SETTLE)
	self.sham = self.raid.players.Sham
	lu.assertEquals(self:Used("air"), "windfury", "kept after a reload")
	lu.assertEquals(self:Used("earth"), "tremor")

	self.raid:Edit("Assist", "Sham", "air", "grounding")
	self.raid:Run(5)
	self.raid:Edit("Lead", "Sham", "air", "graceofair")
	self.raid:Run(5)
	lu.assertEquals(self:Used("air"), "grounding", "the assistant's latest one")
	self:Follow("followInRaid", "leader", "assistants")
	lu.assertEquals(self:Used("air"), "graceofair")
	lu.assertEquals(self:Used("earth"), "strength")

	self.raid:Leave("Sham")
	self.raid:Run(5)
	lu.assertEquals(self.sham.ns.Settings.character.group.replaced, {})
	lu.assertEquals(self:Used("air"), "grounding", "the preference")
	lu.assertNil(self:Used("earth"))
end

--- An assignment that was replaced by someone the shaman followed at the time doesn't come back.
function TestTrust:testOldAssignmentsDoNotComeBack()
	self.raid:Edit("Assist", "Sham", "air", "windfury")
	self.raid:Run(5)
	self.raid:Edit("Lead", "Sham", "air", "graceofair")
	self.raid:Run(5)
	self:Follow("followInRaid", "assistants")
	lu.assertEquals(self:Used(), "grounding")
end

function TestTrust:testChangesDuringAPause()
	self:Follow("followInRaid", "leader")
	self.raid:Edit("Sham", "Sham", "air", "windwall")
	self.raid:Run(5)
	self.sham.ns.Trust.SetPaused(true)
	self.raid:Edit("Lead", "Sham", "air", "windfury")
	self.raid:Run(5)
	lu.assertEquals(self:Used(), "windwall", "their own change on the board still counts")
	self.raid:Edit("Assist", "Sham", "air", "graceofair")
	self.raid:Run(5)
	lu.assertEquals(self:Used(), "windwall")
	self.sham.ns.Trust.SetPaused(false)
	lu.assertEquals(self:Used(), "windfury", "the leader is followed, the assistant isn't")
end

--- Choosing the totem that is already in the slot accepts it.
function TestTrust:testAcceptingWhatSomeoneAskedFor()
	self:Follow("followInRaid", "assistants")
	self.raid:Edit("Lead", "Sham", "air", "windfury")
	self.raid:Run(5)
	lu.assertEquals(self:Used(), "grounding")
	lu.assertFalse(self.raid:Edit("Lead", "Sham", "air", "windfury"), "the leader can't insist")
	lu.assertTrue(self.raid:Edit("Sham", "Sham", "air", "windfury"))
	self.raid:Run(5)
	lu.assertEquals({ self.sham.ns.Loadout.Current("air") }, { "windfury", "Sham Three" })
	lu.assertFalse(self:SeenByLead("Sham Three"))
	lu.assertFalse(self.raid:Edit("Sham", "Sham", "air", "windfury"), "nothing left to change")

	self.raid:Edit("Lead", "Sham", "earth", "tremor")
	self.raid:Run(5)
	lu.assertTrue(self.raid:Edit("Assist", "Sham", "earth", "tremor"), "someone they follow confirms it")
	self.raid:Run(5)
	lu.assertEquals({ self.sham.ns.Loadout.Current("earth") }, { "tremor", "Assist Two" })
	lu.assertStrContains(self.sham.client.chat[#self.sham.client.chat], "Assist Two")

	local pal = self:JoinPal()
	self:Follow("followInRaid", "trusted")
	self:List("players", "Pal Four", true)
	self.raid:Edit("Lead", "Sham", "water", "manaspring")
	self.raid:Run(5)
	lu.assertTrue(self.raid:Edit("Pal", "Sham", "water", "manaspring"))
	self.raid:Run(5)
	lu.assertEquals({ self.sham.ns.Loadout.Current("water") }, { "manaspring", "Pal Four" })
	lu.assertNil(pal.ns.Group.Unanswered())
end

-------------------------------------------------------------------------------
-- The trusted list
-------------------------------------------------------------------------------

function TestTrust:List(list, name, isListed)
	self.sham.ns.Trust.SetListed(list, name, isListed)
	self.raid:Run(5)
end

function TestTrust:testATrustedPlayerCanAssign()
	local pal = self:JoinPal()
	lu.assertFalse(pal.ns.Group.CanEdit("Sham Three"))
	self:List("players", "pal four", true)
	lu.assertTrue(pal.ns.Group.CanEdit("Sham Three"))
	lu.assertTrue(self.raid:Edit("Pal", "Sham", "air", "windfury"))
	self.raid:Run(5)
	for _, first in ipairs({ "Lead", "Assist", "Sham", "Pal" }) do
		lu.assertEquals(self:Choices(first), "windfury none none none", first)
	end
	lu.assertEquals(self:Used(), "windfury")

	self:List("players", "Pal Four", false)
	lu.assertFalse(pal.ns.Group.CanEdit("Sham Three"))
	lu.assertEquals(self:Used(), "grounding", "and what they assigned is no longer used")

	self:List("players", "Pal Four", true)
	self:Follow("followInRaid", "leader", "assistants")
	lu.assertFalse(pal.ns.Group.CanEdit("Sham Three"), "Trusted isn't ticked")
end

--- The game only tells the guild of players who are nearby.
function TestTrust:testATrustedGuildCanAssignOnceTheShamanHasSeenIt()
	local raid = self.raid
	raid:Join({ first = "Pal", surname = "Four", class = "WARRIOR", guildName = "Iron Tide", far = true })
	raid:Run(SETTLE)
	local pal = raid.players.Pal
	self:List("guilds", "iron tide", true)
	lu.assertTrue(pal.ns.Group.CanEdit("Sham Three"), "Pal knows their own guild")
	raid:Edit("Pal", "Sham", "air", "windfury")
	raid:Run(10)
	lu.assertEquals(self:Choices("Lead"), "none none none none", "it isn't enough for Pal to say so")
	lu.assertEquals(pal.ns.Group.Unanswered(), "Sham Three")

	raid:Member("Pal").far = false
	raid:RosterChanged()
	raid:Run(12)
	raid:Member("Pal").far = true
	raid:RosterChanged()
	raid:Run(12)
	raid:Edit("Pal", "Sham", "air", "windfury")
	raid:Run(5)
	lu.assertEquals(self:Choices("Lead"), "windfury none none none", "remembered after they walked away")
	lu.assertEquals(self:Used(), "windfury")

	raid:Reload("Sham")
	raid:Run(SETTLE)
	self.sham = raid.players.Sham
	self.sham.ns.Trust.SetListed("guilds", "Iron Tide", true) -- the test doesn't save account settings
	lu.assertEquals(self:Used(), "windfury", "and after a reload")
	raid:Leave("Sham")
	raid:Run(5)
	lu.assertEquals(self.sham.ns.Settings.character.group.guilds, {})
end

--- A leader whose guild becomes known after they made an assignment.
function TestTrust:testMacrosUpdateWhenATrustedGuildIsRecognized()
	self.sham.ns.Loadout.SetManaged("air", true)
	self:Follow("followInRaid", "trusted")
	self:List("guilds", "Iron Tide", true)
	self.raid:Edit("Lead", "Sham", "air", "windfury")
	self.raid:Run(15)
	lu.assertStrContains(self.sham.client.macros[1].body, "Grounding")
	lu.assertTrue(self:SeenByLead("Lead One"))
	for _, player in pairs(self.raid.players) do
		player.client.group[1].guildName = "Iron Tide" -- without an event
	end
	self.raid:Run(15)
	lu.assertStrContains(self.sham.client.macros[1].body, "Windfury")
	lu.assertFalse(self:SeenByLead("Lead One"))
end

-------------------------------------------------------------------------------
-- Pausing
-------------------------------------------------------------------------------

function TestTrust:testPausingUsesTheShamansOwnTotems()
	local pal = self:JoinPal()
	self:List("players", "Pal Four", true)
	self.sham.ns.Loadout.SetManaged("air", true)
	self.raid:Edit("Lead", "Sham", "air", "windfury")
	self.raid:Run(5)
	lu.assertStrContains(self.sham.client.macros[1].body, "Windfury")

	self.sham.ns.Trust.SetPaused(true)
	lu.assertStrContains(self.sham.client.macros[1].body, "Grounding")
	lu.assertEquals({ self.sham.ns.Group.IgnoresAssignments("Sham Three", "Lead One") }, { true, "paused" })
	self.raid:Run(5)
	lu.assertTrue(self:SeenByLead(), "the others can see it")
	lu.assertFalse(pal.ns.Group.CanEdit("Sham Three"))
	local chat = #self.sham.client.chat
	lu.assertTrue(self.raid:Edit("Lead", "Sham", "air", "graceofair"), "the leader can still plan")
	self.raid:Run(5)
	lu.assertEquals(#self.sham.client.chat, chat, "without disturbing the shaman")

	self.raid:Reload("Sham")
	self.raid:Run(SETTLE)
	self.sham = self.raid.players.Sham
	lu.assertTrue(self.sham.ns.Trust.IsPaused())
	self.sham.ns.Trust.SetPaused(false)
	lu.assertEquals(self:Used(), "graceofair", "resuming catches up")
	self.raid:Run(5)
	lu.assertFalse(self:SeenByLead())
end

--- Messages a modified client could send.
function TestTrust:testProposalsFromAnyoneElseAreIgnored()
	self:JoinPal()
	local function Send(text, sender)
		for _, player in pairs(self.raid.players) do
			player.client:Fire("CHAT_MSG_ADDON", "TotemMoot", text, "RAID", sender)
		end
		self.raid:Run(5)
		for first in pairs(self.raid.players) do
			lu.assertEquals(self:Choices(first), "none none none none", first)
		end
	end
	Send("1P:Sham Three:a,8512", "Pal Four")
	self:Follow("followInRaid", "leader", "assistants", "guild", "friends", "trusted")
	self.sham.ns.Trust.SetListed("guilds", "Iron Tide", true)
	Send("1P:Sham Three:a,8512", "Pal Four") -- a stranger, although All is ticked
	Send("1P:Sham Three:a,8512", "Someone Else") -- not in the raid

	self:SetFriends("Sham", "Pal Four")
	Send("1T:p=Pal Four", "Pal Four") -- a list only concerns whoever sends it
	Send("1P:Assist Two:a,8512", "Pal Four") -- for a shaman who hasn't allowed it
	Send("1R:Sham Three:a,8512,5,Pal Four", "Pal Four") -- a row may only come from the shaman
	Send("1P:Sham Three:a,8075", "Pal Four") -- an earth totem

	for _, player in pairs(self.raid.players) do
		player.client.queued = true
	end
	self.raid:RosterChanged()
	self.raid:Run(5)
	Send("1P:Sham Three:a,8512", "Pal Four") -- in a battleground
end

function TestTrust:testAFriendCannotChangeAnOfflineShaman()
	local pal = self:JoinPal()
	self:SetFriends("Sham", "Pal Four")
	self:SetFriends("Pal", "Sham Three")
	self:Follow("followInRaid", "friends")
	lu.assertTrue(pal.ns.Group.CanEdit("Sham Three"))
	self.raid:Disconnect("Sham")
	self.raid:Run(1)
	lu.assertFalse(pal.ns.Group.CanEdit("Sham Three"), "nobody could make the change")
	lu.assertTrue(self.raid.players.Lead.ns.Group.CanEdit("Sham Three"))
end

--- The proposal waits in the queue while the game blocks messages, and isn't reported as refused.
function TestTrust:testAProposalWaitsWhileMessagesAreBlocked()
	local pal = self:JoinPal()
	self:SetFriends("Sham", "Pal Four")
	self:SetFriends("Pal", "Sham Three")
	self:Follow("followInRaid", "friends")
	self.raid:SetLocked("Pal", true)
	self.raid:Edit("Pal", "Sham", "air", "windfury")
	self.raid:Run(20)
	self.raid:Edit("Pal", "Sham", "earth", "tremor")
	self.raid:Run(20)
	lu.assertNil(pal.ns.Group.Unanswered())
	lu.assertEquals(pal.ns.Transport.Problem(), "blocked")
	self.raid:SetLocked("Pal", false)
	self.raid:Run(10)
	lu.assertEquals(self:Choices("Lead"), "windfury tremor none none")
	lu.assertNil(pal.ns.Group.Unanswered())
end

--- Only the last of several quick changes to a slot counts.
function TestTrust:testChangingYourMindQuickly()
	local pal = self:JoinPal()
	self:SetFriends("Sham", "Pal Four")
	self:SetFriends("Pal", "Sham Three")
	self:Follow("followInRaid", "friends")
	self.raid:Edit("Pal", "Sham", "air", "windfury")
	self.raid:Edit("Pal", "Sham", "air", "graceofair")
	lu.assertTrue(self.raid:Edit("Pal", "Sham", "air", nil), "although the board still shows Not set")
	self.raid:Run(10)
	lu.assertEquals(self:Choices("Lead"), "none none none none")
	lu.assertEquals(self:Choices("Pal"), "none none none none")
	lu.assertNil(pal.ns.Group.Unanswered())
end

-------------------------------------------------------------------------------
-- Versions
-------------------------------------------------------------------------------

function TestTrust:testComparingVersions()
	local version = self.sham.ns.Version
	local inOrder = { "1.0.0-alpha2", "1.0.0-beta2", "1.0.0-beta10", "1.0.0-rc1", "1.0.0", "1.0.1", "1.10.0" }
	for index = 2, #inOrder do
		lu.assertTrue(version.IsNewer(inOrder[index], inOrder[index - 1]), inOrder[index])
		lu.assertFalse(version.IsNewer(inOrder[index - 1], inOrder[index]), inOrder[index])
	end
	lu.assertFalse(version.IsNewer("1.0.0", "1.0.0"))
	lu.assertFalse(version.IsNewer("1.0.0", version.DEVELOPMENT))
	lu.assertEquals(version.Clean("v1.0.0-rc1"), "1.0.0-rc1")
	for _, text in ipairs({ "dev 2026-12-22 10:00", "@project-version@", "|cffff00001.0.0", "" }) do
		lu.assertEquals(version.Clean(text), version.DEVELOPMENT)
	end
end

function TestTrust:testOlderAndNewerVersionsAreNoticed()
	self.raid:Join({ first = "Old", surname = "Four", version = "v1.2.2" })
	self.raid:Join({ first = "New", surname = "Five", version = "v1.3.0-beta1" })
	self.raid:Run(SETTLE)
	local lead = self.raid.players.Lead.ns
	lu.assertEquals(lead.Group.OtherVersion("Old Four"), "1.2.2")
	lu.assertNil(lead.Group.OtherVersion("New Five"))
	lu.assertNil(lead.Group.OtherVersion("Sham Three"))
	lu.assertEquals(lead.Version.Newest(), "1.3.0-beta1")
	lu.assertNil(self.raid.players.New.ns.Version.Newest())
	lu.assertEquals(self.raid.players.Lead.client.chat, {}, "shown in the window and not in chat")
end

--- 1.0.0-beta1 and beta2 send no version number.
function TestTrust:testAHelloWithoutAVersionIsOld()
	local lead = self.raid.players.Lead
	lead.client:Fire("CHAT_MSG_ADDON", "TotemMoot", "1H:8075,8512", "RAID", "Sham Three")
	lu.assertEquals(lead.ns.Group.OtherVersion("Sham Three"), "1.0.0-beta2")
end

function TestTrust:testAnUnreadableVersionIsNotMistakenForNoAddon()
	self.raid:Join({ first = "Future", surname = "Six", addon = false })
	self.raid:Run(SETTLE)
	local lead = self.raid.players.Lead
	lu.assertTrue(lead.ns.Group.LacksAddon("Future Six"))
	lead.client:Fire("CHAT_MSG_ADDON", "TotemMoot", "2H:something else", "RAID", "Future Six")
	lu.assertFalse(lead.ns.Group.LacksAddon("Future Six"))
	lu.assertEquals(lead.ns.Group.OtherVersion("Future Six"), lead.ns.Group.INCOMPATIBLE)
end

function TestTrust:testManyRefusedNamesStillFitInOneMessage()
	local codec = self.sham.ns.Codec
	local known, refused = {}, {}
	for key in pairs(self.sham.ns.Totems.byKey) do
		known[key] = true
	end
	for index = 1, 12 do
		refused[index] = ("Longfirstname Longsurname%s"):format(("x"):rep(index))
	end
	local function Encode(names)
		return codec.EncodeHello({
			known = known,
			follows = true,
			refused = names,
			version = "1.0.0-rc1",
			openTo = { guild = true, friends = true },
			locked = { air = "windfury", earth = "strength", water = "manaspring", fire = "searing" },
		})
	end
	local hello = Encode(refused)
	lu.assertTrue(#hello <= 255)
	lu.assertFalse(codec.Decode(hello).follows, "too many to list, so nobody")
	lu.assertEquals(codec.Decode(hello).version, "1.0.0-rc1")
	local short = codec.Decode(Encode({ "Ivan Vee", "Lead One" }))
	lu.assertEquals(short.refused, { ["Ivan Vee"] = true, ["Lead One"] = true })
	lu.assertEquals(short.known, known)
	lu.assertTrue(short.follows)
end

-------------------------------------------------------------------------------
-- Disconnecting
-------------------------------------------------------------------------------

function TestTrust:testADisconnectedShamanGetsTheCurrentPlanBack()
	local raid = self.raid
	raid:Edit("Lead", "Sham", "air", "windfury")
	raid:Run(5)
	local lead = raid.players.Lead.ns
	local function Coverage(key)
		local group = lead.Group.Shown()
		return lead.Coverage.Check({ key }, group.roster, group.plan, group.known).state
	end
	lu.assertEquals(Coverage("windfury"), "covered")

	raid:Disconnect("Sham")
	raid:Run(1)
	lu.assertEquals(Coverage("windfury"), "missing")
	lu.assertEquals(lead.Group.Shown().plan:Totem("Sham Three", "air"), "windfury", "the plan keeps their row")
	lu.assertTrue(raid:Edit("Lead", "Sham", "earth", "tremor"), "and it can still be changed")

	raid:Run(15 * 60) -- longer than a saved plan is kept
	raid:Reconnect("Sham")
	raid:Run(1)
	lu.assertFalse(lead.Group.LacksAddon("Sham Three"))
	lu.assertEquals(Coverage("windfury"), "covered")
	raid:Run(SETTLE)
	self.sham = raid.players.Sham
	lu.assertEquals(self:Used("air"), "windfury")
	lu.assertEquals(self:Used("earth"), "tremor")
end

function TestTrust:testARowSurvivesLeavingAndRejoining()
	local raid = self.raid
	raid:Edit("Lead", "Sham", "air", "windfury")
	raid:Run(5)
	local member = raid:Member("Sham")
	raid:Leave("Sham")
	raid:Run(60)
	table.insert(raid.members, member)
	raid:RosterChanged()
	raid:Run(SETTLE)
	lu.assertEquals(self:Used(), "windfury")
end
