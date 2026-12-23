local _, ns = ...

--- The player's choices: which totems, in what order, and what the addon may manage.
--
-- Only reads and writes settings. Callers ask ns.Apply to act on a change.

local Loadout = {}
ns.Loadout = Loadout

local Totems = ns.Totems

--- Every macro the addon can manage. Each is opted into separately.
Loadout.MACRO_KINDS = { "sequence", "air", "earth", "water", "fire" }

local function Saved()
	return ns.Settings.character
end

--- Elements in the player's chosen order.
function Loadout.Order()
	return Saved().order
end

--- Moves the element at position `from` to position `to`.
function Loadout.Move(from, to)
	local order = Saved().order
	if from ~= to and order[from] and order[to] then
		table.insert(order, to, table.remove(order, from))
	end
end

--- The player's own choice of totem, or nil for no preference.
function Loadout.Pick(element)
	local key = Saved().picks[element]
	return Totems.byKey[key] and key -- a saved totem may since have been dropped from the addon
end

function Loadout.SetPick(element, key)
	assert(key == nil or Totems.byKey[key].element == element, "totem is from another element")
	Saved().picks[element] = key
end

function Loadout.FollowsGroup()
	return Saved().followGroup
end

function Loadout.SetFollowsGroup(follows)
	Saved().followGroup = follows
end

--- The totem to use now, and who assigned it when that came from the group. An element the
-- group left unset uses the player's own pick.
function Loadout.Current(element)
	if Loadout.FollowsGroup() then
		local key, by = ns.Group.MyAssignment(element)
		if key then
			return key, by
		end
	end
	return Loadout.Pick(element)
end

--- The totem to use now, if this character can cast it. Otherwise nil and why:
-- "nopick" or "unknown".
function Loadout.Castable(element)
	local key = Loadout.Current(element)
	if not key then
		return nil, "nopick"
	end
	if not ns.Spells.IsKnown(key) then
		return nil, "unknown"
	end
	return key
end

function Loadout.IsManaged(kind)
	return Saved().manage[kind] == true
end

function Loadout.SetManaged(kind, managed)
	Saved().manage[kind] = managed and true or nil
end

function Loadout.IsInSequence(element)
	return not Saved().notInSequence[element]
end

function Loadout.SetInSequence(element, included)
	Saved().notInSequence[element] = not included or nil
end

function Loadout.SequenceReset()
	return Saved().sequenceReset
end

function Loadout.SetSequenceReset(reset)
	Saved().sequenceReset = reset
end

--- The totems the sequence macro should cast, in order.
function Loadout.SequenceKeys()
	local keys = {}
	for _, element in ipairs(Loadout.Order()) do
		local key = Loadout.IsInSequence(element) and Loadout.Castable(element)
		if key then
			keys[#keys + 1] = key
		end
	end
	return keys
end

--- Which Call spell the addon may fill: 1 Elements, 2 Ancestors, 3 Spirits, 0 none.
function Loadout.CallPage()
	return Saved().call.page
end

function Loadout.SetCallPage(page)
	Saved().call.page = page
end

--- True when the player has opted into anything at all.
function Loadout.ManagesAnything()
	return next(Saved().manage) ~= nil or Saved().call.page > 0
end
