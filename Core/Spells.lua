local _, ns = ...

--- What the game knows about our totems on this character.

local Spells = {}
ns.Spells = Spells

local Totems = ns.Totems

-- A cooldown at or below this is just the global cooldown.
local GLOBAL_COOLDOWN_MS = 1500

--- The totem's name in the player's language. Nil if the client doesn't know the spell.
function Spells.Name(key)
	return C_Spell.GetSpellName(Totems.byKey[key].spell)
end

--- As Name, but falls back to our own key, so it is always safe to show.
function Spells.DisplayName(key)
	return Spells.Name(key) or key
end

function Spells.Icon(key)
	return C_Spell.GetSpellTexture(Totems.byKey[key].spell)
end

--- The spell ID to put in a Call slot: the highest rank this character knows. Nil when the
-- totem isn't learned, or the game doesn't allow it in a Call.
function Spells.CallSpell(key)
	local name = Spells.Name(key)
	if not name then
		return nil
	end
	-- The game lists only the highest known rank of each totem.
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

--- True when the totem has a real cooldown, which can hold up a cast sequence.
function Spells.HasCooldown(key)
	local cooldown = GetSpellBaseCooldown and GetSpellBaseCooldown(Totems.byKey[key].spell)
	return cooldown ~= nil and cooldown > GLOBAL_COOLDOWN_MS
end
