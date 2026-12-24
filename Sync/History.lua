local _, ns = ...

--- Undoes and redoes the player's changes on the Moot Board, and saves totem sets that can be
-- restored.
--
-- Undo reverses the player's own last change, one step at a time, and Redo makes it again. A slot
-- that someone else has changed or locked since then is left alone. A new change discards what could be redone.
--
-- A totem set is a copy of the whole plan. One is saved when an encounter starts and when the player
-- closes the board. Restoring a set brings back a plan that someone else has changed. Like any other
-- change, all of these only affect shamans the player may edit, and restoring can be undone.
--
-- Sets are saved for each character, survive /reload, and are discarded when the player leaves the
-- group. They aren't shared.

local History = {}
ns.History = History

local Assignments, Encounters, Group = ns.Assignments, ns.Encounters, ns.Group
local ELEMENTS = ns.Totems.ELEMENTS

local MAX_STEPS = 20
local MAX_SAVES = 3 -- of each kind

-------------------------------------------------------------------------------
-- Undo and redo
-------------------------------------------------------------------------------

--- Records a new change to `group`: an array of { name, element, from, to } with a `label`. Called by
-- Group.EditAll.
function History.Add(group, step)
	group.steps, group.undone = group.steps or {}, nil
	table.insert(group.steps, step)
	if #group.steps > MAX_STEPS then
		table.remove(group.steps, 1)
	end
end

--- Finds the last step that can still be undone, or redone if `isRedo` is true. Returns its position
-- in group.steps or group.undone, and a copy of it with only the slots that would change. Returns nil
-- if there is none.
local function Last(group, isRedo)
	local steps = group[isRedo and "undone" or "steps"] or {}
	for index = #steps, 1, -1 do
		local step = { label = steps[index].label }
		for _, change in ipairs(steps[index]) do
			if
				change.from ~= change.to
				and Group.CanAssign(change.name, change.element)
				and group.plan:Choice(change.name, change.element) == (isRedo and change.from or change.to)
			then
				step[#step + 1] = change
			end
		end
		if #step > 0 then
			return index, step
		end
	end
	return nil
end

--- Undoes or redoes one step and moves it to the other list. Later steps in the same list are dropped,
-- because none of their slots can be changed anymore. Returns false if there is no such step.
local function Move(isRedo)
	local group = Group.Shown()
	local index, step = Last(group, isRedo)
	if not index or not step then
		return false
	end
	group.steps, group.undone = group.steps or {}, group.undone or {}
	local source, target = group.steps, group.undone
	if isRedo then
		source, target = target, source
	end
	for position = #source, index, -1 do
		table.remove(source, position)
	end
	table.insert(target, step)

	local edits = {}
	for position, change in ipairs(step) do
		edits[position] = { name = change.name, element = change.element, key = isRedo and change.to or change.from }
	end
	return Group.EditAll(edits)
end

--- Returns the label of the change that Undo would reverse, or nil if there is none.
function History.UndoLabel()
	local _, step = Last(Group.Shown())
	return step and step.label
end

--- Returns the label of the change that Redo would make again, or nil if there is none.
function History.RedoLabel()
	local _, step = Last(Group.Shown(), true)
	return step and step.label
end

--- Reverses the player's last change. Returns false if there is nothing to undo.
function History.Undo()
	return Move(false)
end

--- Makes the change again that was undone last. Returns false if there is nothing to redo.
function History.Redo()
	return Move(true)
end

-------------------------------------------------------------------------------
-- Saved totem sets
-------------------------------------------------------------------------------

--- Returns a copy of the plan as [shaman] = { [element] = choice }, and whether any slot is set.
local function Copy(group)
	local rows, hasTotems = {}, false
	for _, shaman in ipairs(group.roster.shamans) do
		local row = {}
		for _, element in ipairs(ELEMENTS) do
			row[element] = group.plan:Choice(shaman.name, element)
			hasTotems = hasTotems or row[element] ~= Assignments.CLEARED
		end
		rows[shaman.name] = row
	end
	return rows, hasTotems
end

local function IsSame(a, b)
	for name, row in pairs(a) do
		for _, element in ipairs(ELEMENTS) do
			if not b[name] or b[name][element] ~= row[element] then
				return false
			end
		end
	end
	for name in pairs(b) do
		if not a[name] then
			return false
		end
	end
	return true
end

--- Saves the real group's plan. `kind` is "encounter" or "closed". If the last set of this kind is
-- the same, it is replaced, so that several attempts with the same totems use up only one place.
local function Save(kind, name)
	local group = Group.Live()
	local rows, hasTotems = Copy(group)
	if not group.roster.inGroup or not hasTotems then
		return
	end

	local kept, count = { { kind = kind, name = name, at = GetServerTime(), rows = rows } }, 1
	for _, save in ipairs(ns.Settings.character.group.saves) do -- the latest is first
		if save.kind ~= kind then
			kept[#kept + 1] = save
		elseif count < MAX_SAVES and not (count == 1 and IsSame(save.rows, rows)) then
			count = count + 1
			kept[#kept + 1] = save
		end
	end
	ns.Settings.character.group.saves = kept
end

--- Call when the player closes the Moot Board.
function History.OnBoardClosed()
	if not Group.IsPreview() then
		Save("closed")
	end
end

--- Returns the saved sets, latest first: an array of { kind, name, at, rows }. `kind` is "encounter"
-- or "closed", and `name` is the encounter's name. The example raid has none.
function History.Saves()
	return Group.IsPreview() and {} or ns.Settings.character.group.saves
end

--- Returns the edits that restore a set, for Group.EditAll. Shamans who joined after it was saved are
-- left out.
function History.Changes(save)
	local group, edits = Group.Shown(), {}
	for _, shaman in ipairs(group.roster.shamans) do
		local row = save.rows[shaman.name]
		for _, element in ipairs(row and ELEMENTS or {}) do
			local isDifferent = row and group.plan:Choice(shaman.name, element) ~= row[element]
			if isDifferent and Group.CanAssign(shaman.name, element) then
				edits[#edits + 1] = { name = shaman.name, element = element, key = row[element] }
			end
		end
	end
	return edits
end

function History.Restore(save)
	return Group.EditAll(History.Changes(save), ns.L.RESTORE)
end

--- Call at login.
function History.Start()
	ns.Events.On("ENCOUNTER_START", function(_, id, name)
		if issecretvalue(id) or issecretvalue(name) then
			id, name = nil, nil
		end
		local encounter = id and Encounters.byId[id]
		Save("encounter", encounter and encounter.name or name)
	end)
end
