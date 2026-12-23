local _, ns = ...

--- Creates and updates the macros the player opted into, and no others.
--
-- The rules, in order of importance:
--   * A macro is only ever written if the player turned that one on.
--   * Text we didn't write is never replaced without the player confirming it.
--   * A macro the player deleted is not brought back unless they ask.
--   * Nothing is ever deleted. Turning a macro off leaves it as it is.
--
-- For each macro we remember `wanted` (the text we asked for) and `body` (what the game
-- then stored). If the macro no longer matches `body`, the player changed it.

local MacroWriter = {}
ns.MacroWriter = MacroWriter

local QUESTION_MARK_ICON = 134400 -- lets #showtooltip choose the icon

--- Macro names, at most 16 characters. Changing one orphans players' existing macros.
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

--- Position in the macro list, or nil. Looked up each time, because the game re-sorts the
-- list whenever a macro is added.
function MacroWriter.Index(kind)
	local index = GetMacroIndexByName(MacroWriter.NAMES[kind])
	return index ~= 0 and index or nil
end

--- The macro's current text, without trailing blank space.
function MacroWriter.Body(kind)
	local index = MacroWriter.Index(kind)
	local body = index and select(3, GetMacroInfo(index))
	return body and (body:gsub("%s+$", ""))
end

local function HasFreeSlot()
	local _, used = GetNumMacros()
	return used < Constants.MacroConsts.MAX_CHARACTER_MACROS
end

--- What is going on with one macro:
--   off        the player hasn't opted in
--   nopick, unknown, toolong   there is no valid text to write
--   ok         matches the player's choices
--   create, update   will be written at the next opportunity
--   missing    we made it, and it has since been deleted or renamed
--   edited     we made it, and the player has changed it
--   nametaken  the player already has a macro of their own with this name
--   full       no free character macro slot
-- Also returns the text it should have, when there is one.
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

--- Brings one macro up to date if that needs no decision from the player.
-- Only call through ns.Apply, which waits for combat to end.
function MacroWriter.Sync(kind)
	local state, text = MacroWriter.State(kind)
	if state == "create" or state == "update" then
		Write(kind, text)
	elseif state == "ok" and not Records()[kind] then
		Records()[kind] = { wanted = text, body = text }
	end
end

--- Turns a macro on. If it no longer exists, this is the player asking for a new one.
function MacroWriter.OptIn(kind)
	ns.Loadout.SetManaged(kind, true)
	if not MacroWriter.Index(kind) then
		Records()[kind] = nil
	end
end

--- The player asked us to recreate a missing macro, or confirmed replacing its text.
function MacroWriter.Overwrite(kind)
	local body = MacroWriter.Body(kind)
	-- Remembering the present text as ours turns the next Sync into a normal update.
	Records()[kind] = body and { wanted = "", body = body } or nil
end
