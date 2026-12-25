local _, ns = ...

--- The totems that can be assigned.
--
-- Mana Tide Totem is not included. It is a talent with a long cooldown, so it can't be kept up
-- as part of a plan.
--
-- `spell` is the spell ID of rank 1, as measured in the game. It identifies the totem on every
-- character and is used to look up its name. Core/Spells.lua finds the rank a character can cast.
--
-- Fields used for warnings (Model/Conflicts.lua) and coverage (Model/Coverage.lua):
--   shared    a second copy has no effect on players who already have the buff
--   reach     who receives the effect within 30 yards, "group" or "raid". Not set for totems that
--             only affect enemies or the shaman
--   excludes  the two buffs overwrite each other, so only the last one placed has an effect
--   coveredBy  the class whose raid-wide buff gives the same resistance and doesn't stack with the totem,
--             and the spell ID of the buff's rank 1; see Sync/Covers.lua
--
-- `reach` was taken from the game's tooltips and spell data. That Mana Spring and Healing Stream
-- don't stack with themselves hasn't been measured in Forever. Grace of Air has stacked with
-- Windfury and Flametongue since the beta update of 2026-10-15; Windfury and Flametongue still
-- overwrite each other. The Paladin auras don't stack with the totems in the game. Aspect of the Wild has
-- the same kind of effect in the spell data, but this hasn't been tested with it.

local Totems = {}
ns.Totems = Totems

--- Display order.
Totems.ELEMENTS = { "air", "earth", "water", "fire" }

--- [element] = the game's totem slot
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
	{
		key = "frostresist",
		element = "fire",
		spell = 8181,
		shared = true,
		reach = "raid",
		coveredBy = { class = "PALADIN", spell = 19888 }, -- Frost Resistance Aura
	},

	{ key = "healingstream", element = "water", spell = 5394, shared = true, reach = "group" },
	{ key = "manaspring", element = "water", spell = 5675, shared = true, reach = "group" },
	{
		key = "fireresist",
		element = "water",
		spell = 8184,
		shared = true,
		reach = "raid",
		coveredBy = { class = "PALADIN", spell = 19891 }, -- Fire Resistance Aura
	},
	{ key = "poisoncleansing", element = "water", spell = 8166, reach = "group" },
	{ key = "diseasecleansing", element = "water", spell = 8170, reach = "group" },

	{
		key = "windfury",
		element = "air",
		spell = 8512,
		shared = true,
		reach = "raid",
		excludes = { flametongue = true },
	},
	{ key = "graceofair", element = "air", spell = 8835, shared = true, reach = "raid" },
	{ key = "grounding", element = "air", spell = 8177, reach = "group" },
	{
		key = "natureresist",
		element = "air",
		spell = 10595,
		shared = true,
		reach = "raid",
		coveredBy = { class = "HUNTER", spell = 20043 }, -- Aspect of the Wild
	},
	{ key = "windwall", element = "air", spell = 15107, shared = true, reach = "group" },
	{ key = "sentry", element = "air", spell = 6495 },
}

--- Order of the headings in totem menus. Totems.Effect returns the heading a totem belongs
-- under.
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
