local _, ns = ...

--- Raid encounters and the totems recommended for each.
--
-- `counters[totem]` lists the boss's spells that the totem removes or reduces. The totems were
-- chosen from boss guides and combat logs, and their spells checked against the dispel type,
-- school and mechanic in Forever's spell data, on 2026-12-24. An encounter without `counters` has
-- no totem that is worth assigning for it.
--
-- `situational` lists totems with a cooldown that help if they are dropped at the right time. They
-- can't be kept up, so they are only explained to the player. They don't count as missing, and
-- Auto Fill doesn't assign them. Each entry has a `key` and one of these:
--   spells  the boss's spells that the totem absorbs
--   slows   who the totem slows, as English text
--
-- Other fields:
--   avoid  same format as `counters`, for totems that make the encounter harder. These come from
--          players' experience, not from spell data
--   id     the game's encounter ID
--   also   alternative names, used by the search
--
-- `instance` is the instance ID returned by GetInstanceInfo().

local Encounters = {}
ns.Encounters = Encounters

Encounters.ZONES = {
	{
		name = "Hyjal Summit",
		instance = 2981,
		also = "Mount Hyjal",
		encounters = {
			{
				id = 3337,
				name = "Bandalar, Summit Guardian",
				counters = {
					natureresist = { 1330887, 1250387, 1250494 }, -- Thorns Aura, Heaven's Wrath, Wild Slash
				},
			},
			{
				id = 3344,
				name = "Ancient of Decay",
				counters = {
					natureresist = { 1258971 }, -- Mycosis
				},
				avoid = {
					diseasecleansing = { 1258971 }, -- players time the removal of Mycosis themselves
				},
			},
			{
				id = 3339,
				name = "Time-Lost Battalion",
			},
			{
				id = 3340,
				name = "Sylvestris and Stormwraith",
				also = "Sylvestris Dusksong",
				counters = {
					natureresist = { 1272962, 1307007 }, -- Storm Leap, Lightning Aura
				},
			},
			{
				id = 3338,
				name = "Old Gloomlurker",
				counters = {
					natureresist = { 1271867 }, -- Writhing Agony
				},
			},
			{
				id = 3345,
				name = "Gharalis the Abyssal",
				counters = {
					natureresist = { 1298627 }, -- Reeking Miasma
				},
			},
			{
				id = 3346,
				name = "Kathris the Haunted",
				counters = {
					tremor = { 1294620 }, -- Aura of Fear
				},
			},
			{
				id = 3341,
				name = "Priestess of the Eclipse",
				also = "Anara Chillwind",
			},
			{
				id = 3342,
				name = "The Restoration of Ala'ro",
				also = "Elder Minderel Alaro",
				counters = {
					poisoncleansing = { 1288559 }, -- Bloom
					diseasecleansing = { 1288560 }, -- Wither
				},
			},
			{
				id = 3343,
				name = "Tracker Stillwind",
				counters = {
					frostresist = { 1294273, 1294353 }, -- Chilling Blade, Freezing Trap
					fireresist = { 1294269 }, -- Burning Blade
				},
			},
			{
				id = 3347,
				name = "Council of Thorns",
				counters = {
					poisoncleansing = { 1289133 }, -- Mass Insect Swarm
				},
				situational = { { key = "earthbind", slows = "the Treants" } },
			},
			{
				id = 3348,
				name = "Nythus the Dreambound",
				counters = {
					natureresist = { 1270257, 1315237 }, -- Rootbound Agony, Breath of Decay
				},
			},
			{
				id = 3349,
				name = "The Wild King",
				counters = {
					tremor = { 1269585 }, -- Dreadful Screech
					poisoncleansing = { 1269624 }, -- Malignancy
					natureresist = { 1269045, 1269904 }, -- Dreamfall, Chain Lightning
				},
				situational = {
					{ key = "grounding", spells = { 1269904, 1270178 } }, -- Chain Lightning, Cosmic Wrath
				},
			},
		},
	},
	{
		name = "The Barrow Deeps",
		instance = 3052,
		encounters = {
			{
				id = 3491,
				name = "Chillhowl",
				counters = {
					frostresist = { 1311628, 1302987 }, -- Blizzard, Stalagmite Upheaval
				},
			},
			{
				id = 3486,
				name = "Elder Tangleclaw",
			},
			{
				id = 3489,
				name = "Khalith and Broodweaver Arrax",
				also = "Khalith the Dreadspinner",
				counters = {
					poisoncleansing = { 1292328 }, -- Ruinous Blight
					natureresist = { 1292328 }, -- Ruinous Blight
				},
				situational = { { key = "earthbind", slows = "Khalith" } },
			},
			{
				id = 3483,
				name = "Well of Sorrow",
				counters = {
					frostresist = { 1293569, 1293604 }, -- Merciless Flood, Violent Swell
				},
			},
			{
				id = 3484,
				name = "Amethrax",
			},
			{
				id = 3487,
				name = "Del'lynar Songwood",
				also = "Dellynar",
			},
			{
				id = 3485,
				name = "Ravus and Darlissa",
				also = "Torment of the Sayaad",
			},
			{
				id = 3490,
				name = "Sonya Darkhallow",
				situational = { { key = "grounding", spells = { 1292387 } } }, -- Shadow Strike
			},
			{
				id = 3488,
				name = "Umbrinoth",
				counters = {
					fireresist = { 1295687, 1295719 }, -- Infernal Slash, Rain of Chaos
				},
			},
		},
	},
	{
		name = "Onyxia's Lair",
		instance = 249,
		encounters = {
			{
				id = 1084,
				name = "Onyxia",
				counters = {
					tremor = { 22686 }, -- Bellowing Roar
					fireresist = { 18435, 1298428 }, -- Flame Breath, Blast Nova
				},
			},
		},
	},
}

--- Totems recommended on every encounter. Each entry is a list of alternatives, of which one is
-- needed.
Encounters.ALWAYS = {
	{ "windfury", "flametongue" },
	{ "graceofair" },
	{ "strength" },
	{ "manaspring" },
}

--- The basic totems: the entries of Encounters.ALWAYS that every raid needs, by their first totem.
local ESSENTIAL = { windfury = true, graceofair = true, strength = true }

-- Display order of counters.
local COUNTERS = {
	"tremor",
	"poisoncleansing",
	"diseasecleansing",
	"natureresist",
	"fireresist",
	"frostresist",
}

--- [id] = encounter
Encounters.byId = {}
for _, zone in ipairs(Encounters.ZONES) do
	for _, encounter in ipairs(zone.encounters) do
		encounter.zone = zone
		Encounters.byId[encounter.id] = encounter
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

--- Returns an array with the keys of the totems that counter something on this encounter.
function Encounters.Counters(encounter)
	return InOrder(encounter.counters)
end

--- Returns the recommendations for an encounter as an array of { keys = alternatives, spells,
-- avoid }. The order is: totems recommended everywhere, totems that counter the boss (these
-- have `spells`), then totems to avoid. If `encounter` is nil, returns only the basic totems.
function Encounters.Advice(encounter)
	local list = {}
	for _, keys in ipairs(Encounters.ALWAYS) do
		if encounter or ESSENTIAL[keys[1]] then
			list[#list + 1] = { keys = keys, isEssential = ESSENTIAL[keys[1]] }
		end
	end
	if not encounter then
		return list
	end
	for _, key in ipairs(Encounters.Counters(encounter)) do
		list[#list + 1] = { keys = { key }, spells = encounter.counters[key] }
	end
	for _, key in ipairs(InOrder(encounter.avoid)) do
		list[#list + 1] = { keys = { key }, spells = encounter.avoid[key], avoid = true }
	end
	return list
end

--- True if the totem has to be assigned once per raid group.
function Encounters.IsPerGroup(advice)
	return not advice.avoid and ns.Totems.byKey[advice.keys[1]].reach ~= "raid"
end

--- Returns the zones in the order in which they are listed: the one with instance ID `here` first.
function Encounters.ZonesFrom(here)
	local zones = {}
	for _, zone in ipairs(Encounters.ZONES) do
		table.insert(zones, zone.instance == here and 1 or #zones + 1, zone)
	end
	return zones
end

--- Returns the encounters that match every word of `text`, grouped by zone, as an array of {
-- zone, encounters }. The search covers encounter names, zone names and the names of
-- recommended and situational totems. `totemName(key)` must return a totem's name. The zone with
-- instance ID `here` is listed first.
function Encounters.Search(text, totemName, here)
	local results = {}
	for _, zone in ipairs(Encounters.ZonesFrom(here)) do
		local matches = {}
		for _, encounter in ipairs(zone.encounters) do
			local parts = { encounter.name, encounter.also or "", zone.name, zone.also or "" }
			for _, key in ipairs(Encounters.Counters(encounter)) do
				parts[#parts + 1] = totemName(key)
			end
			for _, entry in ipairs(encounter.situational or {}) do
				parts[#parts + 1] = totemName(entry.key)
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
			results[#results + 1] = { zone = zone, encounters = matches }
		end
	end
	return results
end
