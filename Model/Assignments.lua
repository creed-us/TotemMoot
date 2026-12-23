local _, ns = ...

--- The shared plan: which totem each shaman was given, who chose it and when.
--
-- No game calls. Every client merges the same way, so once they have seen the same changes
-- they agree, whatever order those arrived in.
--
-- rows[shaman][element] = { totem = key, by = editor, at = server time }
-- `totem` can also be OWN_CHOICE, when an editor left it to the shaman on purpose, or CLEARED,
-- when a choice was taken back. Cleared is kept, not deleted, so that an older choice
-- arriving late can't come back. It means the same as having no cell: nobody has decided.

local Assignments = {}
ns.Assignments = Assignments
Assignments.__index = Assignments

Assignments.OWN_CHOICE = ""
Assignments.CLEARED = "none"

--- `rows` is used directly, so passing a saved table keeps it up to date.
function Assignments.New(rows)
	return setmetatable({ rows = rows or {} }, Assignments)
end

function Assignments:Cell(name, element)
	local row = self.rows[name]
	return row and row[element]
end

--- What was decided: a totem key, OWN_CHOICE, or CLEARED when nothing was.
function Assignments:Choice(name, element)
	local cell = self:Cell(name, element)
	return cell and cell.totem or Assignments.CLEARED
end

--- The assigned totem key, or nil when there is none, for whichever reason.
function Assignments:Totem(name, element)
	local choice = self:Choice(name, element)
	if choice ~= Assignments.OWN_CHOICE and choice ~= Assignments.CLEARED then
		return choice
	end
	return nil
end

--- True if `a` should replace `b`. The later change wins. Two in the same second are
-- settled by name, then totem, purely so every client picks the same one.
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

--- Records a choice made on this client: a totem key, OWN_CHOICE, or CLEARED, which is also
-- what nil means. Returns false if that is already the choice, so clicking it again doesn't
-- take over the credit.
function Assignments:Set(name, element, choice, by, now)
	choice = choice or Assignments.CLEARED
	if self:Choice(name, element) == choice then
		return false
	end
	local previous = self:Cell(name, element)
	Store(self, name, element, {
		totem = choice,
		by = by,
		-- Always later than what it replaces, even if that client's clock is a little ahead.
		at = previous and math.max(now, previous.at + 1) or now,
	})
	return true
end

--- Takes in a cell from another client. Returns true if it replaced ours.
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
end
