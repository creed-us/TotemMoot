local _, ns = ...

--- Fills the Call spell the player has selected.
--
-- `previous` stores the contents of each slot before the addon changed it, and `written` stores
-- what the addon put there. When the player turns the feature off or selects another Call, the
-- previous totems are restored, except in slots the player has changed in the meantime.

local CallWriter = {}
ns.CallWriter = CallWriter

local Totems = ns.Totems

--- Call of the Elements, Call of the Ancestors, Call of the Spirits
CallWriter.SPELLS = { 66842, 66843, 66844 }

local BUTTONS_PER_BAR = 12
local SLOTS_PER_PAGE = 4
local EMPTY = 0 -- writing spell 0 clears a slot; the game's own totem flyout does the same

local function Saved()
	return ns.Settings.character.call
end

local function Action(page, element)
	return (C_ActionBar.GetMultiCastBarIndex() - 1) * BUTTONS_PER_BAR
		+ (page - 1) * SLOTS_PER_PAGE
		+ Totems.SLOT[element]
end

--- Returns the spell ID in a slot, EMPTY, or nil if the client doesn't provide it.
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

--- Returns the state of one element in the selected Call, and the spell ID the slot should have,
-- if there is one. States:
--
--   off         no Call is selected
--   nopick      no totem is chosen for this element
--   unknown     the totem hasn't been learned
--   notallowed  the game doesn't accept this totem in a Call
--   ok          the slot is up to date
--   pending     the slot will be written at the next update
--   changed     the player has put a different totem in the slot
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

--- Updates the selected Call. Only call this through ns.Apply, which waits for combat to end.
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
				-- A totem the addon didn't write was put there by the player, so it is the one
				-- to restore.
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

--- Replaces the player's own changes to the Call. Call this after they confirm it.
function CallWriter.Reapply()
	for _, element in ipairs(Totems.ELEMENTS) do
		if CallWriter.State(element) == "changed" then
			Saved().written[element] = nil
		end
	end
end
