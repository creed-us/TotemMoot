local _, ns = ...

--- Suggests assignments that fill an encounter's gaps. No game calls.
--
-- What the encounter calls for is turned into needs, one at a time: a raid-wide totem is one
-- need, and a group-only totem is one need for each raid group. Within an element a shaman can
-- meet one need, so this is a matching problem. Counters go first, and within that whatever is
-- already in place. Each need may move an earlier one to another shaman, but never drops it.
--
-- A slot left to the shaman on purpose is never touched.
--
-- What we change, in order of preference:
--   1. nothing: a shaman who already has the totem keeps it
--   2. an empty slot, or one whose totem does nothing useful (unlearned, to be avoided)
--   3. a second copy of a buff that another shaman already covers
--   4. a totem someone picked that this encounter doesn't call for, only to counter the boss
--   5. a totem that is good on any encounter, only to counter the boss

local Suggest = {}
ns.Suggest = Suggest

local Encounters, Totems = ns.Encounters, ns.Totems

-- The cost of giving a shaman a totem, by what is in the slot now. In the order above.
local HELD, EMPTY, SPARE, PICKED, USEFUL = 1, 2, 3, 4, 5

local function HasLearned(shaman, key, known)
	return not known[shaman.name] or known[shaman.name][key] or false
end

--- Splits advice into needs: { key, element, group (nil if raid-wide), isCounter }.
-- `rejected` is the set of alternatives not to use.
local function ListNeeds(advice, roster, rejected)
	local groups, seen = {}, {}
	for _, member in pairs(roster.members) do
		if not seen[member.group] then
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

--- Matches needs to shamans. Returns taken[element][name] = need, the unmet needs, and how
-- many counters and other needs were met. `unwanted` totems count as an empty slot.
local function Match(needs, shamans, unwanted, context)
	local plan, known = context.plan, context.known
	local taken = { air = {}, earth = {}, water = {}, fire = {} }
	local wanted = {} -- [key] = true: called for on this encounter
	for _, need in ipairs(needs) do
		wanted[need.key] = true
	end

	--- What it costs to give this need to this shaman, or nil if we can't.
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
			-- Matching works out who really keeps it. This only sets who is asked first.
			return isSpare and SPARE or USEFUL
		end
		return PICKED
	end

	--- `forCounter` is whether this is for the sake of a counter, also when moving another need
	-- out of the way. Only that may cost someone their own pick. Once it has, the slot is open
	-- to any need.
	local function Place(need, visited, forCounter)
		local options, holders = {}, taken[need.element]
		for index, shaman in ipairs(shamans) do
			local cost = Cost(need, shaman)
			local mayTake = cost ~= PICKED or forCounter or holders[shaman.name] ~= nil
			if cost and mayTake and not visited[shaman.name] then
				options[#options + 1] = { shaman = shaman, cost = cost, index = index }
			end
		end
		table.sort(options, function(a, b)
			if a.cost ~= b.cost then
				return a.cost < b.cost
			end
			return a.index < b.index
		end)
		for _, option in ipairs(options) do -- someone who isn't needed elsewhere
			if not holders[option.shaman.name] then
				holders[option.shaman.name] = need
				return true
			end
		end
		for _, option in ipairs(options) do -- or someone whose need can move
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

	-- Counters first. Within each kind, start with what somebody already has, so it's never
	-- given up for something no better.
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

--- Matches with each alternative, Windfury and Flametongue, and returns the better result:
-- taken, unmet, and the set of totems to take away.
--
-- The one in use stays unless it has to give way to a counter, or using the other one means
-- more counters. They replace each other, so the one we don't use is unwanted. With neither
-- in use, Flametongue wins only if it covers more, by leaving the Air totem free.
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
			break -- we can't take it away, so the other one would only clash with it
		end
	end
	return best.taken, best.unmet, best.unwanted
end

--- `encounter` is from Data/Encounters.lua. `roster`, `plan` and `known` are as in
-- Group.Shown(). `canEdit(name)` says whose totems we may change.
--
-- Returns two arrays:
--   changes  { shaman, element, from, to }, by shaman. `to` is nil to take a totem away.
--   unmet    { key, group } for what still can't be covered
function Suggest.Fill(encounter, roster, plan, known, canEdit)
	local advice = Encounters.Advice(encounter)
	local context = { plan = plan, known = known, canEdit = canEdit }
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
