--- Tests synchronization with several complete copies of the addon.

local lu = require("luaunit")
local Raid = require("raid")

TestGroup = {}

local SETTLE = 40 -- seconds; longer than any delay in Sync/Group.lua

local function NewRaid(seed)
	local raid = Raid.New({
		{ first = "Lead", surname = "One", class = "WARRIOR", rank = 2 },
		{ first = "Assist", surname = "Two", rank = 1, group = 2 },
		{ first = "Sham", surname = "Three" },
		{ first = "Other", surname = "Four", group = 2 },
		{ first = "Watcher", surname = "Five", class = "MAGE" },
		{ first = "Quiet", surname = "Six", addon = false },
	}, seed)
	raid:Run(SETTLE)
	return raid
end

local function AssertAgreement(raid, context)
	local expected, covers = raid:View("Lead"), raid:Covers("Lead")
	for first, player in pairs(raid.players) do
		if player.client.inGroup then
			lu.assertEquals(raid:View(first), expected, first .. " disagrees " .. (context or ""))
			lu.assertEquals(raid:Covers(first), covers, first .. " disagrees about the marks " .. (context or ""))
		end
	end
end

--- Checks that everyone agrees with the leader about the rows they may send: assistants about all
-- rows and marks, and shamans about their own row.
local function AssertEditorsAgree(raid, leader, context)
	for first, player in pairs(raid.players) do
		local function canEdit(name)
			local roster = player.ns.Group.Live().roster
			return player.ns.Roster.CanEdit(roster, roster.me, name)
		end
		lu.assertEquals(raid:View(first, canEdit), raid:View(leader, canEdit), first .. " disagrees " .. context)
		if player.ns.Covers.CanSet(player.ns.Group.Live()) then
			lu.assertEquals(raid:Covers(first), raid:Covers(leader), first .. " disagrees about the marks " .. context)
		end
	end
end

function TestGroup:testAnEditReachesEveryoneWithItsAuthor()
	local raid = NewRaid()
	lu.assertTrue(raid:Edit("Lead", "Sham", "air", "windfury"))
	raid:Run(2)
	AssertAgreement(raid)
	lu.assertStrContains(raid:View("Watcher"), "Sham Three air windfury Lead One")
end

function TestGroup:testWhoMayEdit()
	local raid = NewRaid()
	lu.assertTrue(raid:Edit("Assist", "Sham", "air", "windfury"))
	lu.assertTrue(raid:Edit("Sham", "Sham", "earth", "strength"))
	lu.assertTrue(raid:Edit("Lead", "Quiet", "earth", "tremor"), "a shaman without the addon can be planned for")
	lu.assertFalse(raid:Edit("Sham", "Other", "air", "windfury"))
	lu.assertFalse(raid:Edit("Watcher", "Sham", "air", "grounding"))
	lu.assertFalse(raid:Edit("Lead", "Watcher", "air", "grounding"), "not a shaman")
end

--- A modified client can send anything, so each receiver has to check permissions itself.
function TestGroup:testAForgedRowIsIgnored()
	local raid = NewRaid()
	local forged = "1R:Sham Three:a,8512,1000100,Lead One"
	raid.players.Other.env.C_ChatInfo.SendAddonMessage("TotemMoot", forged, "RAID")
	raid:Run(SETTLE)
	lu.assertEquals(raid:View("Lead"), "")
	lu.assertEquals(raid:View("Sham"), "")
end

function TestGroup:testAChangeFromTheFutureIsIgnored()
	local raid = NewRaid()
	raid.players.Assist.env.C_ChatInfo.SendAddonMessage("TotemMoot", "1R:Sham Three:a,8512,9000000,Assist Two", "RAID")
	raid:Run(SETTLE)
	lu.assertEquals(raid:View("Lead"), "")
end

function TestGroup:testALateJoinerGetsThePlan()
	local raid = NewRaid()
	raid:Edit("Lead", "Sham", "air", "windfury")
	raid:Edit("Assist", "Other", "earth", "strength")
	raid:Run(5)
	raid:Join({ first = "Late", surname = "Seven" })
	raid:Run(SETTLE)
	AssertAgreement(raid)
	lu.assertStrContains(raid:View("Late"), "Sham Three air windfury Lead One")
end

function TestGroup:testShamansKeepTheirOwnRowAliveWithoutALeaderOrAssistant()
	local raid = Raid.New({
		{ first = "Lead", surname = "One", rank = 2, addon = false },
		{ first = "Sham", surname = "Three" },
	})
	raid:Run(SETTLE)
	raid:Edit("Sham", "Sham", "air", "windfury")
	raid:Join({ first = "Late", surname = "Seven" })
	raid:Run(SETTLE)
	lu.assertStrContains(raid:View("Late"), "Sham Three air windfury Sham Three")
end

function TestGroup:testReloadKeepsThePlan()
	local raid = NewRaid()
	raid:Edit("Lead", "Sham", "air", "windfury")
	raid:Run(5)
	raid:Reload("Lead")
	raid:Run(0.1)
	lu.assertStrContains(raid:View("Lead"), "windfury", nil, "available before anyone answers")
	raid:Run(SETTLE)
	AssertAgreement(raid)
end

function TestGroup:testAReloadDoesNotLoseAnUnsentEdit()
	local raid = NewRaid()
	raid:SetLocked("Lead", true)
	raid:Edit("Lead", "Sham", "air", "windfury")
	raid:Run(5)
	raid:Reload("Lead")
	raid:Run(SETTLE)
	AssertAgreement(raid)
	lu.assertStrContains(raid:View("Sham"), "windfury")
end

function TestGroup:testLeavingForgetsThePlan()
	local raid = NewRaid()
	raid:Edit("Lead", "Sham", "air", "windfury")
	raid:Run(5)
	raid:Leave("Sham")
	raid:Run(5)
	local sham = raid.players.Sham
	lu.assertNil(sham.ns.Group.MyAssignment("air"))
	lu.assertEquals(sham.env.TotemMootCharDB.group.rows, {})
end

function TestGroup:testBlockedChangesAreSentOnceAsTheyEndUp()
	local raid = NewRaid()
	raid:SetLocked("Lead", true)
	for _, key in ipairs({ "windfury", "grounding", "windwall", "graceofair" }) do
		raid:Edit("Lead", "Sham", "air", key)
	end
	raid:Run(30)
	lu.assertEquals(raid.players.Lead.ns.Transport.Problem(), "blocked")
	lu.assertEquals(raid:View("Sham"), "")

	local before = raid.sent
	raid:SetLocked("Lead", false)
	raid:Run(2)
	lu.assertEquals(raid.sent, before + 1)
	lu.assertStrContains(raid:View("Sham"), "graceofair")
	lu.assertNil(raid.players.Lead.ns.Transport.Problem())
end

function TestGroup:testANewAssistantsFirstEditIsNotLost()
	for seed = 1, 20 do
		local raid = NewRaid(seed)
		raid:SetRank("Other", 1)
		-- Edit as soon as the editor's own client knows, while other clients may not.
		local edited
		for _ = 1, 100 do
			edited = edited or raid:Edit("Other", "Sham", "air", "windfury")
			raid:Run(0.01)
		end
		lu.assertTrue(edited)
		raid:Run(SETTLE)
		AssertAgreement(raid, "with seed " .. seed)
		lu.assertStrContains(raid:View("Lead"), "windfury")
	end
end

--- Two members are promoted at once and both edit the same shaman. A slower client rejects both
-- rows. Each editor hears the other's row, and must not conclude from it that the row has
-- reached everyone.
function TestGroup:testEditsTurnedAwayBySlowerClientsAreRepeated()
	local raid = NewRaid()
	raid:Member("Other").rank, raid:Member("Sham").rank = 1, 1
	for _, first in ipairs({ "Lead", "Assist", "Sham", "Other" }) do
		raid:TellRoster(first)
	end
	raid:Run(0)
	lu.assertTrue(raid:Edit("Other", "Quiet", "air", "windfury"))
	raid:Run(1)
	lu.assertTrue(raid:Edit("Sham", "Quiet", "earth", "strength"))
	raid:Run(1)
	lu.assertStrContains(raid:View("Lead"), "strength")
	lu.assertEquals(raid:View("Watcher"), "")
	raid:TellRoster("Watcher")
	raid:Run(SETTLE)
	AssertAgreement(raid)
end

function TestGroup:testTheExampleRaidStaysSeparateFromARealGroup()
	local raid = NewRaid()
	raid:Edit("Sham", "Sham", "air", "windfury")
	raid:Run(SETTLE)
	local sham, before = raid.players.Sham, raid.sent
	sham.ns.Group.SetPreview(sham.ns.Preview.Create())
	lu.assertTrue(sham.ns.Group.Edit("Sham Three", "air", "grounding"))
	raid:Run(5)
	lu.assertEquals(raid.sent, before)
	lu.assertEquals(sham.env.TotemMootCharDB.group.agreed, {})
	lu.assertEquals(sham.ns.Group.MyAssignment("air"), "windfury")
	sham.ns.Group.SetPreview(nil)
	AssertAgreement(raid)
end

function TestGroup:testAnEditThatCanNoLongerBeSentIsUndone()
	local raid = NewRaid()
	raid:Edit("Lead", "Quiet", "air", "windfury")
	raid:Run(5)
	raid:SetLocked("Assist", true)
	raid:Edit("Assist", "Quiet", "air", "grounding")
	raid:Run(1)
	lu.assertStrContains(raid:View("Assist"), "grounding")
	raid:SetRank("Assist", 0)
	raid:Run(5)
	raid:SetLocked("Assist", false)
	raid:Run(1)
	AssertAgreement(raid)
	lu.assertStrContains(raid:View("Assist"), "windfury")
end

function TestGroup:testShowsWhoHasTheAddon()
	local raid = NewRaid()
	local group = raid.players.Lead.ns.Group
	lu.assertTrue(group.LacksAddon("Quiet Six"))
	lu.assertFalse(group.LacksAddon("Sham Three"))
	lu.assertTrue(group.Shown().known["Sham Three"].windfury)
	raid:Join({ first = "Late", surname = "Seven", addon = false })
	raid:Run(5)
	lu.assertFalse(group.LacksAddon("Late Seven"), "they haven't had time to answer")
end

--- Ticks only the values given, for raids.
local function Follow(ns, ...)
	local ticked = { leader = false, assistants = false, guild = false, friends = false }
	for _, value in ipairs({ ... }) do
		ticked[value] = true
	end
	ns.Options.Set("followInRaid", ticked)
end

function TestGroup:testNotFollowingIsShownToOthers()
	local raid = NewRaid()
	local lead, sham = raid.players.Lead.ns, raid.players.Sham.ns
	lu.assertFalse(lead.Group.IgnoresAssignments("Sham Three"))
	Follow(sham)
	lu.assertTrue(sham.Group.IgnoresAssignments("Sham Three"), "their own board knows at once")
	local before = raid.sent
	for _ = 1, 5 do
		sham.Group.CheckHello()
	end
	raid:Run(5)
	lu.assertEquals(raid.sent - before, 1)
	lu.assertTrue(lead.Group.IgnoresAssignments("Sham Three"))
	lu.assertTrue(lead.Group.Shown().known["Sham Three"].windfury, "still known to have the addon")
	lu.assertTrue(raid:Edit("Lead", "Sham", "air", "windfury"), "and can still be given totems")

	raid:Join({ first = "Late", surname = "Seven" })
	raid:Run(SETTLE)
	lu.assertTrue(raid.players.Late.ns.Group.IgnoresAssignments("Sham Three"))
	Follow(sham, "leader", "assistants")
	sham.Group.CheckHello()
	raid:Run(5)
	lu.assertFalse(lead.Group.IgnoresAssignments("Sham Three"))
end

--- 1.0.0-beta2 and earlier treat every number in a hello as a spell ID. They skip the ones they
-- don't know and ignore the rest.
function TestGroup:testHelloCanBeReadByOlderVersions()
	local ns = NewRaid().players.Lead.ns
	local codec = ns.Codec
	local isSpell = {}
	for _, totem in pairs(ns.Totems.byKey) do
		isSpell[totem.spell] = true
	end
	local hello = codec.EncodeHello({
		known = { windfury = true, strength = true },
		follows = false,
		refused = {},
		openTo = { guild = true, friends = true },
		locked = { water = "manaspring", air = "" },
		version = "1.0.0-rc1",
	})
	local spells = {} -- also has the locked totem, which that version takes for a learned one
	for number in hello:match("^1H:?(.*)$"):gmatch("%d+") do
		if isSpell[tonumber(number)] then
			spells[#spells + 1] = number
		end
	end
	lu.assertEquals(spells, { "8075", "8512", "5675" })
	lu.assertFalse(codec.Decode(hello).follows)
	lu.assertTrue(codec.Decode("1H:8075,8512").follows, "and theirs by us")
	lu.assertEquals(codec.EncodeRequest("1.0.0"):match("^(%d)(%u):?(.*)$"), "1")
end

--- The assistant misses a change while reloading, and only the leader can send it again. The leader
-- asks for the plan just before the assistant would.
function TestGroup:testTheLeadersRequestDoesNotReplaceAnAssistants()
	local raid = NewRaid()
	raid:Edit("Lead", "Quiet", "earth", "tremor")
	raid:Reload("Assist")
	raid:Run(1)
	raid.players.Assist.client:Fire("CHAT_MSG_ADDON", "TotemMoot", "1Q:v1.0.0", "RAID", "Lead One")
	raid:Run(SETTLE)
	AssertAgreement(raid)
	lu.assertStrContains(raid:View("Assist"), "Quiet Six earth tremor")
end

--- Other addons share the same bandwidth, so messages are sent at intervals.
function TestGroup:testMessagesAreSpacedOut()
	local raid = NewRaid()
	local lead = raid.players.Lead
	local times = {}
	local send = lead.env.C_ChatInfo.SendAddonMessage
	lead.env.C_ChatInfo.SendAddonMessage = function(...)
		times[#times + 1] = raid.clock
		return send(...)
	end
	local edits = {}
	for _, name in ipairs({ "Sham Three", "Other Four", "Assist Two", "Quiet Six" }) do
		edits[#edits + 1] = { name = name, element = "air", key = "windfury" }
	end
	local start = raid.clock
	lead.ns.Group.EditAll(edits)
	lu.assertEquals(times[1], start, "the first goes at once")
	raid:Run(5)
	lu.assertEquals(#times, 4)
	for index = 2, #times do
		lu.assertTrue(times[index] - times[index - 1] >= 0.5)
	end
	AssertAgreement(raid)
end

--- Joining a full raid must cause only a limited number of messages.
function TestGroup:testAJoinerCausesFewMessages()
	local members = { { first = "Lead", surname = "One", rank = 2 } }
	for index = 1, 9 do
		members[#members + 1] = { first = "Sham" .. index, surname = "Three", rank = index < 4 and 1 or 0 }
	end
	for index = 1, 25 do
		members[#members + 1] = { first = "Mage" .. index, surname = "Four", class = "MAGE" }
	end
	local raid = Raid.New(members)
	raid:Run(SETTLE)
	for index = 1, 9 do
		raid:Edit("Lead", "Sham" .. index, "air", "windfury")
	end
	raid:Run(SETTLE)

	local before = raid.sent
	raid:Join({ first = "Late", surname = "Seven" })
	raid:Run(SETTLE)
	-- One request, nine rows, a hello from each of the eleven shamans, and the new member's
	-- second hello.
	lu.assertTrue(raid.sent - before <= 24, "sent " .. raid.sent - before)
end

local CATCH_UP = 10 -- seconds; longer than a client needs to receive the plan after it starts

--- Puts everyone in the same guild and lets guild members change every shaman's totems.
local function OpenToGuild(raid)
	for _, member in ipairs(raid.members) do
		member.guild = true
	end
	for _, player in pairs(raid.players) do
		Follow(player.ns, "leader", "assistants", "guild")
	end
	raid:RosterChanged()
	raid:Run(SETTLE)
end

--- Makes random edits, rank changes, reloads and, if `canDisconnect` is true, disconnects. In
-- every other raid, members without a rank can also edit the shamans who have the addon. Those shamans
-- also lock and unlock slots. The leader and assistants also set marks (Sync/Covers.lua). If
-- `isPatient` is true, players who have just reloaded or come back aren't given the lead, and
-- don't change ranks as leader, until they have had time to receive the plan. Calls `check` for
-- each raid when all messages have been delivered.
local function RunRandomRaids(canDisconnect, isPatient, check)
	local names = { "Lead", "Assist", "Sham", "Other", "Watcher" }
	local totems = {
		earth = { "strength", "tremor", "stoneskin" },
		fire = { "searing", "magma" },
		water = { "manaspring", "healingstream" },
		air = { "windfury", "graceofair", "grounding" },
	}
	local elements = { "earth", "fire", "water", "air" }

	-- To run more seeds: SEEDS=1000-1999 lua tests/run_tests.lua -p Random
	local first, last = (os.getenv("SEEDS") or "1-60"):match("(%d+)-(%d+)")
	local edits, proposals, locks, marks = 0, 0, 0, 0
	for seed = tonumber(first), tonumber(last) do
		local raid = NewRaid(seed)
		if seed % 2 == 0 then
			OpenToGuild(raid)
		end
		local leader = "Lead"
		local startedAt = {}
		local function IsReady(name)
			return raid.players[name]
				and not (isPatient and startedAt[name] and raid.clock - startedAt[name] < CATCH_UP)
		end
		for _ = 1, 60 do
			local who = names[math.random(#names)]
			local action = math.random(canDisconnect and 22 or 20)
			if raid.players[who] and raid:Member(who).class == "SHAMAN" and math.random() < 0.15 then
				local element, ns = elements[math.random(4)], raid.players[who].ns
				ns.Loadout.SetPick(element, totems[element][math.random(#totems[element])])
				ns.Group.SetMyLock(element, math.random() < 0.6)
				locks = locks + 1
			end
			if raid.players[who] and raid:Member(who).rank > 0 and math.random() < 0.3 then
				local ns = raid.players[who].ns
				local key = ({ "fireresist", "frostresist" })[math.random(2)]
				ns.Covers.Set(
					ns.Encounters.byId[({ 3343, 1084 })[math.random(2)]],
					key,
					({ "Watcher Five" })[math.random(2)]
				)
				marks = marks + 1
			end
			if not raid.players[who] then
				if action > 14 then
					raid:Reconnect(who)
					startedAt[who] = raid.clock
				end
			elseif action <= 14 then
				local element = elements[math.random(4)]
				local choices = totems[element]
				local pick = math.random(#choices + 2) -- the last two values reset the slot or set Own Choice
				local target = ({ "Assist", "Sham", "Other", "Quiet" })[math.random(4)]
				if raid:Edit(who, target, element, pick == #choices + 2 and "" or choices[pick]) then
					edits = edits + 1
					if who ~= target and raid:Member(who).rank == 0 then
						proposals = proposals + 1
					end
				end
			elseif action <= 16 then
				raid:SetLocked(who, math.random() < 0.5)
			elseif action == 17 then
				raid:Reload(who)
				startedAt[who] = raid.clock
			elseif action == 18 and who ~= leader and IsReady(leader) then
				raid:SetRank(who, math.random(0, 1)) -- only a leader who is online can do this
			elseif action == 19 and who ~= leader and IsReady(who) then
				raid:Member(leader).rank = 0
				raid:SetRank(who, 2)
				leader = who
			elseif action >= 21 then
				raid:Disconnect(who)
			end
			raid:Run(math.random() * 2)
		end
		for _, name in ipairs(names) do
			if not raid.players[name] then
				raid:Reconnect(name)
			end
			raid:SetLocked(name, false)
		end
		raid:Run(SETTLE)
		check(raid, leader, "with seed " .. seed)
	end
	lu.assertTrue(edits > (last - first + 1) * 10, "the raids must be busy enough to prove something")
	lu.assertTrue(proposals > (last - first + 1) * 1.5, "and members without a rank must take part")
	lu.assertTrue(locks > (last - first + 1) * 3, "and slots must be locked")
	lu.assertTrue(marks > (last - first + 1) * 3, "and marks must be set")
end

function TestGroup:testRandomRaidsAlwaysEndInAgreement()
	RunRandomRaids(false, true, function(raid, _, context)
		AssertAgreement(raid, context)
	end)
end

--- An edit is lost if everyone who has it and may share it disconnects or loses their rank before
-- another of them has received it. Members who can't edit the row may then show another version of
-- it. The leader, the assistants and the shaman still agree.
function TestGroup:testRandomRaidsWithDisconnectsAgreeAboutTheRowsTheyEdit()
	RunRandomRaids(true, false, AssertEditorsAgree)
end

-------------------------------------------------------------------------------
-- How assignments affect the shaman who receives them
-------------------------------------------------------------------------------

function TestGroup:testAssignmentsReachOnlyWhatWasOptedInto()
	local raid = NewRaid()
	local sham = raid.players.Sham
	raid:Edit("Lead", "Sham", "air", "windfury")
	raid:Edit("Lead", "Sham", "earth", "strength")
	raid:Run(5)
	lu.assertEquals(sham.client.writes, 0, "nothing was opted into")

	sham.ns.MacroWriter.OptIn("air")
	sham.ns.Apply.Request()
	lu.assertStrContains(sham.client:Macro("Moot Air"), "Windfury")
	lu.assertNil(sham.client:Macro("Moot Earth"))

	raid:Edit("Lead", "Sham", "air", "grounding")
	raid:Run(2)
	lu.assertStrContains(sham.client:Macro("Moot Air"), "Grounding")
end

function TestGroup:testUnassignedAndNotFollowingBothUseTheShamansOwnPick()
	local raid = NewRaid()
	local sham = raid.players.Sham
	sham.ns.Loadout.SetPick("air", "grounding")
	sham.ns.MacroWriter.OptIn("air")
	raid:Edit("Lead", "Sham", "air", "windfury")
	raid:Run(2)
	lu.assertStrContains(sham.client:Macro("Moot Air"), "Windfury")

	raid:Edit("Lead", "Sham", "air", nil)
	raid:Run(2)
	lu.assertStrContains(sham.client:Macro("Moot Air"), "Grounding")

	Follow(sham.ns)
	raid:Edit("Lead", "Sham", "air", "windfury")
	raid:Run(2)
	lu.assertStrContains(sham.client:Macro("Moot Air"), "Grounding")
end

function TestGroup:testAssignmentsWaitForCombatAndEndWithTheGroup()
	local raid = NewRaid()
	local sham = raid.players.Sham
	sham.ns.Loadout.SetPick("air", "grounding")
	sham.ns.MacroWriter.OptIn("air")
	sham.ns.Apply.Request()
	sham.client:EnterCombat()
	raid:Edit("Lead", "Sham", "air", "windfury")
	raid:Run(2)
	lu.assertStrContains(sham.client:Macro("Moot Air"), "Grounding")
	sham.client:LeaveCombat()
	lu.assertStrContains(sham.client:Macro("Moot Air"), "Windfury")

	raid:Leave("Sham")
	raid:Run(2)
	lu.assertStrContains(sham.client:Macro("Moot Air"), "Grounding")
end

function TestGroup:testSeveralChangesMakeOneNotice()
	local raid = NewRaid()
	raid:Edit("Lead", "Sham", "air", "windfury")
	raid:Edit("Lead", "Sham", "earth", "strength")
	raid:Edit("Sham", "Sham", "water", "manaspring")
	raid:Run(5)
	local chat = raid.players.Sham.client.chat
	lu.assertEquals(#chat, 1)
	lu.assertStrContains(chat[1], "Lead One")
	lu.assertStrContains(chat[1], "Air: Windfury Totem, Earth: Strength of Earth Totem")
	lu.assertEquals(raid.players.Other.client.chat, {})
end

function TestGroup:testNoticesCanBeTurnedOff()
	local raid = NewRaid()
	local sham = raid.players.Sham
	sham.ns.Settings.account.options.announceChanges = false
	raid:Edit("Lead", "Sham", "air", "windfury")
	raid:Run(5)
	lu.assertEquals(sham.client.chat, {})
	lu.assertEquals(sham.ns.Group.MyAssignment("air"), "windfury")
end

function TestGroup:testSmallGroupAssistantsDoNotExist()
	local raid = NewRaid()
	local roster = raid.players.Lead.ns.Group.Shown().roster
	roster.inRaid = false
	local canEdit = raid.players.Lead.ns.Roster.CanEdit
	lu.assertFalse(canEdit(roster, "Assist Two", "Sham Three"))
	lu.assertTrue(canEdit(roster, "Lead One", "Sham Three"))
end

--- The game allows about one message per second after a burst of ten.
function TestGroup:testSeveralEditsSendEachRowOnce()
	local raid = NewRaid()
	local before = raid.sent
	local edits = {}
	for _, name in ipairs({ "Sham Three", "Other Four" }) do
		for element, key in pairs({ air = "windfury", earth = "tremor", water = "manaspring", fire = "magma" }) do
			edits[#edits + 1] = { name = name, element = element, key = key }
		end
	end
	lu.assertTrue(raid.players.Lead.ns.Group.EditAll(edits))
	raid:Run(2)
	lu.assertEquals(raid.sent - before, 2)
	AssertAgreement(raid)
	lu.assertFalse(raid.players.Lead.ns.Group.EditAll(edits), "nothing left to change")
end

--- The game can report a new member before their name is available, and may not send another
-- event when it is.
function TestGroup:testANameThatLoadsLateIsPickedUp()
	local raid = NewRaid()
	local lead = raid.players.Lead
	local sham = lead.client.group[3]
	sham.first = UNKNOWNOBJECT or "Unknown"
	lead.client:Fire("GROUP_ROSTER_UPDATE")
	lead.client:Fire("GROUP_ROSTER_UPDATE")
	raid:Run(1)
	lu.assertNil(lead.ns.Group.Shown().roster.members["Sham Three"])
	sham.first = "Sham"
	raid:Run(3)
	lu.assertNotNil(lead.ns.Group.Shown().roster.members["Sham Three"])
end

function TestGroup:testASavedPlanLosesTotemsTheAddonNoLongerHas()
	local raid = NewRaid()
	raid:Edit("Lead", "Sham", "water", "manaspring")
	raid:Edit("Lead", "Sham", "air", "windfury")
	raid:Run(5)
	raid.players.Lead.env.TotemMootCharDB.group.rows["Sham Three"].water.totem = "manatide"
	raid:Reload("Lead")
	raid:Run(0.1)
	lu.assertEquals(raid.players.Lead.ns.Group.Shown().plan:Choice("Sham Three", "water"), "none")
	raid:Run(SETTLE)
	AssertAgreement(raid)
	lu.assertStrContains(raid:View("Lead"), "water manaspring")
end
