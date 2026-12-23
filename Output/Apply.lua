local _, ns = ...

--- Decides when macros and Calls may be written. The only caller of the writers' Sync.
--
-- The game blocks both in combat. Macros also wait while the player is partway through a
-- change in Blizzard's macro window: any macro change makes that window reload its text
-- box, which would lose what they typed.

local Apply = {}
ns.Apply = Apply

local Events = ns.Events
local SPELLS_CHANGED_DELAY = 1 -- seconds; the event arrives in bursts

local waiting -- nil, "combat" or "macrowindow"
local hookedMacroWindow = false
local spellCheckScheduled = false
local requestScheduled = false

--- Set by the window, to redraw after anything is written.
Apply.onApplied = nil

--- Trailing blank space is ignored, because the game may drop it when saving.
local function Trimmed(text)
	return ((text or ""):gsub("%s+$", ""))
end

--- True while the macro window holds unsaved text, or its name and icon popup is open.
-- The window's own `textChanged` can't be used: it is also set just by selecting a macro.
local function EditingMacro()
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
	Events.On("UPDATE_MACROS", OnEditingMayHaveEnded) -- fires when the player saves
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

--- Why writing is on hold, or nil.
function Apply.WaitingFor()
	return waiting
end

--- Brings everything the player opted into up to date, now or as soon as it's allowed.
function Apply.Request()
	if InCombatLockdown() then
		waiting = "combat"
		Events.On("PLAYER_REGEN_ENABLED", OnCombatEnded)
	else
		if EditingMacro() then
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

	-- New ranks and talents matter only to someone who has opted in.
	if ns.Loadout.ManagesAnything() then
		Events.On("SPELLS_CHANGED", OnSpellsChanged)
	else
		Events.Off("SPELLS_CHANGED", OnSpellsChanged)
	end

	if Apply.onApplied then
		Apply.onApplied()
	end
end

--- As Request, but on the next frame. For use in response to UPDATE_MACROS: the game sends
-- it while the macro window is still in the middle of saving, and adding a macro then
-- would re-sort the list under it.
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

--- Call at login on a shaman. The macro list and spellbook can still be loading, so the
-- first check waits for SPELLS_CHANGED rather than running straight away.
function Apply.Start()
	local call = ns.Settings.character.call
	local restoring = call.active ~= nil and call.active ~= call.page
	if ns.Loadout.ManagesAnything() or restoring then
		OnSpellsChanged()
	end
end
