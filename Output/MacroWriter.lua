local _, ns = ...

--- Creates and updates the macros the player has turned on.
--
-- Rules:
--   * A macro is written only while the player has it turned on.
--   * Text that the addon didn't write is replaced only after the player confirms.
--   * A macro the player has deleted is created again only at their request.
--   * Macros are never deleted. Turning one off leaves it unchanged.
--
-- Two texts are stored for each macro: `wanted`, the text that was requested, and `body`, the
-- text the game stored. If the macro no longer matches `body`, the player has edited it.

local MacroWriter = {}
ns.MacroWriter = MacroWriter

local OPEN_MACRO = "Totem Moot"
local QUESTION_MARK_ICON = 134400 -- with this icon, #showtooltip determines the one displayed

--- Macro names, limited to 16 characters. If one is changed, the addon no longer recognizes
-- macros created under the old name.
MacroWriter.NAMES = {
	sequence = "Moot Sequence",
	earth = "Moot Earth",
	fire = "Moot Fire",
	water = "Moot Water",
	air = "Moot Air",
}

local function Records()
	return ns.Settings.character.macros
end

--- Returns the macro's index, or nil. The index is looked up on every call, because the game
-- re-sorts the list when a macro is added.
function MacroWriter.Index(kind)
	local index = GetMacroIndexByName(MacroWriter.NAMES[kind])
	return index ~= 0 and index or nil
end

--- Returns the macro's current text without trailing whitespace.
function MacroWriter.Body(kind)
	local index = MacroWriter.Index(kind)
	local body = index and select(3, GetMacroInfo(index))
	return body and (body:gsub("%s+$", ""))
end

local function HasFreeSlot()
	local _, used = GetNumMacros()
	return used < Constants.MacroConsts.MAX_CHARACTER_MACROS
end

--- Returns the state of one macro, and the text it should have, if there is one. States:
--
--   off        the macro isn't turned on
--   nopick, unknown, toolong
--              the text can't be built; see MacroText
--   ok         the macro is up to date
--   create, update
--              the macro will be written at the next update
--   missing    the macro was created by the addon and has been deleted or renamed
--   edited     the macro was created by the addon and has been edited by the player
--   nametaken  the player has a macro of their own with this name
--   full       there is no free character macro slot
function MacroWriter.State(kind)
	if not ns.Loadout.IsManaged(kind) then
		return "off"
	end

	local text, reason = ns.MacroText.For(kind)
	if not text then
		return reason
	end

	local body, record = MacroWriter.Body(kind), Records()[kind]
	if not body then
		if record then
			return "missing", text
		end
		return HasFreeSlot() and "create" or "full", text
	end
	if body == text then
		return "ok", text
	end
	if not record then
		return "nametaken", text
	end
	if body ~= record.body then
		return "edited", text
	end
	return record.wanted == text and "ok" or "update", text
end

local function Write(kind, text)
	local index = MacroWriter.Index(kind)
	if index then
		EditMacro(index, nil, nil, text)
	else
		CreateMacro(MacroWriter.NAMES[kind], QUESTION_MARK_ICON, text, true)
	end
	Records()[kind] = { wanted = text, body = MacroWriter.Body(kind) }
end

--- Creates a macro that opens and closes the window, for all of the player's characters. Returns the key
-- of the text that describes the result. Unlike the other macros, the addon never changes this one.
function MacroWriter.CreateOpenMacro()
	if InCombatLockdown() then
		return "OPEN_MACRO_COMBAT"
	elseif GetMacroIndexByName(OPEN_MACRO) ~= 0 then
		return "OPEN_MACRO_EXISTS"
	elseif ns.Apply.IsEditingMacro() then
		return "OPEN_MACRO_EDITING"
	elseif GetNumMacros() >= Constants.MacroConsts.MAX_ACCOUNT_MACROS then
		return "OPEN_MACRO_FULL"
	end
	CreateMacro(OPEN_MACRO, ns.Spells.Icon("windfury"), "/moot", false)
	return "OPEN_MACRO_CREATED"
end

--- Creates or updates one macro, unless its state requires a decision from the player. Only call
-- this through ns.Apply, which waits for combat to end.
function MacroWriter.Sync(kind)
	local state, text = MacroWriter.State(kind)
	if state == "create" or state == "update" then
		Write(kind, text)
	elseif state == "ok" and not Records()[kind] then
		Records()[kind] = { wanted = text, body = text }
	end
end

--- Turns a macro on. If it was created before and no longer exists, it will be created again.
function MacroWriter.OptIn(kind)
	ns.Loadout.SetManaged(kind, true)
	if not MacroWriter.Index(kind) then
		Records()[kind] = nil
	end
end

--- Recreates a missing macro or replaces its text. Call this after the player confirms it.
function MacroWriter.Overwrite(kind)
	local body = MacroWriter.Body(kind)
	-- Storing the current text as `body` makes the next Sync treat this as a normal update.
	Records()[kind] = body and { wanted = "", body = body } or nil
end
