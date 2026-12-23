local _, ns = ...

--- Builds the text of each managed macro.

local MacroText = {}
ns.MacroText = MacroText

--- The game keeps 255 characters. Counted in bytes, which is never too generous.
local MAX_LENGTH = 255

local TOOLTIP = "#showtooltip\n"

local function Fit(command)
	if #TOOLTIP + #command <= MAX_LENGTH then
		return TOOLTIP .. command
	end
	-- Long names in some languages: the tooltip line is the only part that can go.
	if #command <= MAX_LENGTH then
		return command
	end
	return nil, "toolong"
end

--- The text a macro should have now, or nil and why it can't be built:
-- "nopick", "unknown" or "toolong".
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
