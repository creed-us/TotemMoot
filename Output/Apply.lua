local _, ns = ...

--- Schedules macro and Call updates. The Sync functions of both writers are only called from
-- this file.
--
-- The game doesn't allow either in combat. Macro updates also wait while the player has unsaved
-- changes in the game's macro window, because that window reloads its text box whenever any
-- macro changes and the unsaved text would be lost.

local Apply = {}
ns.Apply = Apply

local Events = ns.Events
local SPELLS_CHANGED_DELAY = 1 -- seconds; SPELLS_CHANGED fires several times in a row

local waiting -- nil, "combat" or "macrowindow"
local hookedMacroWindow = false
local spellCheckScheduled = false
local requestScheduled = false

--- Set by the window to redraw after an update.
Apply.onApplied = nil

--- Trailing whitespace is ignored, because the game may remove it when saving.
local function Trimmed(text)
	return ((text or ""):gsub("%s+$", ""))
end

--- True if the macro window has unsaved text, or if its name and icon popup is open. The
-- window's own `textChanged` flag can't be used, because selecting a macro also sets it.
function Apply.IsEditingMacro()
	if not MacroFrame or not MacroFrame:IsShown() then
		return false
	end
	if MacroPopupFrame:IsShown() then
		return true
	end
	local selected = MacroFrame:GetSelectedIndex()
	if not selected then
		return false
	end
	local _, _, saved = GetMacroInfo(MacroFrame:GetMacroDataIndex(selected))
	return Trimmed(MacroFrameText:GetText()) ~= Trimmed(saved)
end

local function OnCombatEnded()
	Events.Off("PLAYER_REGEN_ENABLED", OnCombatEnded)
	Apply.Request()
end

local function OnEditingMayHaveEnded()
	if waiting == "macrowindow" then
		Apply.RequestSoon()
	end
end

local function WatchMacroWindow()
	Events.On("UPDATE_MACROS", OnEditingMayHaveEnded) -- fires when the player saves a macro
	if not hookedMacroWindow then
		hookedMacroWindow = true
		MacroFrame:HookScript("OnHide", OnEditingMayHaveEnded)
		MacroPopupFrame:HookScript("OnHide", OnEditingMayHaveEnded)
	end
end

local function OnSpellsChanged()
	if spellCheckScheduled then
		return
	end
	spellCheckScheduled = true
	C_Timer.After(SPELLS_CHANGED_DELAY, function()
		spellCheckScheduled = false
		Apply.Request()
	end)
end

--- Returns the reason updates are waiting, "combat" or "macrowindow", or nil.
function Apply.WaitingFor()
	return waiting
end

--- Updates everything the player has turned on, immediately or as soon as the game allows it.
function Apply.Request()
	if InCombatLockdown() then
		waiting = "combat"
		Events.On("PLAYER_REGEN_ENABLED", OnCombatEnded)
	else
		if Apply.IsEditingMacro() then
			waiting = "macrowindow"
			WatchMacroWindow()
		else
			waiting = nil
			Events.Off("UPDATE_MACROS", OnEditingMayHaveEnded)
			for _, kind in ipairs(ns.Loadout.MACRO_KINDS) do
				ns.MacroWriter.Sync(kind)
			end
		end
		ns.CallWriter.Sync()
	end

	-- New ranks and talents only matter if a macro or Call is turned on.
	if ns.Loadout.ManagesAnything() then
		Events.On("SPELLS_CHANGED", OnSpellsChanged)
	else
		Events.Off("SPELLS_CHANGED", OnSpellsChanged)
	end

	if Apply.onApplied then
		Apply.onApplied()
	end
end

--- Same as Request, but runs on the next frame. Use this when handling UPDATE_MACROS. The game
-- fires that event before the macro window has finished saving, and creating a macro at that
-- point would re-sort the list while the window is using it.
function Apply.RequestSoon()
	if requestScheduled then
		return
	end
	requestScheduled = true
	C_Timer.After(0, function()
		requestScheduled = false
		Apply.Request()
	end)
end

--- Call at login on a shaman. The first update waits for SPELLS_CHANGED, because the macro list
-- and spellbook may not have loaded yet.
function Apply.Start()
	local call = ns.Settings.character.call
	local restoring = call.active ~= nil and call.active ~= call.page
	if ns.Loadout.ManagesAnything() or restoring then
		OnSpellsChanged()
	end
end
