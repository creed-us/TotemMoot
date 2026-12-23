local _, ns = ...

--- Puts the player's totems into the one Call spell they opted into, if any.
--
-- We remember `previous` (what was in each slot before us) and `written` (what we put
-- there). Turning this off, or choosing another Call, puts the previous totems back,
-- except in slots the player has changed since.

local CallWriter = {}
ns.CallWriter = CallWriter

local Totems = ns.Totems

--- Call of the Elements, Ancestors and Spirits.
CallWriter.SPELLS = { 66842, 66843, 66844 }

local BUTTONS_PER_BAR = 12
local SLOTS_PER_PAGE = 4
local EMPTY = 0 -- writing spell 0 clears a slot, as the game's own totem flyout does

local function Saved()
	return ns.Settings.character.call
end

local function Action(page, element)
	return (C_ActionBar.GetMultiCastBarIndex() - 1) * BUTTONS_PER_BAR
		+ (page - 1) * SLOTS_PER_PAGE
		+ Totems.SLOT[element]
end

--- Spell in a slot, EMPTY, or nil when the game won't say.
local function Read(page, element)
	local kind, id = GetActionInfo(Action(page, element))
	if issecretvalue(kind) or issecretvalue(id) then
		return nil
	end
	return kind == "spell" and id or EMPTY
end

local function Restore(page, element)
	local saved = Saved()
	local written, previous = saved.written[element], saved.previous[element]
	if written and previous and Read(page, element) == written then
		SetMultiCastSpell(Action(page, element), previous)
	end
	saved.written[element], saved.previous[element] = nil, nil
end

function CallWriter.IsKnown(page)
	return C_SpellBook.IsSpellKnown(CallWriter.SPELLS[page])
end

--- What is going on with one element of the chosen Call:
--   off, nopick, unknown
--   notallowed  the game doesn't accept this totem in a Call
--   ok
--   pending     will be written at the next opportunity
--   changed     the player has since put something else in the slot
-- Also returns the spell ID it should hold, when there is one.
function CallWriter.State(element)
	local saved = Saved()
	if saved.page == 0 then
		return "off"
	end

	local key, reason = ns.Loadout.Castable(element)
	if not key then
		return reason
	end
	local spell = ns.Spells.CallSpell(key)
	if not spell then
		return "notallowed"
	end
	if saved.active ~= saved.page or saved.written[element] ~= spell then
		return "pending", spell
	end
	return Read(saved.page, element) == spell and "ok" or "changed", spell
end

--- Brings the chosen Call up to date.
-- Only call through ns.Apply, which waits for combat to end.
function CallWriter.Sync()
	local saved = Saved()

	if saved.active and saved.active ~= saved.page then
		for _, element in ipairs(Totems.ELEMENTS) do
			Restore(saved.active, element)
		end
		saved.active = nil
	end
	if saved.page == 0 or not CallWriter.IsKnown(saved.page) then
		return
	end

	for _, element in ipairs(Totems.ELEMENTS) do
		local state, spell = CallWriter.State(element)
		if state == "nopick" then
			Restore(saved.page, element)
		elseif state == "pending" then
			local current = Read(saved.page, element)
			if current then
				-- Anything we didn't put there is the player's own, so it's what to restore.
				if current ~= saved.written[element] then
					saved.previous[element] = current
				end
				if current ~= spell then
					SetMultiCastSpell(Action(saved.page, element), spell)
				end
				saved.written[element] = spell
			end
		end
	end
	saved.active = saved.page
end

--- The player asked for their own changes to the Call to be replaced.
function CallWriter.Reapply()
	for _, element in ipairs(Totems.ELEMENTS) do
		if CallWriter.State(element) == "changed" then
			Saved().written[element] = nil
		end
	end
end
