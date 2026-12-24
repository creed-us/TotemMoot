local _, ns = ...

--- The player's own settings: preferred totems, their order, and what the addon manages.
--
-- This file only reads and writes settings. Call ns.Apply.Request() after a change to act on
-- it.

local Loadout = {}
ns.Loadout = Loadout

local Totems = ns.Totems

--- The macros the addon can manage. Each one is turned on separately.
Loadout.MACRO_KINDS = { "sequence", "air", "earth", "water", "fire" }

local function Saved()
	return ns.Settings.character
end

--- Returns the elements in the player's order.
function Loadout.Order()
	return Saved().order
end

--- Moves an element from position `from` to position `to`.
function Loadout.Move(from, to)
	local order = Saved().order
	if from ~= to and order[from] and order[to] then
		table.insert(order, to, table.remove(order, from))
	end
end

--- Returns the player's preferred totem, or nil for no preference.
function Loadout.Pick(element)
	local key = Saved().picks[element]
	return Totems.byKey[key] and key -- the saved key may belong to a totem that has been removed from the addon
end

function Loadout.SetPick(element, key)
	assert(key == nil or Totems.byKey[key].element == element, "totem is from another element")
	Saved().picks[element] = key
end

--- True if the player always uses their own preference for an element. The group sees locked elements, so
-- change locks and preferences with Group.SetMyLock and Group.SetMyPick, which also share them.
function Loadout.IsLocked(element)
	return Saved().locked[element] == true
end

function Loadout.SetLocked(element, isLocked)
	Saved().locked[element] = isLocked and true or nil
end

--- Returns what the group sees in the player's locked slots: [element] = totem key, or OWN_CHOICE if the
-- player has no preference.
function Loadout.LockedChoices()
	local choices = {}
	for _, element in ipairs(Totems.ELEMENTS) do
		if Loadout.IsLocked(element) then
			choices[element] = Loadout.Pick(element) or ns.Assignments.OWN_CHOICE
		end
	end
	return choices
end

--- Returns the totem in use for an element, and the name of whoever assigned it if it came from
-- the group. The player's own preference is used if the element is locked or nobody they follow has
-- assigned one.
function Loadout.Current(element)
	local key, by = ns.Group.MyFollowedAssignment(element)
	if key then
		return key, by
	end
	return Loadout.Pick(element)
end

--- Returns the totem in use if this character can cast it. Otherwise returns nil and the reason,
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

--- Returns the totems in the sequence macro, in casting order.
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

--- The Call spell the addon manages: 1 Elements, 2 Ancestors, 3 Spirits, 0 none.
function Loadout.CallPage()
	return Saved().call.page
end

function Loadout.SetCallPage(page)
	Saved().call.page = page
end

--- True if the player has turned on any macro or Call.
function Loadout.ManagesAnything()
	return next(Saved().manage) ~= nil or Saved().call.page > 0
end
