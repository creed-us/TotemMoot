local _, ns = ...

--- Encodes and decodes addon messages. This file makes no game calls.
--
-- Each message starts with the format version and a letter:
--   1Q:v1.0.0             request for the current plan, with the sender's version
--   1H:8071,8512;v1.0.0   hello: the sender is a shaman and knows these totems. ";own" is added
--                         if they don't follow group assignments, or ";not=Name,Name" if they
--                         don't follow certain editors. ";open=guild,friends" is added if their
--                         guild members or friends may change their totems without a rank.
--                         ";lock=w5675,a0" lists the slots they have locked, with their totems
--   1T:p=Name,Name        follows a hello: these members of the group may also change the sender's
--   1T:g=Guild,Guild      totems, and so may members of these guilds
--   1W:Name,Name          these shamans don't have the addon and were just whispered their totems
--   1C:3343:8184,Bran Holt,time,Editor Name:8181,,time,Editor Name
--                         covers: the players who cover a resistance totem on the encounter with this
--                         ID, one part per totem. The player's name is empty if the mark was removed
--   1P:Mira Vale:e,8075   proposal: asks a shaman to change their own row. Only that shaman acts
--                         on it, by changing the row and sending it
--   1R:Shaman Name:e,8075,time,Editor Name:a,0,time,Editor Name
--                         row: a shaman's assignments, one part per element
--
-- Totems are sent as the spell ID of rank 1, so the addon's own keys can be renamed without
-- breaking older versions. In a row, 0 stands for Own Choice and 1 for a slot that was reset.
--
-- Versions before 1.0.0-rc1 send no version number. They ignore the parts of a request and a
-- hello that they don't know, and take every number in a hello for a spell ID. Version numbers
-- are too low to match one.

local Codec = {}
ns.Codec = Codec

local Totems, Assignments = ns.Totems, ns.Assignments

local VERSION = "1"
local MAX_BYTES = 255
local MAX_NAME_BYTES = 80

local LETTER = { earth = "e", fire = "f", water = "w", air = "a" }
local ELEMENT = {}
for element, letter in pairs(LETTER) do
	ELEMENT[letter] = element
end

local OPEN_TO = { "guild", "friends" }

local TRUSTED = { players = "p", guilds = "g" }

local UNNUMBERED_VERSION = "1.0.0-beta2" -- the last version that didn't send its number

local OWN_CHOICE_CODE, CLEARED_CODE = 0, 1
local CHOICE = {
	[tostring(OWN_CHOICE_CODE)] = Assignments.OWN_CHOICE,
	[tostring(CLEARED_CODE)] = Assignments.CLEARED,
}

local bySpell = {}
for _, totem in pairs(Totems.byKey) do
	bySpell[totem.spell] = totem
end

function Codec.EncodeRequest(version)
	return VERSION .. "Q:v" .. version
end

--- Returns the number sent for a choice: a spell ID, or one of the codes above.
local function ChoiceNumber(choice)
	if choice == Assignments.OWN_CHOICE then
		return OWN_CHOICE_CODE
	end
	local totem = Totems.byKey[choice]
	return totem and totem.spell or CLEARED_CODE
end

--- `hello` has the same fields as a decoded one, except that `refused` is an array:
--
--   known    set of totem keys
--   follows  true if the player follows group assignments
--   refused  the editors they make an exception for
--   openTo   { guild, friends }: who may change their totems without a rank
--   locked   [element] = choice, for the slots they have locked
--   version
function Codec.EncodeHello(hello)
	local spells = {}
	for key in pairs(hello.known) do
		spells[#spells + 1] = Totems.byKey[key].spell
	end
	table.sort(spells)
	local start = VERSION .. "H:" .. table.concat(spells, ",")
	local open = {}
	for _, kind in ipairs(OPEN_TO) do
		if hello.openTo[kind] then
			open[#open + 1] = kind
		end
	end
	local locked = {}
	for _, element in ipairs(Totems.ELEMENTS) do
		if hello.locked[element] then
			locked[#locked + 1] = LETTER[element] .. ChoiceNumber(hello.locked[element])
		end
	end
	local ending = (#open > 0 and ";open=" .. table.concat(open, ",") or "")
		.. (#locked > 0 and ";lock=" .. table.concat(locked, ",") or "")
		.. ";v"
		.. hello.version

	if hello.follows and #hello.refused == 0 then
		return start .. ending
	end
	local names = ";not=" .. table.concat(hello.refused, ",")
	if not hello.follows or #start + #names + #ending > MAX_BYTES then
		names = ";own"
	end
	return start .. names .. ending
end

--- Returns a row as an array of messages. More than one is needed only when long names exceed
-- the size limit.
function Codec.EncodeRow(name, row)
	local messages = {}
	local start = VERSION .. "R:" .. name
	local message = start
	for _, element in ipairs(Totems.ELEMENTS) do
		local cell = row[element]
		if cell then
			local part = (":%s,%d,%d,%s"):format(LETTER[element], ChoiceNumber(cell.totem), cell.at, cell.by)
			if #message + #part > MAX_BYTES then
				messages[#messages + 1] = message
				message = start
			end
			message = message .. part
		end
	end
	if message ~= start then
		messages[#messages + 1] = message
	end
	return messages
end

--- Adds messages to an array that consist of `start` and as many of the names as fit.
local function AddNames(messages, start, names)
	local message = start
	for _, name in ipairs(names) do
		if message ~= start and #message + 1 + #name > MAX_BYTES then
			messages[#messages + 1] = message
			message = start
		end
		message = message .. (message ~= start and "," or "") .. name
	end
	if message ~= start then
		messages[#messages + 1] = message
	end
	return messages
end

--- Returns the messages that follow a hello from a player with a trusted list. `trusted` has two
-- arrays of names, { players, guilds }.
function Codec.EncodeTrusted(trusted)
	local messages = {}
	for _, list in ipairs({ "players", "guilds" }) do
		AddNames(messages, VERSION .. "T:" .. TRUSTED[list] .. "=", trusted[list])
	end
	return messages
end

--- Returns the marks of an encounter as an array of messages. See Sync/Covers.lua.
function Codec.EncodeCovers(encounter, marks)
	local messages = {}
	local start = VERSION .. "C:" .. encounter
	local message = start
	for key, cell in pairs(marks) do
		local totem = Totems.byKey[key]
		local name = cell.totem ~= Assignments.CLEARED and cell.totem or ""
		local part = totem and (":%d,%s,%d,%s"):format(totem.spell, name, cell.at, cell.by) or ""
		if #message + #part > MAX_BYTES then
			messages[#messages + 1] = message
			message = start
		end
		message = message .. part
	end
	if message ~= start then
		messages[#messages + 1] = message
	end
	return messages
end

--- Returns the messages that tell the group which shamans were just whispered their totems.
function Codec.EncodeWhispered(names)
	return AddNames({}, VERSION .. "W:", names)
end

--- Returns a message that asks a shaman to change their row. `choices` is [element] = choice.
function Codec.EncodeProposal(name, choices)
	local message = VERSION .. "P:" .. name
	for _, element in ipairs(Totems.ELEMENTS) do
		if choices[element] then
			message = message .. (":%s,%d"):format(LETTER[element], ChoiceNumber(choices[element]))
		end
	end
	return message
end

local function DecodeVersion(body)
	return ns.Version.Clean((";" .. body):match(";v([^;]*)") or UNNUMBERED_VERSION)
end

--- Returns the choice for a number sent by another client, or nil if it isn't valid for the
-- element. An unknown spell ID comes from a newer version of the addon.
local function DecodeChoice(element, number)
	local totem = bySpell[tonumber(number)]
	return CHOICE[number] or totem and totem.element == element and totem.key or nil
end

local function DecodeHello(body)
	local spells, extra = body:match("^([^;]*)(.*)$")
	local message = { kind = "hello", known = {}, version = DecodeVersion(extra) }
	for spell in spells:gmatch("%d+") do
		local totem = bySpell[tonumber(spell)]
		if totem then
			message.known[totem.key] = true
		end
	end

	local names = extra:match(";not=([^;]*)")
	if names then
		message.refused = {}
		for name in names:gmatch("[^,]+") do
			message.refused[name] = true
		end
	end
	message.follows = not extra:find(";own", 1, true)

	local open = "," .. (extra:match(";open=([^;]*)") or "") .. ","
	message.openTo = {}
	for _, kind in ipairs(OPEN_TO) do
		message.openTo[kind] = open:find("," .. kind .. ",", 1, true) ~= nil
	end

	message.locked = {}
	for letter, number in (extra:match(";lock=([^;]*)") or ""):gmatch("(%a)(%d+)") do
		local element = ELEMENT[letter]
		if element then
			-- A totem this version doesn't know is still locked.
			message.locked[element] = DecodeChoice(element, number) or Assignments.OWN_CHOICE
		end
	end
	return message
end

--- Rejects names containing "|". Names are shown in chat and tooltips, where that character
-- starts a formatting code such as a link.
local function IsPlainName(name)
	return #name <= MAX_NAME_BYTES and not name:find("|", 1, true)
end

local function SplitNames(text)
	local names = {}
	for name in text:gmatch("[^,]+") do
		names[#names + 1] = name
	end
	return names
end

local function DecodeTrusted(body)
	local letter, names = body:match("^(%a)=(.+)$")
	for list, itsLetter in pairs(TRUSTED) do
		if letter == itsLetter then
			return { kind = "trusted", list = list, names = SplitNames(names) }
		end
	end
	return nil
end

local function DecodeRow(body)
	local name, rest = body:match("^([^:]+)(:.+)$")
	if not name or not IsPlainName(name) then
		return nil
	end
	local cells = {}
	for part in rest:gmatch(":([^:]*)") do
		local letter, spell, at, by = part:match("^(%a),(%d+),(%d+),([^,]+)$")
		local element = ELEMENT[letter]
		local choice = element and DecodeChoice(element, spell)
		if choice and IsPlainName(by) then
			cells[element] = { totem = choice, at = tonumber(at), by = by }
		end
	end
	return { kind = "row", name = name, cells = cells }
end

local function DecodeCovers(body)
	local encounter, rest = body:match("^(%d+)(:.+)$")
	if not encounter then
		return nil
	end
	local marks = {}
	for part in rest:gmatch(":([^:]*)") do
		local spell, name, at, by = part:match("^(%d+),([^,]*),(%d+),([^,]+)$")
		local totem = bySpell[tonumber(spell)]
		if totem and totem.coveredBy and IsPlainName(name) and IsPlainName(by) then
			marks[totem.key] = { totem = name ~= "" and name or Assignments.CLEARED, at = tonumber(at), by = by }
		end
	end
	return { kind = "covers", encounter = tonumber(encounter), marks = marks }
end

local function DecodeProposal(body)
	local name, rest = body:match("^([^:]+)(:.+)$")
	if not name or not IsPlainName(name) then
		return nil
	end
	local choices = {}
	for letter, spell in rest:gmatch(":(%a),(%d+)") do
		local element = ELEMENT[letter]
		if element then
			choices[element] = DecodeChoice(element, spell)
		end
	end
	return { kind = "proposal", name = name, choices = choices }
end

--- Decodes a message. Returns a table with `kind`, or nil if the message isn't valid. The kind
-- is "incompatible" if the message has another format version.
function Codec.Decode(text)
	local version, letter, body = text:match("^(%d+)(%u):?(.*)$")
	if not version then
		return nil
	elseif version ~= VERSION then
		return { kind = "incompatible" }
	elseif letter == "Q" then
		return { kind = "request", version = DecodeVersion(body) }
	elseif letter == "H" then
		return DecodeHello(body)
	elseif letter == "R" then
		return DecodeRow(body)
	elseif letter == "C" then
		return DecodeCovers(body)
	elseif letter == "P" then
		return DecodeProposal(body)
	elseif letter == "T" then
		return DecodeTrusted(body)
	elseif letter == "W" then
		return { kind = "whispered", names = SplitNames(body) }
	end
	return nil
end
