--- Tests the suggestions made by Fill Gaps.

local lu = require("luaunit")
local shaman = require("shaman")

TestSuggest = {}

function TestSuggest:setUp()
	self.client, self.ns = shaman.Start()
end

--- `shamans` is an array of { group, air =, earth =, water =, fire = }, with known, locked
-- and offline as optional fields. `locked` is true, or an element. The shamans are named A, B, C and so on.
-- `extraGroups` lists raid groups without a shaman. If `essentialsOnly` is true, only the basic
-- totems are filled.
local function Fill(self, id, shamans, extraGroups, essentialsOnly)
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
	local function CanEdit(name, element)
		assert(element)
		return locked[name] ~= true and locked[name] ~= element
	end
	local changes, unmet = ns.Suggest.Fill(ns.Encounters.byId[id], roster, plan, known, CanEdit, essentialsOnly)
	local text, gaps = {}, {}
	for index, change in ipairs(changes) do
		text[index] = ("%s %s>%s"):format(change.shaman.name, change.from or "-", change.to or "-")
	end
	for index, need in ipairs(unmet) do
		gaps[index] = need.key .. (need.group or "")
	end
	table.sort(text)
	table.sort(gaps)
	return table.concat(text, ", "),
		table.concat(gaps, ", "),
		{
			roster = roster,
			plan = plan,
			known = known,
			changes = changes,
			unmet = unmet,
			canEdit = CanEdit,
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
		{ 1, air = "windfury", earth = "strength", water = "manaspring" },
		{ 1, air = "graceofair" },
	})), "")
end

function TestSuggest:testWindfuryIsPreferredToFlametongue()
	local changes, unmet = Fill(self, AMETHRAX, { { 1 } })
	lu.assertEquals(changes, "A ->manaspring, A ->strength, A ->windfury")
	lu.assertEquals(unmet, "graceofair")
	changes = Fill(self, AMETHRAX, { { 1, fire = "flametongue" }, { 1, air = "graceofair" } })
	lu.assertStrContains(changes, "A ->windfury")
	lu.assertStrContains(changes, "A flametongue>-", "also when Flametongue is already assigned")
end

function TestSuggest:testFlametongueIsUsedWhenNobodyCanPlaceWindfury()
	local withoutWindfury = {}
	for key in pairs(self.ns.Totems.byKey) do
		withoutWindfury[key] = key ~= "windfury" or nil
	end
	for reason, entry in pairs({
		["not learned"] = { 1, known = withoutWindfury },
		["own choice"] = { 1, air = "" },
		["Grace of Air is already there"] = { 1, air = "graceofair" },
	}) do
		lu.assertStrContains((Fill(self, AMETHRAX, { entry })) .. " when " .. reason, "A ->flametongue")
	end
	lu.assertNotStrContains((Fill(self, AMETHRAX, { { 1, air = "windfury" } })), "flametongue", "never both")
end

--- One shaman with all four slots empty, and the same shaman with the totems Fill Gaps used to suggest.
function TestSuggest:testBasicTotemsComeBeforeCounters()
	local changes, unmet = Fill(self, WILD_KING, { { 1 } })
	lu.assertEquals(changes, "A ->poisoncleansing, A ->strength, A ->windfury")
	lu.assertEquals(unmet, "graceofair, manaspring1, natureresist, tremor1")
	changes = Fill(self, WILD_KING, {
		{ 1, air = "natureresist", earth = "tremor", water = "poisoncleansing", fire = "flametongue" },
	})
	lu.assertEquals(changes, "A flametongue>-, A natureresist>windfury, A tremor>strength")
end

function TestSuggest:testSettlesAWindfuryAndFlametongueClash()
	lu.assertStrContains((Fill(self, AMETHRAX, {
		{ 1, air = "windfury" },
		{ 1, air = "graceofair", fire = "flametongue" },
	})), "B flametongue>-")
	-- Another shaman's Windfury can't be changed here, so Windfury has to be used.
	local changes = Fill(self, AMETHRAX, { { 1, air = "windfury", locked = true }, { 1, fire = "flametongue" } })
	lu.assertStrContains(changes, "B flametongue>-")
	lu.assertNotStrContains(changes, ">windfury")
end

function TestSuggest:testWindfuryIsNeverGivenUpForALockedFlametongue()
	local changes = Fill(self, AMETHRAX, { { 1, air = "windfury" }, { 1, fire = "flametongue", locked = true } })
	lu.assertNotStrContains(changes, "windfury") -- the board warns about the clash
	changes = Fill(self, AMETHRAX, { { 1 }, { 1, fire = "flametongue", locked = true } })
	lu.assertStrContains(changes, "A ->graceofair") -- Windfury would add a clash
end

--- A shaman can lock one slot and still be assigned totems in the others.
function TestSuggest:testOneLockedSlot()
	local changes, unmet = Fill(self, BANDALAR, {
		{ 1, locked = "air", air = "graceofair" },
		{ 1, locked = "air", air = "grounding" },
	}, nil, true)
	lu.assertEquals(changes, "A ->flametongue, A ->strength")
	lu.assertEquals(unmet, "")
end

function TestSuggest:testFlametongueGivesWayToFireResistance()
	local UMBRINOTH = 3488
	local changes = Fill(self, UMBRINOTH, { { 1 }, { 1, fire = "flametongue" } })
	lu.assertStrContains(changes, "A ->fireresist")
end

function TestSuggest:testBasicTotemsOnly()
	local changes, unmet = Fill(self, WILD_KING, { { 1 } }, nil, true)
	lu.assertEquals(changes, "A ->strength, A ->windfury")
	lu.assertEquals(unmet, "graceofair", "nothing about the other recommended totems")

	changes, unmet = Fill(self, DECAY, {
		{ 1, air = "windfury", earth = "strength", water = "diseasecleansing", fire = "flametongue" },
		{ 1, air = "graceofair" },
	}, nil, true)
	lu.assertEquals(changes, "A flametongue>-", "only the clash with Windfury, not the totem to avoid")
	lu.assertEquals(unmet, "")
end

function TestSuggest:testFillingBasicTotemsKeepsCountersWherePossible()
	lu.assertStrContains(
		(Fill(self, KATHRIS, { { 1, earth = "tremor" }, { 1, earth = "stoneskin" } }, nil, true)),
		"B stoneskin>strength"
	)
	-- B can only provide Windfury, so A has to take Grace of Air for C to keep Nature Resistance.
	local changes, unmet = Fill(self, BANDALAR, {
		{ 1, earth = "strength" },
		{ 1, known = { windfury = true } },
		{ 1, air = "natureresist" },
	}, nil, true)
	lu.assertEquals(changes, "A ->graceofair, B ->windfury")
	lu.assertEquals(unmet, "")
	lu.assertStrContains(
		(Fill(self, KATHRIS, { { 1, earth = "tremor" } }, nil, true)),
		"A tremor>strength",
		"a basic totem still comes first"
	)
end

--- Checks that filling only the basic totems covers the same ones as filling everything, changes
-- nothing else, and leaves nothing to do the second time.
local function CheckBasicOnly(self, encounter, shamans, unmetInFull, isBasic, context)
	local ns = self.ns
	local _, _, result = Fill(self, encounter.id, shamans, nil, true)
	local expected, actual, more = {}, {}, {}
	for _, need in ipairs(unmetInFull) do
		expected[#expected + 1] = isBasic[need.key] and need.key or nil
	end
	for index, need in ipairs(result.unmet) do
		actual[index] = need.key
	end
	lu.assertItemsEquals(actual, expected, context .. ": basic only, missing")
	for _, change in ipairs(result.changes) do
		local isClash = not change.to and (change.from == "windfury" or change.from == "flametongue")
		lu.assertTrue(isBasic[change.to] or isClash, context .. ": basic only, changed something else")
		lu.assertNotEquals(result.plan:Choice(change.shaman.name, change.element), "", context .. ": own choice")
		result.plan:Set(change.shaman.name, change.element, change.to, "Lead", 1000)
	end
	local again = ns.Suggest.Fill(encounter, result.roster, result.plan, result.known, result.canEdit, true)
	for index, change in ipairs(again) do
		more[index] = ("%s %s>%s"):format(change.shaman.name, change.from or "-", change.to or "-")
	end
	lu.assertEquals(table.concat(more, ", "), "", context .. "\nbasic only, not finished")
end

function TestSuggest:testStrengthMovesToMakeRoomForACounter()
	local changes, unmet = Fill(self, KATHRIS, {
		{ 1, air = "windfury", earth = "strength", water = "manaspring" },
		{ 1, air = "graceofair" },
	})
	lu.assertEquals(changes, "B ->tremor")
	lu.assertEquals(unmet, "")

	changes, unmet = Fill(self, KATHRIS, {
		{ 1, air = "windfury", earth = "strength", water = "manaspring" },
		{ 2, air = "graceofair", water = "manaspring", earth = "tremor" },
	})
	lu.assertEquals(changes, "", "but isn't given up for one")
	lu.assertEquals(unmet, "tremor1")
end

function TestSuggest:testAPlayersPickGivesWayOnlyToABasicTotemOrACounter()
	lu.assertStrContains((Fill(self, AMETHRAX, { { 1, air = "grounding" } })), "A grounding>windfury")
	lu.assertStrContains((Fill(self, BANDALAR, {
		{ 1, air = "windfury" },
		{ 1, air = "graceofair" },
		{ 1, air = "grounding" },
	})), "C grounding>natureresist")
	lu.assertNotStrContains(
		(Fill(self, AMETHRAX, { { 1, water = "healingstream" } })),
		"healingstream",
		"not to Mana Spring"
	)
end

function TestSuggest:testPrefersAnEmptySlotThenASpareCopyThenAPick()
	lu.assertStrContains((Fill(self, BANDALAR, {
		{ 1, air = "grounding" },
		{ 1, air = "windfury" },
		{ 1, air = "graceofair" },
		{ 1 },
	})), "D ->natureresist")
	local changes = Fill(self, BANDALAR, {
		{ 1, air = "grounding" },
		{ 1, air = "windfury" },
		{ 1, air = "windfury" },
		{ 1, air = "graceofair" },
	})
	lu.assertStrContains(changes, "windfury>natureresist")
	lu.assertNotStrContains(changes, "grounding>")
end

function TestSuggest:testASecondManaSpringInTheGroupIsSpare()
	local changes = Fill(self, WILD_KING, {
		{ 1, water = "healingstream" },
		{ 1, water = "manaspring" },
		{ 1, water = "manaspring" },
	})
	lu.assertStrContains(changes, "manaspring>poisoncleansing")
	lu.assertNotStrContains(changes, "healingstream>", "not someone's own pick")

	changes = Fill(self, WILD_KING, { { 1, water = "healingstream" }, { 1, water = "manaspring" } })
	lu.assertStrContains(changes, "healingstream>poisoncleansing", "one Mana Spring is worth keeping")
end

function TestSuggest:testLeavesOwnChoiceAlone()
	local changes, unmet = Fill(self, BANDALAR, { { 1, air = "" } })
	lu.assertNotStrContains(changes, "natureresist", "not even for a counter")
	lu.assertStrContains(unmet, "natureresist")
	changes, unmet = Fill(self, AMETHRAX, { { 1, air = "", earth = "" } })
	lu.assertNotStrContains(changes, "strength", "nor for a basic totem")
	lu.assertStrContains(unmet, "strength")
	lu.assertStrContains((Fill(self, AMETHRAX, { { 1, air = "none" } })), "A ->windfury")
end

function TestSuggest:testTotemsToAvoidAreTakenAway()
	local changes = Fill(self, DECAY, {
		{ 1, water = "diseasecleansing" },
		{ 1, water = "manaspring" },
	})
	lu.assertStrContains(changes, "A diseasecleansing>-")
	changes = Fill(self, DECAY, { { 1, water = "diseasecleansing" } })
	lu.assertStrContains(changes, "A diseasecleansing>manaspring")
end

function TestSuggest:testRespectsWhatShamansCanDo()
	local changes, unmet = Fill(self, KATHRIS, {
		{ 1, known = { strength = true } },
		{ 2, offline = true },
		{ 3, locked = true },
	}, { 2, 4 })
	lu.assertEquals(changes, "A ->strength")
	lu.assertStrContains(unmet, "tremor1, tremor2, tremor3, tremor4")
end

function TestSuggest:testAGroupWithNobodyOnlineNeedsNothing()
	local _, unmet = Fill(self, KATHRIS, { { 1, earth = "tremor" }, { 1, earth = "strength" }, { 2, offline = true } })
	lu.assertNotStrContains(unmet, "tremor")
end

--- For any raid, the suggestions must be valid and complete: applying them and running Fill Gaps
-- again must suggest nothing more.
function TestSuggest:testRandomRaids()
	local ns = self.ns
	local isBasic = { windfury = true, flametongue = true, graceofair = true, strength = true }
	math.randomseed(tonumber(os.getenv("SEEDS") or "") or 7)
	local ids = {}
	for id in pairs(ns.Encounters.byId) do
		ids[#ids + 1] = id
	end
	table.sort(ids)
	for round = 1, tonumber(os.getenv("ROUNDS") or "") or 200 do
		local shamans = {}
		for index = 1, math.random(1, 7) do
			local entry = { math.random(1, 4), offline = index > 1 and math.random() < 0.1 }
			entry.locked = math.random() < 0.15 or math.random() < 0.3 and ns.Totems.ELEMENTS[math.random(4)] or nil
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
			context = context
				.. ("\n%s group %d%s%s: %s %s %s %s"):format(
					string.char(64 + index),
					entry[1],
					entry.offline and " offline" or "",
					entry.locked and " locked " .. tostring(entry.locked) or "",
					entry.air or "-",
					entry.earth or "-",
					entry.water or "-",
					entry.fire or "-"
				)
		end

		CheckBasicOnly(self, encounter, shamans, result.unmet, isBasic, context)

		local before = {}
		for index, advice in ipairs(ns.Encounters.Advice(encounter)) do
			before[index] = ns.Coverage.Check(advice.keys, result.roster, result.plan, result.known)
		end
		local slots, gained = {}, false -- gained: true if a basic totem was added
		for _, change in ipairs(result.changes) do
			local name = change.shaman.name
			gained = gained or isBasic[change.to] ~= nil
			lu.assertTrue(result.canEdit(name, change.element) and change.shaman.online, context)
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
			if advice.isEssential then
				local isCovered = after.state == "covered"
				lu.assertTrue(isCovered or before[index].state ~= "covered", context .. ": lost " .. advice.keys[1])
				-- A basic totem is missing only if every slot it could use has another basic totem. Flametongue
				-- is used only if the same is true for Windfury.
				local isFlametongue = isCovered and after.by[1].key == "flametongue"
				local isFixed = false -- true if it is in a slot the player can't change
				for _, entry in ipairs(after.by) do
					isFixed = isFixed or not result.canEdit(entry.shaman.name, ns.Totems.byKey[entry.key].element)
				end
				if not isCovered or isFlametongue and not isFixed then
					for _, member in ipairs(result.roster.shamans) do
						local name, totem = member.name, ns.Totems.byKey[advice.keys[1]]
						local choice = result.plan:Choice(name, totem.element)
						local isPossible = member.online
							and result.canEdit(name, totem.element)
							and choice ~= ""
							and (not result.known[name] or result.known[name][totem.key])
						lu.assertTrue(
							not isPossible or isBasic[choice] and choice ~= totem.key,
							context .. ": no " .. totem.key .. " from " .. name
						)
					end
				end
			elseif advice.spells and not advice.avoid and before[index].state == "covered" then
				lu.assertTrue(after.state == "covered" or gained, context .. ": lost " .. advice.keys[1])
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
			for _, entry in ipairs(flametongue.by) do
				lu.assertFalse(result.canEdit(entry.shaman.name, "fire"), context .. ": Windfury and Flametongue clash")
			end
		end
		local again = ns.Suggest.Fill(encounter, result.roster, result.plan, result.known, result.canEdit)
		local more = {}
		for index, change in ipairs(again) do
			more[index] = ("%s %s>%s"):format(change.shaman.name, change.from or "-", change.to or "-")
		end
		lu.assertEquals(table.concat(more, ", "), "", context .. "\nnot finished")
	end
end
