--- Tests the suggestions made by Fill gaps.

local lu = require("luaunit")
local shaman = require("shaman")

TestSuggest = {}

function TestSuggest:setUp()
	self.client, self.ns = shaman.Start()
end

--- `shamans` is an array of { group, air =, earth =, water =, fire = }, with known, locked,
-- offline and ignores as optional fields. The shamans are named A, B, C and so on.
-- `extraGroups` lists raid groups without a shaman.
local function Fill(self, id, shamans, extraGroups)
	local ns = self.ns
	local roster, plan, known, locked = { members = {}, shamans = {} }, ns.Assignments.New(), {}, {}
	for index, entry in ipairs(shamans) do
		local name = string.char(64 + index)
		local member = { name = name, group = entry[1] or 1, online = not entry.offline, isShaman = true }
		roster.members[name], roster.shamans[index] = member, member
		known[name], locked[name] = entry.known, entry.locked
		for _, element in ipairs(ns.Totems.ELEMENTS) do
			if entry[element] then
				plan:Set(name, element, entry[element], "Lead", index)
			end
		end
	end
	for _, group in ipairs(extraGroups or {}) do
		roster.members["Extra " .. group] = { name = "Extra " .. group, group = group, online = true }
	end
	local function CanEdit(name)
		return not locked[name]
	end
	local changes, unmet = ns.Suggest.Fill(ns.Encounters.byId[id], roster, plan, known, CanEdit, function(name)
		return shamans[name:byte() - 64].ignores
	end)
	local text, gaps = {}, {}
	for index, change in ipairs(changes) do
		text[index] = ("%s %s>%s"):format(change.shaman.name, change.from or "-", change.to or "-")
	end
	for index, need in ipairs(unmet) do
		gaps[index] = need.key .. (need.group or "")
	end
	table.sort(text)
	table.sort(gaps)
	return table.concat(text, ", "), table.concat(gaps, ", "), {
		roster = roster, plan = plan, known = known, changes = changes, unmet = unmet, canEdit = CanEdit,
	}
end

local AMETHRAX, KATHRIS, WILD_KING, DECAY, BANDALAR = 3484, 3346, 3349, 3344, 3337

function TestSuggest:testFillsEmptySlotsAndKeepsWhatIsRight()
	local changes, unmet = Fill(self, AMETHRAX, { { 1, earth = "strength" }, { 2, air = "graceofair" } })
	lu.assertEquals(changes, "A ->manaspring, A ->windfury, B ->manaspring")
	lu.assertEquals(unmet, "")
end

function TestSuggest:testNothingToDoWhenAllIsCovered()
	lu.assertEquals((Fill(self, AMETHRAX, {
		{ 1, air = "windfury", earth = "strength", water = "manaspring" }, { 1, air = "graceofair" } })), "")
end

function TestSuggest:testUsesFlametongueWhenAirIsNeededForSomethingElse()
	lu.assertEquals((Fill(self, AMETHRAX, { { 1 } })), "A ->flametongue, A ->graceofair, A ->manaspring, A ->strength")
	local _, _, result = Fill(self, AMETHRAX, { { 1, air = "windfury" } })
	for _, change in ipairs(result.changes) do
		lu.assertNotEquals(change.to, "flametongue", "never both")
	end
end

function TestSuggest:testSettlesAWindfuryAndFlametongueClash()
	lu.assertStrContains((Fill(self, AMETHRAX, {
		{ 1, air = "windfury" }, { 1, air = "graceofair", fire = "flametongue" } })), "B flametongue>-")
	-- Another shaman's Windfury can't be changed here, so Windfury has to be used.
	local changes = Fill(self, AMETHRAX, { { 1, air = "windfury", locked = true }, { 1, fire = "flametongue" } })
	lu.assertStrContains(changes, "B flametongue>-")
	lu.assertNotStrContains(changes, ">windfury")
end

function TestSuggest:testFlametongueGivesWayToFireResistance()
	local UMBRINOTH = 3488
	local changes = Fill(self, UMBRINOTH, { { 1 }, { 1, fire = "flametongue" } })
	lu.assertStrContains(changes, "A ->fireresist")
end

function TestSuggest:testCountersComeFirstAndStrengthMovesInstead()
	local changes, unmet = Fill(self, KATHRIS, {
		{ 1, air = "windfury", earth = "strength", water = "manaspring" }, { 1, air = "graceofair" } })
	lu.assertEquals(changes, "B ->tremor")
	lu.assertEquals(unmet, "")

	changes, unmet = Fill(self, KATHRIS, {
		{ 1, air = "windfury", earth = "strength", water = "manaspring" },
		{ 2, air = "graceofair", water = "manaspring", earth = "tremor" } })
	lu.assertEquals(changes, "A strength>tremor", "each group needs its own")
	lu.assertEquals(unmet, "strength")
end

function TestSuggest:testAPlayersPickGivesWayOnlyToACounter()
	lu.assertStrContains((Fill(self, BANDALAR, { { 1, air = "grounding" } })), "A grounding>natureresist")
	lu.assertNotStrContains((Fill(self, AMETHRAX, { { 1, air = "grounding" } })), "grounding")
end

function TestSuggest:testPrefersAnEmptySlotThenASpareCopyThenAPick()
	lu.assertStrContains((Fill(self, BANDALAR, {
		{ 1, air = "grounding" }, { 1, air = "windfury" }, { 1, air = "graceofair" }, { 1 } })), "D ->natureresist")
	local changes = Fill(self, BANDALAR, {
		{ 1, air = "grounding" }, { 1, air = "windfury" }, { 1, air = "windfury" }, { 1, air = "graceofair" } })
	lu.assertStrContains(changes, "windfury>natureresist")
	lu.assertNotStrContains(changes, "grounding>")
end

function TestSuggest:testASecondManaSpringInTheGroupIsSpare()
	local changes = Fill(self, WILD_KING, {
		{ 1, water = "healingstream" }, { 1, water = "manaspring" }, { 1, water = "manaspring" } })
	lu.assertStrContains(changes, "manaspring>poisoncleansing")
	lu.assertNotStrContains(changes, "healingstream>", "not someone's own pick")

	changes = Fill(self, WILD_KING, { { 1, water = "healingstream" }, { 1, water = "manaspring" } })
	lu.assertStrContains(changes, "healingstream>poisoncleansing", "one Mana Spring is worth keeping")
end

function TestSuggest:testLeavesOwnChoiceAlone()
	local changes, unmet = Fill(self, BANDALAR, { { 1, air = "" } })
	lu.assertNotStrContains(changes, "natureresist", "not even for a counter")
	lu.assertStrContains(unmet, "natureresist")
	lu.assertStrContains((Fill(self, BANDALAR, { { 1, air = "none" } })), "A ->natureresist")
end

function TestSuggest:testTotemsToAvoidAreTakenAway()
	local changes = Fill(self, DECAY, {
		{ 1, water = "diseasecleansing" }, { 1, water = "manaspring" } })
	lu.assertStrContains(changes, "A diseasecleansing>-")
	changes = Fill(self, DECAY, { { 1, water = "diseasecleansing" } })
	lu.assertStrContains(changes, "A diseasecleansing>manaspring")
end

function TestSuggest:testRespectsWhatShamansCanDo()
	local changes, unmet = Fill(self, KATHRIS, {
		{ 1, known = { strength = true } }, { 2, offline = true }, { 3, locked = true } }, { 2, 4 })
	lu.assertEquals(changes, "A ->strength")
	lu.assertStrContains(unmet, "tremor1, tremor2, tremor3, tremor4")
end

function TestSuggest:testAGroupWithNobodyOnlineNeedsNothing()
	local _, unmet = Fill(self, KATHRIS, { { 1, earth = "tremor" }, { 2, offline = true } })
	lu.assertNotStrContains(unmet, "tremor")
end

function TestSuggest:testPrefersAShamanWhoFollowsAssignments()
	lu.assertStrContains((Fill(self, KATHRIS, { { 1, ignores = true }, { 1 } })), "B ->tremor")
	lu.assertStrContains((Fill(self, KATHRIS, { { 1, ignores = true } })), "A ->tremor")
	-- An empty slot is preferred over replacing a totem someone chose.
	lu.assertStrContains((Fill(self, KATHRIS, { { 1, ignores = true }, { 1, earth = "stoneclaw" } })), "A ->tremor")
end

--- For any raid, the suggestions must be valid and complete: applying them and running Fill gaps
-- again must suggest nothing more.
function TestSuggest:testRandomRaids()
	local ns = self.ns
	math.randomseed(tonumber(os.getenv("SEEDS") or "") or 7)
	local ids = {}
	for id in pairs(ns.Encounters.byId) do
		ids[#ids + 1] = id
	end
	table.sort(ids)
	for round = 1, tonumber(os.getenv("ROUNDS") or "") or 200 do
		local shamans = {}
		for index = 1, math.random(1, 7) do
			local entry = { math.random(1, 4), offline = index > 1 and math.random() < 0.1, locked = math.random() < 0.15 }
			for element, totems in pairs(ns.Totems.byElement) do
				if math.random() < 0.4 then
					entry[element] = math.random() < 0.2 and "" or totems[math.random(#totems)].key
				end
			end
			if math.random() < 0.5 then
				entry.known = {}
				for key in pairs(ns.Totems.byKey) do
					entry.known[key] = math.random() < 0.8 or nil
				end
			end
			shamans[index] = entry
		end
		local encounter = ns.Encounters.byId[ids[math.random(#ids)]]
		local _, _, result = Fill(self, encounter.id, shamans)
		local context = ("round %d, %s"):format(round, encounter.name)
		for index, entry in ipairs(shamans) do
			context = context .. ("\n%s group %d%s%s: %s %s %s %s"):format(string.char(64 + index), entry[1],
				entry.offline and " offline" or "", entry.locked and " locked" or "",
				entry.air or "-", entry.earth or "-", entry.water or "-", entry.fire or "-")
		end

		local before = {}
		for index, advice in ipairs(ns.Encounters.Advice(encounter)) do
			before[index] = ns.Coverage.Check(advice.keys, result.roster, result.plan, result.known)
		end
		local slots = {}
		for _, change in ipairs(result.changes) do
			local name = change.shaman.name
			lu.assertTrue(result.canEdit(name) and change.shaman.online, context)
			lu.assertNil(slots[name .. change.element], context)
			slots[name .. change.element] = true
			lu.assertNotEquals(result.plan:Choice(name, change.element), "", context .. ": own choice")
			if change.to then
				lu.assertEquals(ns.Totems.byKey[change.to].element, change.element, context)
				lu.assertTrue(not result.known[name] or result.known[name][change.to], context)
				lu.assertNil(encounter.avoid and encounter.avoid[change.to], context)
			end
			result.plan:Set(name, change.element, change.to, "Lead", 1000)
		end

		for index, advice in ipairs(ns.Encounters.Advice(encounter)) do
			local after = ns.Coverage.Check(advice.keys, result.roster, result.plan, result.known)
			if advice.spells and not advice.avoid and before[index].state == "covered" then
				lu.assertEquals(after.state, "covered", context .. ": lost " .. advice.keys[1])
			end
			local isUnmet = false
			for _, need in ipairs(result.unmet) do
				for _, key in ipairs(advice.keys) do
					isUnmet = isUnmet or need.key == key
				end
			end
			if not advice.avoid then
				lu.assertEquals(after.state == "covered", not isUnmet, context .. ": " .. advice.keys[1])
			end
		end
		local windfury = ns.Coverage.Check({ "windfury" }, result.roster, result.plan, result.known)
		local flametongue = ns.Coverage.Check({ "flametongue" }, result.roster, result.plan, result.known)
		if windfury.state == "covered" and flametongue.state == "covered" then
			local isLocked = 0
			for _, coverage in ipairs({ windfury, flametongue }) do
				for _, entry in ipairs(coverage.by) do
					isLocked = isLocked + (result.canEdit(entry.shaman.name) and 0 or 1)
				end
			end
			lu.assertTrue(isLocked >= 2, context .. ": Windfury and Flametongue clash")
		end
		local again = ns.Suggest.Fill(encounter, result.roster, result.plan, result.known, result.canEdit)
		local more = {}
		for index, change in ipairs(again) do
			more[index] = ("%s %s>%s"):format(change.shaman.name, change.from or "-", change.to or "-")
		end
		lu.assertEquals(table.concat(more, ", "), "", context .. "\nnot finished")
	end
end
