local _, ns = ...

--- The colors of warnings. They follow the game's color-blind mode.

local Colors = {}
ns.Colors = Colors

--- Each set has:
--   problem     background colors on the board, by severity. A problem of low severity has none
--   text        text colors in tooltips, by severity
--   assigned, unassigned
--               the flash of a recommended totem
--   alert       the minimap icon when something needs attention
local STANDARD = {
	problem = { high = { 0.9, 0.15, 0.1, 0.35 }, medium = { 1, 0.6, 0.1, 0.3 } },
	text = { high = { 1, 0.3, 0.3 }, medium = { 1, 0.6, 0.2 }, low = { 1, 0.82, 0 } },
	assigned = { 0.3, 0.9, 0.3 },
	unassigned = { 1, 0.15, 0.1 },
	alert = { 1, 0.1, 0.1, 0.9 },
}

--- Orange and blue look different with every common type of color blindness. Red, orange and green
-- don't.
local COLORBLIND = {
	problem = { high = { 1, 0.55, 0, 0.55 }, medium = { 0.2, 0.45, 1, 0.5 } },
	text = { high = { 1, 0.6, 0.1 }, medium = { 0.45, 0.7, 1 }, low = { 1, 1, 0.6 } },
	assigned = { 1, 1, 1 },
	unassigned = { 1, 0.55, 0 },
	alert = { 1, 0.6, 0.1, 0.9 },
}

local isColorblind = false

--- Returns the set to use. Don't keep it, because the player can change the setting at any time.
function Colors.Get()
	return isColorblind and COLORBLIND or STANDARD
end

local function Update()
	local isOn = C_CVar.GetCVarBool("colorblindMode") == true
	if isOn ~= isColorblind then
		isColorblind = isOn
		ns.Group.NotifyChanged() -- redraws the board and the minimap button
	end
end

--- Call at login.
function Colors.Start()
	Update()
	ns.Events.On("CVAR_UPDATE", Update)
end
