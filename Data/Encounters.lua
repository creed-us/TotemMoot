local _, ns = ...

--- Raid encounters and the totems that help on each.
--
-- `counters[totem]` lists the boss's spells which that totem removes or reduces. They come
-- from the type, school and mechanic in Forever's own spell data (checked 2026-12-22), so a
-- totem is listed only where a named spell calls for it. An encounter without `counters` has
-- no such spell: mostly Physical, Shadow or Arcane damage.
--
-- Fields:
--   avoid  like `counters`, for totems that do harm here. This is player knowledge, not data
--   id     the game's encounter ID
--   npcs   creature IDs that belong to it, to recognise it from the player's target
--   also   other names people may search for
--
-- `instance` is the instanceID that GetInstanceInfo() returns.

local Encounters = {}
ns.Encounters = Encounters

Encounters.ZONES = {
	{
		name = "Hyjal Summit", instance = 2981, also = "Mount Hyjal",
		encounters = {
			{
				id = 3337, name = "Bandalar, Summit Guardian", npcs = { 249790 },
				counters = {
					natureresist = { 1250387, 1250494 }, -- Heaven's Wrath, Wild Slash
				},
			},
			{
				id = 3344, name = "Ancient of Decay", npcs = { 250076 },
				counters = {
					natureresist = { 1258971 }, -- Mycosis
				},
				avoid = {
					diseasecleansing = { 1258971 }, -- players choose when Mycosis comes off
				},
			},
			{
				id = 3339, name = "Time-Lost Battalion", npcs = { 250081, 250080, 261790 },
				counters = {
					poisoncleansing = { 1294208 }, -- Slow Poison
					fireresist = { 1290729, 1290793 }, -- Fel Kindling, Chaos Brand
				},
			},
			{
				id = 3340, name = "Sylvestris and Stormwraith", npcs = { 257638, 250071 },
				also = "Sylvestris Dusksong",
				counters = {
					natureresist = { 1272962, 1307007 }, -- Storm Leap, Lightning Aura
				},
			},
			{
				id = 3338, name = "Old Gloomlurker", npcs = { 250070, 265113 },
				counters = {
					natureresist = { 1271867 }, -- Writhing Agony
				},
			},
			{
				id = 3345, name = "Gharalis the Abyssal", npcs = { 250075, 254472 },
				counters = {
					natureresist = { 1263738, 1298627 }, -- Rotting Spit, Reeking Miasma
				},
			},
			{
				id = 3346, name = "Kathris the Haunted", npcs = { 250077 },
				counters = {
					tremor = { 1294620 }, -- Aura of Fear
				},
			},
			{
				id = 3341, name = "Priestess of the Eclipse", npcs = { 249787 },
				also = "Anara Chillwind",
			},
			{
				id = 3342, name = "The Restoration of Ala'ro", npcs = { 253861, 250073, 254160, 254161 },
				also = "Elder Minderel Alaro",
				counters = {
					poisoncleansing = { 1288559 }, -- Bloom
					diseasecleansing = { 1288560 }, -- Wither
					natureresist = { 1307882, 1288559 }, -- Debilitate, Bloom
				},
			},
			{
				id = 3343, name = "Tracker Stillwind", npcs = { 250074 },
				counters = {
					frostresist = { 1289375, 1294353 }, -- Biting Chill, Freezing Trap
					fireresist = { 1294269 }, -- Burning Blade
				},
			},
			{
				id = 3347, name = "Council of Thorns", npcs = { 250082, 250083, 250084, 250085 },
				counters = {
					poisoncleansing = { 1289133 }, -- Mass Insect Swarm
					natureresist = { 1289130, 1289133 }, -- Hurricane, Mass Insect Swarm
					fireresist = { 1280669 }, -- Sunfire
				},
			},
			{
				id = 3348, name = "Nythus the Dreambound", npcs = { 250078 },
				counters = {
					natureresist = { 1270257, 1315237 }, -- Rootbound Agony, Breath of Decay
				},
			},
			{
				id = 3349, name = "The Wild King", npcs = { 250079 },
				counters = {
					tremor = { 1269585 }, -- Dreadful Screech
					poisoncleansing = { 1269624 }, -- Malignancy
					natureresist = { 1269045, 1269904 }, -- Dreamfall, Chain Lightning
				},
			},
		},
	},
	{
		name = "The Barrow Deeps", instance = 3052,
		encounters = {
			{
				id = 3491, name = "Chillhowl", npcs = { 259867 },
				counters = {
					frostresist = { 1311628, 1302987 }, -- Blizzard, Stalagmite Upheaval
				},
			},
			{
				id = 3486, name = "Elder Tangleclaw", npcs = { 259904 },
				counters = {
					natureresist = { 1302131, 1301177 }, -- Chain Lightning, Crushing Waters
					fireresist = { 1298920 }, -- Flame Nova
				},
			},
			{
				id = 3489, name = "Khalith the Dreadspinner", npcs = { 259902, 271308 },
				counters = {
					poisoncleansing = { 1292328 }, -- Ruinous Blight
					natureresist = { 1292328 }, -- Ruinous Blight
				},
			},
			{
				id = 3483, name = "Well of Sorrow", npcs = { 259866 },
				counters = {
					frostresist = { 1293569, 1293604 }, -- Merciless Flood, Violent Swell
				},
			},
			{
				id = 3484, name = "Amethrax", npcs = { 259907 },
			},
			{
				id = 3487, name = "Del'lynar Songwood", npcs = { 259911 },
				also = "Dellynar",
			},
			{
				id = 3485, name = "Ravus and Darlissa", npcs = { 259905, 259906 },
			},
			{
				id = 3490, name = "Sonya Darkhallow", npcs = { 259912 },
			},
			{
				id = 3488, name = "Umbrinoth", npcs = { 259913 },
				counters = {
					fireresist = { 1295687, 1295719 }, -- Infernal Slash, Rain of Chaos
				},
			},
		},
	},
	{
		name = "Onyxia's Lair", instance = 249,
		encounters = {
			{
				id = 1084, name = "Onyxia", npcs = { 10184, 12129 },
				counters = {
					tremor = { 22686 }, -- Bellowing Roar
					fireresist = { 18435, 1298428 }, -- Flame Breath, Blast Nova
				},
			},
		},
	},
}

--- Worth having on any encounter. Each entry is a list of alternatives: one of them is enough.
Encounters.ALWAYS = {
	{ "windfury", "flametongue" },
	{ "graceofair" },
	{ "strength" },
	{ "manaspring" },
}

-- The order in which counters are listed.
local COUNTERS = {
	"tremor", "poisoncleansing", "diseasecleansing", "natureresist", "fireresist", "frostresist",
}

--- [id] = encounter
Encounters.byId = {}
Encounters.byNPC = {} -- [creature ID] = encounter
for _, zone in ipairs(Encounters.ZONES) do
	for _, encounter in ipairs(zone.encounters) do
		Encounters.byId[encounter.id] = encounter
		for _, npc in ipairs(encounter.npcs) do
			Encounters.byNPC[npc] = encounter
		end
	end
end

local function InOrder(set)
	local keys = {}
	for _, key in ipairs(COUNTERS) do
		if set and set[key] then
			keys[#keys + 1] = key
		end
	end
	return keys
end

--- The totems that counter something here, as an array of keys.
function Encounters.Counters(encounter)
	return InOrder(encounter.counters)
end

--- Advice for this encounter: an array of { keys = alternatives, spells, avoid }. First those
-- always worth having, then those with `spells`, which counter the boss. The ones to avoid
-- come last.
function Encounters.Advice(encounter)
	local list = {}
	for _, keys in ipairs(Encounters.ALWAYS) do
		list[#list + 1] = { keys = keys }
	end
	for _, key in ipairs(Encounters.Counters(encounter)) do
		list[#list + 1] = { keys = { key }, spells = encounter.counters[key] }
	end
	for _, key in ipairs(InOrder(encounter.avoid)) do
		list[#list + 1] = { keys = { key }, spells = encounter.avoid[key], avoid = true }
	end
	return list
end

--- True if each raid group needs its own copy.
function Encounters.IsPerGroup(advice)
	return not advice.avoid and ns.Totems.byKey[advice.keys[1]].reach ~= "raid"
end

--- Encounters matching every word of `text`, by zone: an array of { zone, encounters }.
-- Looks at encounter, zone and totem names. `totemName(key)` returns a totem's name. The zone
-- with instance ID `here` comes first.
function Encounters.Search(text, totemName, here)
	local results = {}
	for _, zone in ipairs(Encounters.ZONES) do
		local matches = {}
		for _, encounter in ipairs(zone.encounters) do
			local parts = { encounter.name, encounter.also or "", zone.name, zone.also or "" }
			for _, key in ipairs(Encounters.Counters(encounter)) do
				parts[#parts + 1] = totemName(key)
			end
			local haystack = table.concat(parts, " "):lower()
			local isMatch = true
			for word in text:lower():gmatch("%S+") do
				isMatch = isMatch and haystack:find(word, 1, true) ~= nil
			end
			if isMatch then
				matches[#matches + 1] = encounter
			end
		end
		if #matches > 0 then
			table.insert(results, zone.instance == here and 1 or #results + 1, { zone = zone, encounters = matches })
		end
	end
	return results
end
