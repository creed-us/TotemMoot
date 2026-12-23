local _, ns = ...

--- Builds the text of each macro.

local MacroText = {}
ns.MacroText = MacroText

--- The game's limit is 255 characters. Length is measured in bytes, which is never less than the
-- number of characters.
local MAX_LENGTH = 255

local TOOLTIP = "#showtooltip\n"

local function Fit(command)
	if #TOOLTIP + #command <= MAX_LENGTH then
		return TOOLTIP .. command
	end
	-- Totem names are long in some languages. The tooltip line is the only part that can be
	-- left out.
	if #command <= MAX_LENGTH then
		return command
	end
	return nil, "toolong"
end

--- Returns the text a macro should have, or nil and the reason it can't be built: "nopick",
-- "unknown" or "toolong".
function MacroText.For(kind)
	local Loadout, Spells = ns.Loadout, ns.Spells

	if kind ~= "sequence" then
		local key, reason = Loadout.Castable(kind)
		if not key then
			return nil, reason
		end
		return Fit("/cast " .. Spells.Name(key))
	end

	local names = {}
	for index, key in ipairs(Loadout.SequenceKeys()) do
		names[index] = Spells.Name(key)
	end
	if #names == 0 then
		return nil, "nopick"
	end
	return Fit(("/castsequence reset=%s %s"):format(Loadout.SequenceReset(), table.concat(names, ", ")))
end
