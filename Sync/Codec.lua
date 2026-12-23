local _, ns = ...

--- Turns shared state into addon messages and back. No game calls.
--
-- Every message starts with the format version and a letter:
--   1Q                               please send me the current plan
--   1H:8071,8512                     I'm a shaman with the addon, and know these totems
--   1R:Shaman Name:e,8075,time,Editor Name:a,0,time,Editor Name
--                                    a shaman's row; one part per element. 0 is the
--                                    shaman's own choice, 1 is cleared
-- Totems travel as first-rank spell IDs, so our own keys can be renamed safely.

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

local OWN_CHOICE_CODE, CLEARED_CODE = 0, 1
local CHOICE = {
	[tostring(OWN_CHOICE_CODE)] = Assignments.OWN_CHOICE,
	[tostring(CLEARED_CODE)] = Assignments.CLEARED,
}

local bySpell = {}
for _, totem in pairs(Totems.byKey) do
	bySpell[totem.spell] = totem
end

function Codec.EncodeRequest()
	return VERSION .. "Q"
end

--- `known` is a set of totem keys.
function Codec.EncodeHello(known)
	local spells = {}
	for key in pairs(known) do
		spells[#spells + 1] = Totems.byKey[key].spell
	end
	table.sort(spells)
	return VERSION .. "H:" .. table.concat(spells, ",")
end

--- The number that stands for a choice: a spell ID or one of the codes above.
local function ChoiceNumber(choice)
	if choice == Assignments.OWN_CHOICE then
		return OWN_CHOICE_CODE
	end
	local totem = Totems.byKey[choice]
	return totem and totem.spell or CLEARED_CODE
end

--- A row as one message, or more if long names don't fit.
function Codec.EncodeRow(name, row)
	local messages = {}
	local start = VERSION .. "R:" .. name
	local message = start
	for _, element in ipairs(Totems.ELEMENTS) do
		local cell = row[element]
		if cell then
			local part = (":%s,%d,%d,%s"):format(
				LETTER[element], ChoiceNumber(cell.totem), cell.at, cell.by)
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

local function DecodeHello(body)
	local known = {}
	for spell in body:gmatch("%d+") do
		local totem = bySpell[tonumber(spell)]
		if totem then
			known[totem.key] = true
		end
	end
	return { kind = "hello", known = known }
end

--- Names end up in chat and tooltips, where "|" starts a formatting code such as a link.
local function IsPlainName(name)
	return #name <= MAX_NAME_BYTES and not name:find("|", 1, true)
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
		local totem = bySpell[tonumber(spell)]
		-- A totem we don't have comes from a newer version of the addon; skip just that cell.
		if element and IsPlainName(by) and (CHOICE[spell] or totem and totem.element == element) then
			cells[element] = {
				totem = CHOICE[spell] or totem.key,
				at = tonumber(at),
				by = by,
			}
		end
	end
	return { kind = "row", name = name, cells = cells }
end

--- Returns the message as a table with `kind`, or nil if it isn't one we understand.
function Codec.Decode(text)
	local version, letter, body = text:match("^(%d)(%u):?(.*)$")
	if version ~= VERSION then
		return nil
	elseif letter == "Q" then
		return { kind = "request" }
	elseif letter == "H" then
		return DecodeHello(body)
	elseif letter == "R" then
		return DecodeRow(body)
	end
	return nil
end
