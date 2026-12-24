local _, ns = ...

--- The group's plan: the totem assigned to each shaman, who assigned it and when.
--
-- This file makes no game calls. Changes are merged by the same rules on every client, so all
-- clients end up with the same plan regardless of the order in which changes arrive.
--
-- rows[shaman][element] = { totem = key, by = editor, at = server time }
--
-- `totem` is a totem key, OWN_CHOICE if the editor left the slot to the shaman, or CLEARED if
-- the slot was reset. A CLEARED cell means the same as no cell. It is stored so that an older
-- assignment arriving late can't undo the reset.
--
-- locks[shaman][element] = totem key or OWN_CHOICE
--
-- A shaman can lock a slot. It then has the choice in `locks`, whatever `rows` says. Only the shaman's own
-- client shares its locks, so there is nothing to merge. An assignment that was made before the slot was
-- locked is kept in `rows` and shows again when it is unlocked.

local Assignments = {}
ns.Assignments = Assignments
Assignments.__index = Assignments

Assignments.OWN_CHOICE = ""
Assignments.CLEARED = "none"

--- `rows` is used directly, not copied. Pass a saved table to keep the saved data up to date.
function Assignments.New(rows)
	return setmetatable({ rows = rows or {}, locks = {} }, Assignments)
end

--- Sets a shaman's locked slots: [element] = totem key or OWN_CHOICE, or nil for none.
function Assignments:SetLocks(name, choices)
	self.locks[name] = choices
end

function Assignments:IsLocked(name, element)
	local choices = self.locks[name]
	return choices ~= nil and choices[element] ~= nil
end

--- Returns the last assignment made in a slot, even if the shaman has locked it since.
function Assignments:Cell(name, element)
	local row = self.rows[name]
	return row and row[element]
end

--- Returns the totem key, OWN_CHOICE, or CLEARED if the slot isn't set.
function Assignments:Choice(name, element)
	if self:IsLocked(name, element) then
		return self.locks[name][element]
	end
	local cell = self:Cell(name, element)
	return cell and cell.totem or Assignments.CLEARED
end

--- Returns the assigned totem key, or nil for Own Choice and for slots that aren't set.
function Assignments:Totem(name, element)
	local choice = self:Choice(name, element)
	if choice ~= Assignments.OWN_CHOICE and choice ~= Assignments.CLEARED then
		return choice
	end
	return nil
end

--- True if cell `a` replaces cell `b`. The later change wins. If both were made in the same
-- second, the editor's name and then the totem key decide, so that every client keeps the same
-- one.
function Assignments.IsNewer(a, b)
	if not b then
		return true
	elseif a.at ~= b.at then
		return a.at > b.at
	elseif a.by ~= b.by then
		return a.by > b.by
	end
	return a.totem > b.totem
end

local function Store(self, name, element, cell)
	self.rows[name] = self.rows[name] or {}
	self.rows[name][element] = cell
end

--- Records a change made on this client. `choice` is a totem key, OWN_CHOICE or CLEARED; nil is
-- the same as CLEARED. Returns false if the slot already had that value, in which case the
-- original editor and time are kept, unless `takesOver` is true.
function Assignments:Set(name, element, choice, by, now, takesOver)
	choice = choice or Assignments.CLEARED
	if self:Choice(name, element) == choice and not takesOver then
		return false
	end
	local previous = self:Cell(name, element)
	Store(self, name, element, {
		totem = choice,
		by = by,
		-- Must be later than the cell it replaces, even if that editor's clock was ahead of
		-- ours.
		at = previous and math.max(now, previous.at + 1) or now,
	})
	return true
end

--- Merges a cell received from another client. Returns true if it replaced ours.
function Assignments:Merge(name, element, cell)
	if not Assignments.IsNewer(cell, self:Cell(name, element)) then
		return false
	end
	Store(self, name, element, { totem = cell.totem, by = cell.by, at = cell.at })
	return true
end

function Assignments:Clear()
	for name in pairs(self.rows) do
		self.rows[name] = nil
	end
	self.locks = {}
end
