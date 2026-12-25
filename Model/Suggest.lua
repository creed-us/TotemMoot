local _, ns = ...

--- Works out the changes offered by Auto Fill. This file makes no game calls.
--
-- The encounter's recommendations are turned into a list of needs. A raid-wide totem is one
-- need; a group-only totem is one need per raid group. A shaman can meet one need per element,
-- so assigning them is a bipartite matching problem. The basic totems are placed first, then the
-- totems that counter the boss, then the rest. Within each of these, needs that are already met go
-- first. Placing a need can move an earlier one to another shaman, but never leaves it unmet.
--
-- Slots set to Own Choice are not changed. Totems in slots that can't be changed stay, and count for the
-- needs they meet.
--
-- If only the basic totems are filled, other recommended totems are kept where they are when there
-- is room for them, but aren't added or moved.
--
-- Shamans are considered for a need in this order:
--   1. already has the totem
--   2. the slot is empty, or its totem is unlearned or one to avoid
--   3. has a buff that someone else covers too
--   4. has a totem this encounter doesn't call for (only for basic totems and counters)
--   5. has another recommended totem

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
-- isEssential, isCounter }. `rejected` is the set of alternatives that may not be used. Totems in `covers`
-- aren't needed.
local function ListNeeds(advice, roster, rejected, covers)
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
		if not entry.avoid and not covers[entry.keys[1]] then
			local key
			for _, alternative in ipairs(entry.keys) do
				key = key or not rejected[alternative] and alternative or nil
			end
			for _, group in ipairs(Encounters.IsPerGroup(entry) and groups or { false }) do
				needs[#needs + 1] = {
					key = key,
					element = Totems.byKey[key].element,
					group = group or nil,
					isEssential = entry.isEssential,
					isCounter = entry.spells ~= nil,
				}
			end
		end
	end
	return needs
end

--- Assigns needs to shamans. Totems in `unwanted` are treated as an empty slot. Returns
-- taken[element][name] = need, and the unmet needs.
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
		elseif context.essentialsOnly and not need.isEssential then
			return nil
		elseif
			not context.canEdit(shaman.name, need.element)
			or plan:Choice(shaman.name, need.element) == ns.Assignments.OWN_CHOICE
		then
			return nil
		elseif not current or unwanted[current] or not HasLearned(shaman, current, known) then
			return EMPTY
		elseif context.covers[current] then
			return SPARE
		elseif wanted[current] then
			local isSpare, totem = false, Totems.byKey[current]
			for _, other in ipairs(totem.shared and shamans or {}) do
				isSpare = isSpare
					or other ~= shaman
						and HasLearned(other, current, known)
						and (totem.reach == "raid" or other.group == shaman.group)
						and plan:Totem(other.name, need.element) == current
			end
			-- Which copy stays is decided by the matching. The cost only sets the order in
			-- which shamans are tried.
			return isSpare and SPARE or USEFUL
		end
		return PICKED
	end

	--- Tries to place a need, moving others if necessary. `isImportant` is true when this serves a
	-- basic totem or a counter, including when another need is being moved to make room for one.
	-- Only then may a player's own pick be replaced. Once a slot has been taken, any need may use
	-- it.
	local function Place(need, visited, isImportant)
		local options, holders = {}, taken[need.element]
		for index, shaman in ipairs(shamans) do
			local cost = Cost(need, shaman)
			local mayTake = cost ~= PICKED or isImportant or holders[shaman.name] ~= nil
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
				if Place(holders[name], visited, isImportant) then
					holders[name] = need
					return true
				end
			end
		end
		return false
	end

	-- Within each kind, needs that are already met go first, so that they aren't given up for another
	-- need of the same kind.
	local ordered = {}
	for index, need in ipairs(needs) do
		local isHeld = false
		for _, shaman in ipairs(shamans) do
			isHeld = isHeld or Cost(need, shaman) == HELD
		end
		local rank = (need.isEssential and 0 or need.isCounter and 2 or 4) + (isHeld and 0 or 1)
		ordered[index] = { need = need, rank = rank, index = index }
	end
	table.sort(ordered, function(a, b)
		if a.rank ~= b.rank then
			return a.rank < b.rank
		end
		return a.index < b.index
	end)

	local unmet = {}
	for _, entry in ipairs(ordered) do
		local need = entry.need
		local isPlaced = Place(need, {}, need.isEssential or need.isCounter)
		if not isPlaced and (need.isEssential or not context.essentialsOnly) then
			unmet[#unmet + 1] = need
		end
	end
	return taken, unmet
end

--- Returns the alternative that has to be used because of the totems already assigned, or nil. The
-- preferred one is never given up. Another one is kept if it is in a slot that can't be changed, because the
-- preferred one would clash with it.
local function FixedAlternative(alternatives, shamans, context)
	for index, key in ipairs(alternatives) do
		local element = Totems.byKey[key].element
		for _, shaman in ipairs(shamans) do
			if
				(index == 1 or not context.canEdit(shaman.name, element))
				and HasLearned(shaman, key, context.known)
				and context.plan:Totem(shaman.name, element) == key
			then
				return key
			end
		end
	end
	return nil
end

--- Runs the matching with Windfury. If nobody can place it, tries Flametongue. Returns `taken`,
-- `unmet`, and the set of totems to remove. The one that isn't used is removed, because the two
-- overwrite each other.
local function Best(advice, roster, shamans, avoid, context)
	local alternatives = {}
	for _, entry in ipairs(advice) do
		if #entry.keys > 1 then
			alternatives = entry.keys -- in order of preference
		end
	end

	--- Runs the matching with one of the alternatives. The fourth value is true if it was placed.
	local function Try(chosen)
		local rejected, unwanted = {}, {}
		for key in pairs(avoid) do
			unwanted[key] = true
		end
		for _, key in ipairs(alternatives) do
			if key ~= chosen then
				rejected[key], unwanted[key] = true, true
			end
		end
		local taken, unmet = Match(ListNeeds(advice, roster, rejected, context.covers), shamans, unwanted, context)
		local isPlaced = true
		for _, need in ipairs(unmet) do
			isPlaced = isPlaced and need.key ~= chosen
		end
		return taken, unmet, unwanted, isPlaced
	end

	local fixed = FixedAlternative(alternatives, shamans, context)
	for _, key in ipairs(fixed and {} or alternatives) do
		local taken, unmet, unwanted, isPlaced = Try(key)
		if isPlaced then
			return taken, unmet, unwanted
		end
	end
	local taken, unmet, unwanted = Try(fixed or alternatives[1])
	return taken, unmet, unwanted
end

--- Returns the suggested changes for an encounter from Data/Encounters.lua. If `encounter` is nil,
-- only the basic totems are filled.
--
--   roster, plan, known     described at Group.Shown()
--   canEdit(name, element)  true if this slot may be changed
--   essentialsOnly          optional; true to fill only the basic totems
--   covers                  optional; the Paladins and Hunters who cover a totem, see Covers.Find
--
-- Returns two arrays:
--   changes  { shaman, element, from, to }, sorted by shaman. `to` is nil to remove a totem
--   unmet    { key, group } for each need that can't be met
function Suggest.Fill(encounter, roster, plan, known, canEdit, essentialsOnly, covers)
	local advice = Encounters.Advice(encounter)
	local context = {
		plan = plan,
		known = known,
		canEdit = canEdit,
		essentialsOnly = essentialsOnly,
		covers = covers or {},
	}
	local shamans = {}
	for _, shaman in ipairs(roster.shamans) do
		if shaman.online then
			shamans[#shamans + 1] = shaman
		end
	end

	local avoid = encounter and not essentialsOnly and encounter.avoid or {}
	local taken, unmet, unwanted = Best(advice, roster, shamans, avoid, context)

	local changes = {}
	for _, shaman in ipairs(shamans) do
		for _, element in ipairs(Totems.ELEMENTS) do
			local from = plan:Totem(shaman.name, element)
			local need = taken[element][shaman.name]
			if need and need.key ~= from then
				changes[#changes + 1] = { shaman = shaman, element = element, from = from, to = need.key }
			elseif not need and from and unwanted[from] and canEdit(shaman.name, element) then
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
function Suggest.Missing(encounter, roster, plan, known, essentialsOnly, covers)
	encounter = encounter or NO_ENCOUNTER
	local _, unmet = Suggest.Fill(encounter, roster, plan, known, function()
		return true
	end, nil, covers)
	local impossible = {}
	for _, need in ipairs(unmet) do
		impossible[need.key .. (need.group or "")] = true
	end

	local missing = {}
	for _, advice in ipairs(Encounters.Advice(encounter)) do
		local isChecked = not advice.avoid and (advice.isEssential or not essentialsOnly)
		local coverage = isChecked and Coverage.Check(advice.keys, roster, plan, known, covers)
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
