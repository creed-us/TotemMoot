local _, ns = ...

--- The totems that can be assigned. IDs were read from the game (docs/IN_GAME_RESULTS.md).
-- Mana Tide is left out on purpose: it's a talent with a long cooldown, so it isn't
-- something to plan around.
--
-- `spell` is the first rank. It identifies the totem on any character and gives its name
-- in the player's language; the rank actually used is worked out in Core/Spells.lua.
--
-- For spotting clashes (Model/Conflicts.lua) and coverage (Model/Coverage.lua):
--   shared    a second copy adds nothing for players who already have the first
--   reach     whose side it helps, "group" or "raid" (in both cases within about 30 yards).
--             Missing for totems that act on enemies or only on the shaman
--   excludes  the two buffs replace each other, so only the last one placed works
--
-- `reach` comes from the game's own tooltips (docs/IN_GAME_RESULTS.md). Mana Spring and
-- Healing Stream say "group members", taken here as group-only. Blizzard's beta
-- notes of 2026-10-15 let Grace of Air combine with Windfury and Flametongue, and kept those
-- two exclusive. Healing Stream and Mana Spring aren't marked as shared, because whether two
-- copies add up is still to be tested.

local Totems = {}
ns.Totems = Totems

--- Elements in display order.
Totems.ELEMENTS = { "air", "earth", "water", "fire" }

--- The game's totem slot for each element.
Totems.SLOT = { fire = 1, earth = 2, water = 3, air = 4 }

local LIST = {
	{ key = "stoneskin", element = "earth", spell = 8071, shared = true, reach = "group" },
	{ key = "earthbind", element = "earth", spell = 2484 },
	{ key = "stoneclaw", element = "earth", spell = 5730 },
	{ key = "strength", element = "earth", spell = 8075, shared = true, reach = "raid" },
	{ key = "tremor", element = "earth", spell = 8143, reach = "group" },

	{ key = "searing", element = "fire", spell = 3599 },
	{ key = "magma", element = "fire", spell = 8190 },
	{ key = "flametongue", element = "fire", spell = 8227, shared = true, reach = "raid" },
	{ key = "frostresist", element = "fire", spell = 8181, shared = true, reach = "raid" },

	{ key = "healingstream", element = "water", spell = 5394, reach = "group" },
	{ key = "manaspring", element = "water", spell = 5675, reach = "group" },
	{ key = "fireresist", element = "water", spell = 8184, shared = true, reach = "raid" },
	{ key = "poisoncleansing", element = "water", spell = 8166, reach = "group" },
	{ key = "diseasecleansing", element = "water", spell = 8170, reach = "group" },

	{ key = "windfury", element = "air", spell = 8512, shared = true, reach = "raid",
		excludes = { flametongue = true } },
	{ key = "graceofair", element = "air", spell = 8835, shared = true, reach = "raid" },
	{ key = "grounding", element = "air", spell = 8177, reach = "group" },
	{ key = "natureresist", element = "air", spell = 10595, shared = true, reach = "raid" },
	{ key = "windwall", element = "air", spell = 15107, shared = true, reach = "group" },
	{ key = "sentry", element = "air", spell = 6495 },
}

--- Headings for grouping totems by effect, in order. See Totems.Effect.
Totems.EFFECTS = { "raid", "group", "other" }

function Totems.Effect(totem)
	return totem.reach or "other"
end

--- [key] = totem
Totems.byKey = {}

--- [element] = array of totems
Totems.byElement = { earth = {}, fire = {}, water = {}, air = {} }

for _, totem in ipairs(LIST) do
	Totems.byKey[totem.key] = totem
	table.insert(Totems.byElement[totem.element], totem)
end
