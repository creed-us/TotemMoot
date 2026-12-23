--- Complete copies of the addon talking to each other.

local lu = require("luaunit")
local Raid = require("raid")

TestGroup = {}

local SETTLE = 40 -- seconds; longer than every delay in Sync/Group.lua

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
	local expected = raid:View("Lead")
	for first, player in pairs(raid.players) do
		if player.client.inGroup then
			lu.assertEquals(raid:View(first), expected, first .. " disagrees " .. (context or ""))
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

--- A modified client could send anything, so receivers check for themselves.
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
		-- Edit as soon as their own client knows, while others may not.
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

--- Two people are promoted together and both edit one shaman at once. A slower client turns
-- both away. Hearing each other must not convince everyone that the row has been shared.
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

--- Joining a full raid must not set off a storm of messages.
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
	-- One request, nine rows, a hello from each of eleven shamans, and the joiner's second.
	lu.assertTrue(raid.sent - before <= 24, "sent " .. raid.sent - before)
end

--- Everything at once, many times over. Whatever happens, once things are quiet every
-- client must show the same plan.
function TestGroup:testRandomRaidsAlwaysEndInAgreement()
	local names = { "Lead", "Assist", "Sham", "Other", "Watcher" }
	local totems = {
		earth = { "strength", "tremor", "stoneskin" }, fire = { "searing", "magma" },
		water = { "manaspring", "healingstream" }, air = { "windfury", "graceofair", "grounding" },
	}
	local elements = { "earth", "fire", "water", "air" }

	-- For a longer hunt: SEEDS=1000-1999 lua tests/run_tests.lua -p Random
	local first, last = (os.getenv("SEEDS") or "1-60"):match("(%d+)-(%d+)")
	local edits = 0
	for seed = tonumber(first), tonumber(last) do
		local raid = NewRaid(seed)
		for _ = 1, 60 do
			local who = names[math.random(#names)]
			local action = math.random(20)
			if action <= 14 then
				local element = elements[math.random(4)]
				local choices = totems[element]
				local pick = math.random(#choices + 2) -- the last two clear it, or leave it to the shaman
				local target = ({ "Assist", "Sham", "Other", "Quiet" })[math.random(4)]
				if raid:Edit(who, target, element, pick == #choices + 2 and "" or choices[pick]) then
					edits = edits + 1
				end
			elseif action <= 16 then
				raid:SetLocked(who, math.random() < 0.5)
			elseif action == 17 then
				raid:Reload(who)
			elseif action == 18 and who ~= "Lead" then
				raid:SetRank(who, math.random(0, 1))
			elseif action == 19 then
				-- Pass the lead to someone else.
				for _, member in ipairs(raid.members) do
					if member.rank == 2 then member.rank = 0 end
				end
				raid:SetRank(who, 2)
			end
			raid:Run(math.random() * 2)
		end
		for _, name in ipairs(names) do
			raid:SetLocked(name, false)
		end
		raid:Run(SETTLE)
		AssertAgreement(raid, "with seed " .. seed)
	end
	lu.assertTrue(edits > (last - first + 1) * 10, "the raids must be busy enough to prove something")
end

-------------------------------------------------------------------------------
-- What an assignment does to the shaman who receives it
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

	sham.ns.Loadout.SetFollowsGroup(false)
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

--- The game only lets through about one message a second, after the first ten.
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

--- The game can report a new arrival before it knows their name, and not tell us when it does.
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
