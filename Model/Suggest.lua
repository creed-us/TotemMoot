local _, ns = ...

--- Works out the changes offered by Fill gaps. This file makes no game calls.
--
-- The encounter's recommendations are turned into a list of needs. A raid-wide totem is one
-- need; a group-only totem is one need per raid group. A shaman can meet one need per element,
-- so assigning them is a bipartite matching problem. Needs that counter the boss are placed
-- first, and within those, needs that are already met. Placing a need can move an earlier one
-- to another shaman, but never leaves it unmet.
--
-- Slots set to Own choice are not changed.
--
-- Shamans are considered for a need in this order:
--   1. already has the totem
--   2. the slot is empty, or its totem is unlearned or one to avoid
--   3. has a second copy of a buff that another shaman covers
--   4. has a totem this encounter doesn't call for (only to counter the boss)
--   5. has a totem recommended on every encounter (only to counter the boss)
--
-- Within each step, shamans who follow group assignments are considered first.

local Suggest = {}
ns.Suggest = Suggest

local Coverage, Encounters, Totems = ns.Coverage, ns.Encounters, ns.Totems

local NO_ENCOUNTER = { counters = {} }

-- The cost of assigning a totem to a shaman, by the current contents of the slot. The values
-- follow the order above.
local HELD, EMPTY, SPARE, PICKED, USEFUL = 1, 2, 3, 4, 5

local function HasLearned(shaman, key, known)
	return not known[shaman.name] or known[shaman.name][key] or false
end

--- Turns recommendations into an array of needs: { key, element, group (nil if raid-wide),
-- isCounter }. `rejected` is the set of alternatives that may not be used.
local function ListNeeds(advice, roster, rejected)
	local groups, seen = {}, {}
	for _, member in pairs(roster.members) do
		if member.online and not seen[member.group] then
			seen[member.group] = true
			groups[#groups + 1] = member.group
		end
	end
	table.sort(groups)

	local needs = {}
	for _, entry in ipairs(advice) do
		if not entry.avoid then
			local key
			for _, alternative in ipairs(entry.keys) do
				key = key or not rejected[alternative] and alternative or nil
			end
			for _, group in ipairs(Encounters.IsPerGroup(entry) and groups or { false }) do
				needs[#needs + 1] = {
					key = key, element = Totems.byKey[key].element, group = group or nil,
					isCounter = entry.spells ~= nil,
				}
			end
		end
	end
	return needs
end

--- Assigns needs to shamans. Totems in `unwanted` are treated as an empty slot. Returns
-- taken[element][name] = need, the unmet needs, the number of counters met, and the number of
-- other needs met.
local function Match(needs, shamans, unwanted, context)
	local plan, known = context.plan, context.known
	local taken = { air = {}, earth = {}, water = {}, fire = {} }
	local wanted = {} -- [key] = true if the encounter calls for it
	for _, need in ipairs(needs) do
		wanted[need.key] = true
	end

	--- Returns the cost of assigning this need to this shaman, or nil if it isn't possible.
	local function Cost(need, shaman)
		if need.group and need.group ~= shaman.group or not HasLearned(shaman, need.key, known) then
			return nil
		end
		local current = plan:Totem(shaman.name, need.element)
		if current == need.key then
			return HELD
		elseif not context.canEdit(shaman.name)
			or plan:Choice(shaman.name, need.element) == ns.Assignments.OWN_CHOICE then
			return nil
		elseif not current or unwanted[current] or not HasLearned(shaman, current, known) then
			return EMPTY
		elseif wanted[current] then
			local isSpare, totem = false, Totems.byKey[current]
			for _, other in ipairs(totem.shared and shamans or {}) do
				isSpare = isSpare or other ~= shaman and HasLearned(other, current, known)
					and (totem.reach == "raid" or other.group == shaman.group)
					and plan:Totem(other.name, need.element) == current
			end
			-- Which copy stays is decided by the matching. The cost only sets the order in
			-- which shamans are tried.
			return isSpare and SPARE or USEFUL
		end
		return PICKED
	end

	--- Tries to place a need, moving others if necessary. `forCounter` is true when this serves
	-- a counter, including when another need is being moved to make room for one. Only then may
	-- a player's own pick be replaced. Once a slot has been taken, any need may use it.
	local function Place(need, visited, forCounter)
		local options, holders = {}, taken[need.element]
		for index, shaman in ipairs(shamans) do
			local cost = Cost(need, shaman)
			local mayTake = cost ~= PICKED or forCounter or holders[shaman.name] ~= nil
			if cost and mayTake and not visited[shaman.name] then
				if context.ignores and context.ignores(shaman.name) then
					cost = cost + 0.5
				end
				options[#options + 1] = { shaman = shaman, cost = cost, index = index }
			end
		end
		table.sort(options, function(a, b)
			if a.cost ~= b.cost then
				return a.cost < b.cost
			end
			return a.index < b.index
		end)
		for _, option in ipairs(options) do -- first, a shaman without a need for this element
			if not holders[option.shaman.name] then
				holders[option.shaman.name] = need
				return true
			end
		end
		for _, option in ipairs(options) do -- otherwise, a shaman whose need can move to someone else
			local name = option.shaman.name
			if not visited[name] then
				visited[name] = true
				if Place(holders[name], visited, forCounter) then
					holders[name] = need
					return true
				end
			end
		end
		return false
	end

	-- Counters go first. Within each kind, needs that are already met go first, so that they
	-- aren't given up for another need of the same kind.
	local ordered = {}
	for index, need in ipairs(needs) do
		local isHeld = false
		for _, shaman in ipairs(shamans) do
			isHeld = isHeld or Cost(need, shaman) == HELD
		end
		local rank = (need.isCounter and 0 or 2) + (isHeld and 0 or 1)
		ordered[index] = { need = need, rank = rank, index = index }
	end
	table.sort(ordered, function(a, b)
		if a.rank ~= b.rank then
			return a.rank < b.rank
		end
		return a.index < b.index
	end)

	local unmet, counters, others = {}, 0, 0
	for _, entry in ipairs(ordered) do
		local need = entry.need
		if not Place(need, {}, need.isCounter) then
			unmet[#unmet + 1] = need
		elseif need.isCounter then
			counters = counters + 1
		else
			others = others + 1
		end
	end
	return taken, unmet, counters, others
end

--- Runs the matching once with Windfury and once with Flametongue, and returns the better
-- result: `taken`, `unmet`, and the set of totems to remove.
--
-- The totem already in use is kept, unless it has to make room for a counter or the other one
-- allows more counters. The one that isn't used is removed, because the two overwrite each
-- other. If neither is in use, Flametongue is chosen only when it meets more needs, which
-- happens when the Air slot is needed for something else.
local function Best(advice, roster, shamans, avoid, context)
	local alternatives = {}
	for _, entry in ipairs(advice) do
		if #entry.keys > 1 then
			alternatives = entry.keys
		end
	end

	local options = {}
	for index, key in ipairs(alternatives) do
		local option = { key = key, index = index }
		for _, shaman in ipairs(shamans) do
			if HasLearned(shaman, key, context.known)
				and context.plan:Totem(shaman.name, Totems.byKey[key].element) == key then
				option.inUse = true
				option.isLocked = option.isLocked or not context.canEdit(shaman.name)
			end
		end
		options[index] = option
	end
	table.sort(options, function(a, b)
		if a.isLocked ~= b.isLocked then
			return a.isLocked or false
		elseif a.inUse ~= b.inUse then
			return a.inUse or false
		end
		return a.index < b.index
	end)

	local best
	for _, option in ipairs(options) do
		local rejected, unwanted = {}, {}
		for key in pairs(avoid) do
			unwanted[key] = true
		end
		for _, key in ipairs(alternatives) do
			if key ~= option.key then
				rejected[key], unwanted[key] = true, true
			end
		end
		local taken, unmet, counters, others = Match(ListNeeds(advice, roster, rejected), shamans, unwanted, context)
		local isMet = true
		for _, need in ipairs(unmet) do
			isMet = isMet and need.key ~= option.key
		end
		if not best or counters > best.counters
			or counters == best.counters and others > best.others and not best.stays then
			best = {
				taken = taken, unmet = unmet, unwanted = unwanted, counters = counters, others = others,
				stays = option.inUse and isMet,
			}
		end
		if option.isLocked then
			break -- this one can't be removed, so the alternative would clash with it
		end
	end
	return best.taken, best.unmet, best.unwanted
end

--- Returns the suggested changes for an encounter from Data/Encounters.lua.
--
--   roster, plan, known  described at Group.Shown()
--   canEdit(name)        true if the player may change this shaman's totems
--   ignores(name)        optional; true if this shaman doesn't follow group assignments
--
-- Returns two arrays:
--   changes  { shaman, element, from, to }, sorted by shaman. `to` is nil to remove a totem
--   unmet    { key, group } for each need that can't be met
function Suggest.Fill(encounter, roster, plan, known, canEdit, ignores)
	local advice = Encounters.Advice(encounter)
	local context = { plan = plan, known = known, canEdit = canEdit, ignores = ignores }
	local shamans = {}
	for _, shaman in ipairs(roster.shamans) do
		if shaman.online then
			shamans[#shamans + 1] = shaman
		end
	end

	local taken, unmet, unwanted = Best(advice, roster, shamans, encounter.avoid or {}, context)

	local changes = {}
	for _, shaman in ipairs(shamans) do
		for _, element in ipairs(Totems.ELEMENTS) do
			local from = plan:Totem(shaman.name, element)
			local need = taken[element][shaman.name]
			if need and need.key ~= from then
				changes[#changes + 1] = { shaman = shaman, element = element, from = from, to = need.key }
			elseif not need and from and unwanted[from] and canEdit(shaman.name) then
				changes[#changes + 1] = { shaman = shaman, element = element, from = from }
			end
		end
	end
	return changes, unmet
end

--- Returns the recommended totems that nobody is assigned although a shaman could be, as an
-- array of { key, groups }. `groups` lists the raid groups that lack a group-only totem, and is
-- empty for a raid-wide one. If `encounter` is nil, only the totems recommended on every
-- encounter are checked. If `essentialsOnly` is true, only the basic totems are. The other
-- parameters are described at Suggest.Fill.
function Suggest.Missing(encounter, roster, plan, known, essentialsOnly)
	encounter = encounter or NO_ENCOUNTER
	local _, unmet = Suggest.Fill(encounter, roster, plan, known, function()
		return true
	end)
	local impossible = {}
	for _, need in ipairs(unmet) do
		impossible[need.key .. (need.group or "")] = true
	end

	local missing = {}
	for _, advice in ipairs(Encounters.Advice(encounter)) do
		local isChecked = not advice.avoid and (advice.isEssential or not essentialsOnly)
		local coverage = isChecked and Coverage.Check(advice.keys, roster, plan, known)
		if coverage and coverage.state ~= "covered" then
			local groups, isPossible = {}, true
			if Encounters.IsPerGroup(advice) then
				for _, group in ipairs(coverage.open) do
					if not impossible[advice.keys[1] .. group] then
						groups[#groups + 1] = group
					end
				end
				isPossible = #groups > 0
			else
				for _, key in ipairs(advice.keys) do
					isPossible = isPossible and not impossible[key]
				end
			end
			if isPossible then
				missing[#missing + 1] = { key = advice.keys[1], groups = groups }
			end
		end
	end
	return missing
end
