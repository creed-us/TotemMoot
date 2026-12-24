--- Tests the parts of the Moot Board that don't need a group: merging, warnings and message
-- encoding.

local lu = require("luaunit")
local shaman = require("shaman")

TestPlan = {}

function TestPlan:setUp()
	self.client, self.ns = shaman.Start()
	self.plan = self.ns.Assignments.New()
end

function TestPlan:testMergeGivesTheSameResultInAnyOrder()
	local cells = {
		{ totem = "windfury", by = "Ana A", at = 10 },
		{ totem = "grounding", by = "Bob B", at = 10 },
		{ totem = "", by = "Ana A", at = 9 },
		{ totem = "windwall", by = "Bob B", at = 10 },
	}
	local function Merge(order)
		local plan = self.ns.Assignments.New()
		for _, index in ipairs(order) do
			plan:Merge("X Y", "air", cells[index])
		end
		return plan:Totem("X Y", "air")
	end
	for _, order in ipairs({ { 1, 2, 3, 4 }, { 4, 3, 2, 1 }, { 2, 4, 1, 3 }, { 3, 1, 4, 2 } }) do
		lu.assertEquals(Merge(order), "windwall")
	end
end

function TestPlan:testAnEditAlwaysReplacesWhatTheEditorSaw()
	self.plan:Merge("X Y", "air", { totem = "windfury", by = "Zed Z", at = 105 })
	self.plan:Set("X Y", "air", "grounding", "Ana A", 100) -- our clock is behind the other editor's
	lu.assertEquals(self.plan:Totem("X Y", "air"), "grounding")
	lu.assertEquals(self.plan:Cell("X Y", "air").at, 106)
end

function TestPlan:testChoosingTheSameTotemKeepsTheOriginalCredit()
	self.plan:Set("X Y", "air", "windfury", "Ana A", 1)
	lu.assertFalse(self.plan:Set("X Y", "air", "windfury", "Bob B", 2))
	lu.assertEquals(self.plan:Cell("X Y", "air").by, "Ana A")
	lu.assertFalse(self.plan:Set("X Y", "fire", nil, "Bob B", 2), "nothing to clear")
end

function TestPlan:testOwnChoiceAndClearedAreDifferentAndBothAreShared()
	self.plan:Set("X Y", "air", "windfury", "Ana A", 1)
	lu.assertTrue(self.plan:Set("X Y", "air", "", "Ana A", 2))
	lu.assertTrue(self.plan:Set("X Y", "fire", "", "Ana A", 2), "own choice can be set where nothing was")
	lu.assertTrue(self.plan:Set("X Y", "fire", nil, "Ana A", 3))
	lu.assertNil(self.plan:Totem("X Y", "air"))
	lu.assertNil(self.plan:Totem("X Y", "fire"))
	local cells = self.ns.Codec.Decode(self.ns.Codec.EncodeRow("X Y", self.plan.rows["X Y"])[1]).cells
	lu.assertEquals(cells, self.plan.rows["X Y"])
	lu.assertEquals({ cells.air.totem, cells.fire.totem }, { "", "none" })
end

function TestPlan:testAClearedTotemIsNotBroughtBackByAnOldMessage()
	self.plan:Set("X Y", "air", "windfury", "Ana A", 1)
	self.plan:Set("X Y", "air", nil, "Ana A", 5)
	lu.assertFalse(self.plan:Merge("X Y", "air", { totem = "windfury", by = "Ana A", at = 1 }))
	lu.assertNil(self.plan:Totem("X Y", "air"))
end

-------------------------------------------------------------------------------

local function Problems(self, shamans, known)
	local list = {}
	for index, entry in ipairs(shamans) do
		local name = "Shaman " .. index
		list[index] = { name = name, group = entry.group, online = entry.online }
		for element, key in pairs(entry) do
			if self.ns.Totems.byElement[element] then
				self.plan:Set(name, element, key, "Ana A", 1)
			end
		end
	end
	return self.ns.Conflicts.Find(list, self.plan, known or {})
end

function TestPlan:testDuplicateBuff()
	local found, count = Problems(self, { { group = 1, earth = "strength" }, { group = 1, earth = "strength" } })
	lu.assertEquals(count, 2)
	lu.assertEquals(
		found["Shaman 1"].earth,
		{ kind = "duplicate", severity = "high", other = "Shaman 2", totem = "strength" }
	)
	lu.assertEquals(found["Shaman 2"].earth.other, "Shaman 1")
end

function TestPlan:testRaidWideBuffsClashAcrossGroupsAndGroupBuffsDoNot()
	local expected = {
		windfury = 2,
		graceofair = 2,
		strength = 2,
		flametongue = 2,
		stoneskin = 0,
		windwall = 0,
		manaspring = 0,
		healingstream = 0,
	}
	for key, problems in pairs(expected) do
		self.plan = self.ns.Assignments.New()
		local element = self.ns.Totems.byKey[key].element
		local _, count = Problems(self, { { group = 1, [element] = key }, { group = 5, [element] = key } })
		lu.assertEquals(count, problems, key)
	end
end

function TestPlan:testAGroupWantsOneManaSpringAndOneHealingStream()
	for _, key in ipairs({ "manaspring", "healingstream" }) do
		self.plan = self.ns.Assignments.New()
		local found, count = Problems(self, { { group = 1, water = key }, { group = 1, water = key } })
		lu.assertEquals(count, 2, key)
		lu.assertEquals(
			found["Shaman 1"].water,
			{ kind = "duplicate", severity = "medium", other = "Shaman 2", totem = key }
		)
	end
	self.plan = self.ns.Assignments.New()
	local _, count = Problems(self, { { group = 1, water = "manaspring" }, { group = 1, water = "healingstream" } })
	lu.assertEquals(count, 0, "one of each")
end

--- The severity of having each totem twice in one group. Only raid-wide buffs also warn across groups.
function TestPlan:testSeverityOfEveryTotemAssignedTwice()
	local expected = {
		windfury = "high",
		graceofair = "high",
		strength = "high",
		flametongue = "high",
		frostresist = "high",
		fireresist = "high",
		natureresist = "high",
		stoneskin = "medium",
		windwall = "medium",
		manaspring = "medium",
		healingstream = "medium",
		tremor = "low",
		poisoncleansing = "low",
		diseasecleansing = "low",
		grounding = "low",
		searing = "none",
		magma = "none",
		earthbind = "none",
		stoneclaw = "none",
		sentry = "none",
	}
	for key, totem in pairs(self.ns.Totems.byKey) do
		for _, otherGroup in ipairs({ 1, 2 }) do
			self.plan = self.ns.Assignments.New()
			local found =
				Problems(self, { { group = 1, [totem.element] = key }, { group = otherGroup, [totem.element] = key } })
			local severity = found["Shaman 1"] and found["Shaman 1"][totem.element].severity or "none"
			local isExpected = otherGroup == 1 or expected[key] == "high"
			lu.assertEquals(severity, isExpected and expected[key] or "none", key .. " in group " .. otherGroup)
		end
	end
end

function TestPlan:testTheMostSevereProblemIsReported()
	local shamans = { { name = "A A", group = 1 }, { name = "B B", group = 1 } }
	for _, name in ipairs({ "A A", "B B" }) do
		self.plan:Set(name, "water", "diseasecleansing", "Ana A", 1)
	end
	local found, count = self.ns.Conflicts.Find(shamans, self.plan, {}, { diseasecleansing = true })
	lu.assertEquals(found["A A"].water, { kind = "avoid", severity = "medium" }, "before the repeated totem")
	lu.assertEquals(count, 2)
	self.plan:Set("A A", "fire", "flametongue", "Ana A", 1)
	self.plan:Set("B B", "air", "windfury", "Ana A", 1)
	found = self.ns.Conflicts.Find(shamans, self.plan, {}, { flametongue = true })
	lu.assertEquals(found["A A"].fire.kind, "exclusive", "red comes before orange")
	found = self.ns.Conflicts.Find(shamans, self.plan, { ["A A"] = {} })
	lu.assertEquals(found["A A"].fire, { kind = "unknown", severity = "medium" })
end

--- The two overwrite each other, so a raid should have only one of them, in any group.
function TestPlan:testWindfuryAndFlametongueClashAnywhereInTheRaid()
	local found, count = Problems(self, { { group = 1, air = "windfury" }, { group = 4, fire = "flametongue" } })
	lu.assertEquals(count, 2)
	lu.assertEquals(
		found["Shaman 1"].air,
		{ kind = "exclusive", severity = "high", other = "Shaman 2", totem = "flametongue" }
	)
	lu.assertEquals(found["Shaman 2"].fire.kind, "exclusive")

	self.plan = self.ns.Assignments.New()
	found = Problems(self, { { group = 1, air = "windfury", fire = "flametongue" } })
	lu.assertEquals(found["Shaman 1"].fire.totem, "windfury", "one shaman's own totems clash too")
end

function TestPlan:testGraceOfAirCombinesWithBoth()
	local _, count = Problems(self, { { group = 1, air = "graceofair" }, { group = 1, air = "windfury" } })
	lu.assertEquals(count, 0)
	self.plan = self.ns.Assignments.New()
	_, count = Problems(self, { { group = 1, air = "graceofair", fire = "flametongue" } })
	lu.assertEquals(count, 0)
end

function TestPlan:testATotemThatCannotBeDroppedClashesWithNothing()
	local both = { { group = 1, earth = "strength" }, { group = 1, earth = "strength" } }
	local found, count = Problems(self, both, { ["Shaman 1"] = { tremor = true } })
	lu.assertEquals(count, 1)
	lu.assertEquals(found["Shaman 1"].earth.kind, "unknown")

	self.plan = self.ns.Assignments.New()
	both[1].online = false
	_, count = Problems(self, both)
	lu.assertEquals(count, 0, "an offline shaman covers nobody")
end

function TestPlan:testExclusionsNameRealTotems()
	for _, totem in pairs(self.ns.Totems.byKey) do
		for key in pairs(totem.excludes or {}) do
			lu.assertNotNil(self.ns.Totems.byKey[key])
		end
	end
end

-------------------------------------------------------------------------------

function TestPlan:testRowsSurviveTheTrip()
	local codec = self.ns.Codec
	self.plan:Set("Ána Öst", "earth", "strength", "Bob B", 1766400000)
	self.plan:Set("Ána Öst", "air", "windfury", "Bob B", 1766400000)
	self.plan:Set("Ána Öst", "air", nil, "Ána Öst", 1766400001)
	local messages = codec.EncodeRow("Ána Öst", self.plan.rows["Ána Öst"])
	lu.assertEquals(#messages, 1)
	local decoded = codec.Decode(messages[1])
	lu.assertEquals(decoded.name, "Ána Öst")
	lu.assertEquals(decoded.cells, self.plan.rows["Ána Öst"])
end

function TestPlan:testLongNamesAreSplitAcrossMessages()
	local name = ("é"):rep(12) .. " " .. ("é"):rep(24)
	for _, element in ipairs(self.ns.Totems.ELEMENTS) do
		self.plan:Set(name, element, self.ns.Totems.byElement[element][1].key, name, 1766400000)
	end
	local cells = {}
	for _, message in ipairs(self.ns.Codec.EncodeRow(name, self.plan.rows[name])) do
		lu.assertTrue(#message <= 255)
		for element, cell in pairs(self.ns.Codec.Decode(message).cells) do
			cells[element] = cell
		end
	end
	lu.assertEquals(cells, self.plan.rows[name])
end

function TestPlan:testHello()
	local codec = self.ns.Codec
	local known = { strength = true, windfury = true }
	local function Resend(hello)
		hello.follows, hello.refused, hello.version = true, {}, "1.0.0"
		hello.locked = hello.locked or {}
		return codec.Decode(codec.EncodeHello(hello))
	end
	lu.assertEquals(Resend({ known = known, openTo = {} }).known, known)
	lu.assertEquals(Resend({ known = {}, openTo = {} }).known, {})
	for _, openTo in ipairs({
		{ guild = true, friends = true },
		{ guild = true, friends = false },
		{ guild = false, friends = true },
		{ guild = false, friends = false },
	}) do
		lu.assertEquals(Resend({ known = known, openTo = openTo }).openTo, openTo)
	end
	lu.assertEquals(codec.Decode("1H:8075").openTo, { guild = false, friends = false }, "from beta2")

	for _, locked in ipairs({ {}, { water = "manaspring" }, { air = "", earth = "strength", fire = "searing" } }) do
		lu.assertEquals(Resend({ known = known, openTo = {}, locked = locked }).locked, locked)
	end
	lu.assertEquals(codec.Decode("1H:8075;lock=w99999,x5675,a5675;v1.0.0").locked, { water = "", air = "" })
	lu.assertEquals(codec.Decode("1H:8075;v1.0.0").locked, {})
end

--- A locked slot has the shaman's own choice, and the assignment under it isn't lost.
function TestPlan:testLocks()
	local plan = self.plan
	plan:Set("Mira", "air", "windfury", "Lead", 1)
	plan:SetLocks("Mira", { air = "grounding", earth = "" })
	lu.assertEquals(plan:Totem("Mira", "air"), "grounding")
	lu.assertEquals(plan:Choice("Mira", "earth"), "")
	lu.assertNil(plan:Totem("Mira", "earth"))
	lu.assertTrue(plan:IsLocked("Mira", "earth"))
	lu.assertFalse(plan:IsLocked("Mira", "fire"))
	lu.assertFalse(plan:IsLocked("Bran", "air"))
	lu.assertTrue(plan:Merge("Mira", "air", { totem = "graceofair", by = "Lead", at = 2 }))
	lu.assertEquals(plan:Totem("Mira", "air"), "grounding")
	plan:SetLocks("Mira", nil)
	lu.assertEquals(plan:Totem("Mira", "air"), "graceofair")
	plan:SetLocks("Mira", { air = "grounding" })
	plan:Clear()
	lu.assertEquals(plan:Choice("Mira", "air"), self.ns.Assignments.CLEARED)
end

function TestPlan:testTrustedNames()
	local codec = self.ns.Codec
	lu.assertEquals(codec.EncodeTrusted({ players = {}, guilds = {} }), {})
	lu.assertEquals(
		codec.EncodeTrusted({ players = { "Mira Vale", "Bran Holt" }, guilds = { "Iron Tide" } }),
		{ "1T:p=Mira Vale,Bran Holt", "1T:g=Iron Tide" }
	)
	lu.assertEquals(
		codec.Decode("1T:g=Iron Tide,Storm Riders"),
		{ kind = "trusted", list = "guilds", names = { "Iron Tide", "Storm Riders" } }
	)
	for _, text in ipairs({ "1T:", "1T:g=", "1T:x=Iron Tide" }) do
		lu.assertNil(codec.Decode(text))
	end

	local guilds, received = {}, {}
	for index = 1, 30 do
		guilds[index] = ("Guild With A Long Name %02d"):format(index)
	end
	local messages = codec.EncodeTrusted({ players = {}, guilds = guilds })
	lu.assertTrue(#messages > 1)
	for _, message in ipairs(messages) do
		lu.assertTrue(#message <= 255)
		for _, name in ipairs(codec.Decode(message).names) do
			received[#received + 1] = name
		end
	end
	lu.assertEquals(received, guilds)
end

function TestPlan:testProposal()
	local codec = self.ns.Codec
	local choices = { air = "windfury", earth = "none", fire = "", water = "manaspring" }
	local text = codec.EncodeProposal("Mira Vale", choices)
	lu.assertEquals(codec.Decode(text), { kind = "proposal", name = "Mira Vale", choices = choices })
	lu.assertTrue(#codec.EncodeProposal(("x"):rep(80), choices) <= 255)
	lu.assertEquals(
		codec.Decode("1P:A B:e,8512:a,8512:f,99999:x,1").choices,
		{ air = "windfury" },
		"totems of another element and unknown ones are skipped"
	)
	for _, text in ipairs({ "1P:", "1P:A B", "1P:|cffff0000A B:a,8512" }) do
		lu.assertNil(codec.Decode(text))
	end
end

function TestPlan:testNonsenseIsIgnored()
	local codec = self.ns.Codec
	for _, text in ipairs({ "", "hello", "1R:", "1R:A B", "1Z:x" }) do
		lu.assertNil(codec.Decode(text))
	end
	-- An unknown totem, a totem of the wrong element and an incomplete cell are each skipped,
	-- and the other cells are kept.
	local row = codec.Decode("1R:A B:e,99999,1,C D:f,8512,1,C D:w,x:a,8512,7,C D")
	lu.assertEquals(row.cells, { air = { totem = "windfury", at = 7, by = "C D" } })
end

--- Names are shown in chat and tooltips, where "|" can start links, colors and textures.
function TestPlan:testNamesWithFormattingCodesAreIgnored()
	local codec = self.ns.Codec
	lu.assertNil(codec.Decode("1R:|cffff0000A B:a,8512,7,C D"))
	lu.assertEquals(codec.Decode("1R:A B:a,8512,7,|TInterface\\Icons\\x|t").cells, {})
end
