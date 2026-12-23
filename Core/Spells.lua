local _, ns = ...

--- Looks up totem names, icons and ranks for this character.

local Spells = {}
ns.Spells = Spells

local Totems = ns.Totems

-- Base cooldowns up to this length are treated as the global cooldown.
local GLOBAL_COOLDOWN_MS = 1500

--- Returns the totem's name in the client's language, or nil if the client doesn't know the
-- spell.
function Spells.Name(key)
	return C_Spell.GetSpellName(Totems.byKey[key].spell)
end

--- Same as Name, but returns the addon's own key if the client doesn't know the spell.
function Spells.DisplayName(key)
	return Spells.Name(key) or key
end

function Spells.Icon(key)
	return C_Spell.GetSpellTexture(Totems.byKey[key].spell)
end

--- Returns the spell ID to put in a Call slot, which is the highest rank this character knows.
-- Returns nil if the totem hasn't been learned or can't be used in a Call.
function Spells.CallSpell(key)
	local name = Spells.Name(key)
	if not name then
		return nil
	end
	-- GetMultiCastTotemSpells returns only the highest known rank of each totem.
	for _, id in ipairs({ GetMultiCastTotemSpells(Totems.SLOT[Totems.byKey[key].element]) }) do
		if C_Spell.GetSpellName(id) == name then
			return id
		end
	end
	return nil
end

function Spells.IsKnown(key)
	return Spells.CallSpell(key) ~= nil or C_SpellBook.IsSpellKnown(Totems.byKey[key].spell)
end

--- True if the totem has a cooldown longer than the global cooldown. Such a totem can stall a
-- cast sequence.
function Spells.HasCooldown(key)
	local cooldown = GetSpellBaseCooldown and GetSpellBaseCooldown(Totems.byKey[key].spell)
	return cooldown ~= nil and cooldown > GLOBAL_COOLDOWN_MS
end
