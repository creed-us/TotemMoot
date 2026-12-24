--- Test addon for developers. It collects data about how totems and macros behave in the game.
--
-- Results are stored in TotemMootProbeDB, which the client writes to disk on /reload or logout.
-- Players are recorded as unit tokens (raid7, party2), never by name.

local ADDON_NAME = ...

local CALL_SPELLS = { 66842, 66843, 66844 } -- Elements, Ancestors, Spirits
local SLOT_NAMES = { "Fire", "Earth", "Water", "Air" } -- the game's slot order
local SLOTS_PER_PAGE = 4
local BUTTONS_PER_BAR = 12
local PLAYER_BANK = Enum.SpellBookSpellBank.Player
local MAX_ENTRIES = 400
local MESSAGE_PREFIX = "TotemMootProbe"
local TEST_MACRO = "MootProbe"
local IS_SHAMAN = select(2, UnitClass("player")) == "SHAMAN"

-------------------------------------------------------------------------------
-- Recording
-------------------------------------------------------------------------------

local function Say(text, ...)
	if select("#", ...) > 0 then
		text = text:format(...)
	end
	DEFAULT_CHAT_FRAME:AddMessage("|cff0070ddMoot Probe|r: " .. text)
end

local function IsSecret(value)
	return issecretvalue ~= nil and issecretvalue(value)
end

--- Converts a value to one that can safely be compared, printed and saved.
local function Plain(value)
	if IsSecret(value) then
		return "<secret>"
	end
	return value
end

--- Calls fn and returns { ok = true, value } or { ok = false, error }, which can be saved.
local function Try(fn, ...)
	if type(fn) ~= "function" then
		return { ok = false, error = "function missing" }
	end
	local ok, value = pcall(fn, ...)
	if ok then
		return { ok = true, value = Plain(value) }
	end
	return { ok = false, error = tostring(value) }
end

local function Restrictions()
	local active = {}
	for name, id in pairs(Enum.AddOnRestrictionType) do
		active[name] = Try(C_RestrictedActions.IsAddOnRestrictionActive, id).value
	end
	return active
end

local function Record(test, data)
	local log = TotemMootProbeDB.log
	if #log >= MAX_ENTRIES then
		table.remove(log, 1)
	end
	log[#log + 1] = {
		test = test,
		at = date("%Y-%m-%d %H:%M:%S"),
		inCombat = InCombatLockdown(),
		data = data,
	}
	TotemMootProbeDB.done[test] = (TotemMootProbeDB.done[test] or 0) + 1
end

-------------------------------------------------------------------------------
-- spells: totem IDs and ranks, Call slot contents, what each slot accepts
-------------------------------------------------------------------------------

local function CallAction(page, slot)
	local bar = C_ActionBar.GetMultiCastBarIndex()
	return (bar - 1) * BUTTONS_PER_BAR + (page - 1) * SLOTS_PER_PAGE + slot
end

--- Returns the spell ID in a Call slot, nil if it is empty, or "<secret>".
local function ReadSlot(action)
	local kind, id = GetActionInfo(action)
	if IsSecret(kind) or IsSecret(id) then
		return "<secret>"
	end
	return kind == "spell" and id or nil
end

local function TestSpells()
	local result = { accepts = {}, calls = {}, spellbook = {} }
	result.barIndex = Plain(C_ActionBar.GetMultiCastBarIndex())
	result.level = Plain(UnitLevel("player"))
	result.maxCharacterMacros = Constants.MacroConsts.MAX_CHARACTER_MACROS

	for slot, slotName in ipairs(SLOT_NAMES) do
		local accepted = {}
		for _, id in ipairs({ GetMultiCastTotemSpells(slot) }) do
			accepted[#accepted + 1] = {
				id = id,
				name = Plain(C_Spell.GetSpellName(id)),
				-- The tooltip says who the totem affects and what it doesn't stack with.
				description = Try(C_Spell.GetSpellDescription, id).value,
			}
		end
		result.accepts[slotName] = accepted
	end

	for page, id in ipairs(CALL_SPELLS) do
		local slots = {}
		for slot, slotName in ipairs(SLOT_NAMES) do
			slots[slotName] = ReadSlot(CallAction(page, slot))
		end
		result.calls[page] = {
			id = id,
			name = Plain(C_Spell.GetSpellName(id)),
			known = Plain(C_SpellBook.IsSpellKnown(id)),
			levelLearned = Try(C_Spell.GetSpellLevelLearned, id).value,
			firstAction = CallAction(page, 1),
			slots = slots,
		}
	end

	-- Record the whole spellbook, to include passive talents and every rank that is listed.
	for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
		local info = C_SpellBook.GetSpellBookSkillLineInfo(line)
		if info then
			for index = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
				local item = C_SpellBook.GetSpellBookItemInfo(index, PLAYER_BANK)
				if item and item.spellID then
					result.spellbook[#result.spellbook + 1] = {
						id = Plain(item.spellID),
						name = Plain(item.name),
						rank = Plain(item.subName),
						passive = Plain(item.isPassive) or nil,
					}
				end
			end
		end
	end

	Record("spells", result)
	Say("Saved %d spells and the contents of your Call slots.", #result.spellbook)
	for _, slotName in ipairs(SLOT_NAMES) do
		Say("  %s slot accepts %d totems.", slotName, #result.accepts[slotName])
	end
end

-------------------------------------------------------------------------------
-- call: can an addon write a Call slot, in and out of combat?
-------------------------------------------------------------------------------

-- Blocked-action events that fire while a write is being tested.
local blockedActions = {}

-- True from writing the test totem until the result is read. If combat ends in between, the
-- original must not be restored yet, or a successful write would be recorded as failed.
local awaitingResult = false

--- Finds a filled Call slot for which a second totem is available. Empty slots are not used,
-- because it wasn't known how to empty one again.
local function FindSwap()
	for page = 1, #CALL_SPELLS do
		for slot in ipairs(SLOT_NAMES) do
			local action = CallAction(page, slot)
			local current = ReadSlot(action)
			if type(current) == "number" then
				for _, id in ipairs({ GetMultiCastTotemSpells(slot) }) do
					if id ~= current then
						return action, current, id
					end
				end
			end
		end
	end
end

--- Restores the original totem. The task stays saved until the result is confirmed, so that it
-- can be completed later if combat or a /reload interrupts it.
local function RestoreSlot()
	local job = TotemMootProbeCharDB.restore
	if not job then
		return
	end

	pcall(SetMultiCastSpell, job.action, job.spell)
	C_Timer.After(0.5, function()
		if TotemMootProbeCharDB.restore ~= job then
			return
		end
		if ReadSlot(job.action) == job.spell then
			TotemMootProbeCharDB.restore = nil
			Say("Your original totem is back in the Call slot.")
		elseif InCombatLockdown() then
			Say("Your original totem will be put back when combat ends.")
		else
			Say(
				"Could not put %s back. Please set that Call slot by hand.",
				C_Spell.GetSpellName(job.spell) or job.spell
			)
		end
	end)
end

local function TestCall()
	if TotemMootProbeCharDB.restore then
		Say("Still putting back the last test's totem. Try again out of combat.")
		RestoreSlot()
		return
	end

	local action, original, replacement = FindSwap()
	if not action then
		Say("Needs a Call slot holding a totem, and a second totem known for that element.")
		return
	end

	local startedInCombat = InCombatLockdown()
	wipe(blockedActions)
	TotemMootProbeCharDB.restore = { action = action, spell = original }
	awaitingResult = true
	local write = Try(SetMultiCastSpell, action, replacement)

	C_Timer.After(0.5, function()
		awaitingResult = false
		local after = ReadSlot(action)
		local result = {
			startedInCombat = startedInCombat,
			action = action,
			original = original,
			replacement = replacement,
			after = after,
			changed = after == replacement,
			call = write,
			blocked = CopyTable(blockedActions),
		}
		Record(startedInCombat and "call-combat" or "call", result)
		Say(
			"Call slot write %s: %s",
			startedInCombat and "in combat" or "out of combat",
			result.changed and "worked" or "did NOT work"
		)
		RestoreSlot()
	end)
end

-------------------------------------------------------------------------------
-- macro: create, edit, length limit, delete
-------------------------------------------------------------------------------

local function TestMacro()
	if InCombatLockdown() then
		Say("Run this one out of combat.")
		return
	end
	if GetMacroIndexByName(TEST_MACRO) ~= 0 then
		Say("You already have a macro named %s. Delete it and try again.", TEST_MACRO)
		return
	end

	local _, characterMacros = GetNumMacros()
	if characterMacros >= Constants.MacroConsts.MAX_CHARACTER_MACROS then
		Say("Needs one free character macro slot.")
		return
	end

	local result = { characterMacros = characterMacros }
	result.create = Try(CreateMacro, TEST_MACRO, "INV_Misc_QuestionMark", "#showtooltip", true)
	local index = GetMacroIndexByName(TEST_MACRO)
	result.index = index

	if index ~= 0 then
		result.edit = Try(EditMacro, index, nil, nil, "/say " .. ("x"):rep(300))
		index = GetMacroIndexByName(TEST_MACRO)
		local body = select(3, GetMacroInfo(index))
		result.savedLength = type(body) == "string" and #body or nil
		result.delete = Try(DeleteMacro, index)
		result.leftBehind = GetMacroIndexByName(TEST_MACRO) ~= 0
	end

	Record("macro", result)
	Say(
		"Macros: create %s, edit %s, 305 characters saved as %s.",
		result.index ~= 0 and "worked" or "failed",
		result.edit and result.edit.ok and "worked" or "failed",
		tostring(result.savedLength)
	)
	if result.leftBehind then
		Say("The test macro %s is still there. Please delete it.", TEST_MACRO)
	end
end

-------------------------------------------------------------------------------
-- buffs: who does a totem affect, and what stacks?
-------------------------------------------------------------------------------

local function GroupUnits()
	local units = {}
	if IsInRaid() then
		for index = 1, GetNumGroupMembers() do
			local _, _, subgroup = GetRaidRosterInfo(index)
			units[#units + 1] = { token = "raid" .. index, group = Plain(subgroup) }
		end
	else
		units[1] = { token = "player", group = 1 }
		for index = 1, GetNumSubgroupMembers() do
			units[#units + 1] = { token = "party" .. index, group = 1 }
		end
	end
	return units
end

--- Returns the helpful auras on a unit as { ["spellID:name"] = { count, values } }. A count
-- above 1 means separate copies, which is how a stacking buff would appear.
local function ReadBuffs(unit)
	local buffs = {}
	for index = 1, 60 do
		local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, index, "HELPFUL")
		if not ok then
			return nil, tostring(aura)
		end
		if IsSecret(aura) then
			return nil, "aura is secret"
		end
		if not aura then
			break
		end
		if IsSecret(aura.spellId) or IsSecret(aura.name) then
			return nil, "aura fields are secret"
		end

		local key = aura.spellId .. ":" .. aura.name
		local entry = buffs[key] or { count = 0, values = {} }
		entry.count = entry.count + 1
		if not IsSecret(aura.points) and type(aura.points) == "table" then
			for _, value in ipairs(aura.points) do
				entry.values[#entry.values + 1] = Plain(value)
			end
		end
		buffs[key] = entry
	end
	return buffs
end

local baseline

local function TestBuffsBefore()
	baseline = {}
	local unreadable = 0
	for _, unit in ipairs(GroupUnits()) do
		local buffs = ReadBuffs(unit.token)
		if not buffs then
			unreadable = unreadable + 1
		end
		baseline[unit.token] = buffs or {}
	end
	Say("Remembered everyone's buffs. Drop the totem, wait 5 seconds, then type /mootprobe after <what you dropped>")
	if unreadable > 0 then
		Say("%d players could not be read. Leave combat and try again.", unreadable)
	end
end

local function TestBuffsAfter(label)
	if not baseline then
		Say("Type /mootprobe before first, with no totems down.")
		return
	end
	if label == "" then
		Say("Add what you dropped, for example: /mootprobe after windfury")
		return
	end

	local result = { label = label, units = {} }
	local gained = {} -- [buff] = { [group] = number of players }

	for _, unit in ipairs(GroupUnits()) do
		local buffs, problem = ReadBuffs(unit.token)
		local entry = {
			unit = unit.token,
			group = unit.group,
			isMe = Plain(UnitIsUnit(unit.token, "player")),
			problem = problem,
			gained = {},
		}
		for key, buff in pairs(buffs or {}) do
			local before = baseline[unit.token] and baseline[unit.token][key]
			if not before or before.count < buff.count then
				entry.gained[key] = buff
				gained[key] = gained[key] or {}
				gained[key][unit.group] = (gained[key][unit.group] or 0) + 1
			end
		end
		result.units[#result.units + 1] = entry
	end

	Record("buffs", result)
	Say('Saved "%s". New buffs since /mootprobe before:', label)
	local any = false
	for key, groups in pairs(gained) do
		any = true
		local parts = {}
		for group, players in pairs(groups) do
			parts[#parts + 1] = ("group %s: %d"):format(tostring(group), players)
		end
		table.sort(parts)
		Say("  %s (%s)", key, table.concat(parts, ", "))
	end
	if not any then
		Say("  none")
	end
end

-------------------------------------------------------------------------------
-- messages: when are addon messages restricted?
-------------------------------------------------------------------------------

local lastLockState

--- Records the restriction state and the result of a test message at each event that may have
-- changed it. The message is whispered to the player's own character, so no one else receives
-- it.
local function CheckMessages(trigger, always)
	local locked = Try(C_ChatInfo.InChatMessagingLockdown).value
	if not always and locked == lastLockState then
		return
	end
	lastLockState = locked

	local name, realm = UnitFullName("player")
	local send
	if IsSecret(name) or IsSecret(realm) or not name then
		send = { ok = false, error = "own name unavailable" }
	else
		local target = realm and realm ~= "" and (name .. "-" .. realm) or name
		send = Try(C_ChatInfo.SendAddonMessage, MESSAGE_PREFIX, "test", "WHISPER", target)
	end

	local _, instanceType = GetInstanceInfo()
	Record("messages", {
		trigger = trigger,
		locked = locked,
		send = send,
		instanceType = Plain(instanceType),
		restrictions = Restrictions(),
	})
	return locked, send
end

local function TestMessages()
	local locked, send = CheckMessages("command", true)
	Say(
		"Addon messages locked: %s. Send result: %s (0 means sent).",
		tostring(locked),
		tostring(send.ok and send.value or send.error)
	)
	Say("Lock changes are recorded automatically while you play.")
end

-------------------------------------------------------------------------------
-- Commands
-------------------------------------------------------------------------------

local CHECKLIST = {
	{ "spells", "/mootprobe spells" },
	{ "call", "/mootprobe call (out of combat)" },
	{ "call-combat", "/mootprobe call (while in combat)" },
	{ "macro", "/mootprobe macro" },
	{ "messages", "/mootprobe messages, then play normally" },
	{ "buffs", "/mootprobe before, drop a totem, /mootprobe after <name>" },
}

local function ShowChecklist()
	for _, item in ipairs(CHECKLIST) do
		local times = TotemMootProbeDB.done[item[1]]
		Say("%s %s", times and ("|cff40ff40done x" .. times .. "|r") or "|cffff8040to do|r", item[2])
	end
	Say("Type /reload when finished so the results are saved.")
end

local commands = {
	[""] = ShowChecklist,
	spells = TestSpells,
	call = TestCall,
	macro = TestMacro,
	before = TestBuffsBefore,
	after = TestBuffsAfter,
	messages = TestMessages,
}

-- The totem and Call tests need a shaman. The others work on any character.
local SHAMAN_ONLY = { spells = true, call = true }

SLASH_TOTEMMOOTPROBE1 = "/mootprobe"
SlashCmdList.TOTEMMOOTPROBE = function(input)
	local word, rest = input:match("^%s*(%S*)%s*(.-)%s*$")
	word = word:lower()
	local command = commands[word]
	if not command then
		Say('Unknown test "%s". Type /mootprobe for the list.', word)
		return
	end
	if SHAMAN_ONLY[word] and not IS_SHAMAN then
		Say("Log in on a shaman for this one.")
		return
	end
	command(rest)
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------

local frame = CreateFrame("Frame")

local function OnEvent(_, event, first, second)
	if event == "ADDON_LOADED" then
		if first ~= ADDON_NAME then
			return
		end
		TotemMootProbeDB = TotemMootProbeDB or {}
		TotemMootProbeCharDB = TotemMootProbeCharDB or {}
		TotemMootProbeDB.log = TotemMootProbeDB.log or {}
		TotemMootProbeDB.done = TotemMootProbeDB.done or {}
		TotemMootProbeDB.build = table.concat({ GetBuildInfo() }, " ")
		C_ChatInfo.RegisterAddonMessagePrefix(MESSAGE_PREFIX)
	elseif event == "PLAYER_LOGIN" then
		Say("Loaded. Type /mootprobe for the checklist.")
	elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
		if first == ADDON_NAME then
			blockedActions[#blockedActions + 1] = event .. ": " .. tostring(second)
		end
	else
		if
			(event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_ENTERING_WORLD")
			and TotemMootProbeCharDB.restore
			and not awaitingResult
		then
			RestoreSlot()
		end
		CheckMessages(event)
		-- A restriction can begin or end shortly after the event that caused it.
		C_Timer.After(1, function()
			CheckMessages(event .. " +1s")
		end)
	end
end

frame:SetScript("OnEvent", OnEvent)
for _, event in ipairs({
	"ADDON_LOADED",
	"PLAYER_LOGIN",
	"PLAYER_ENTERING_WORLD",
	"PLAYER_REGEN_DISABLED",
	"PLAYER_REGEN_ENABLED",
	"ENCOUNTER_START",
	"ENCOUNTER_END",
	"ADDON_RESTRICTION_STATE_CHANGED",
	"ADDON_ACTION_BLOCKED",
	"ADDON_ACTION_FORBIDDEN",
}) do
	frame:RegisterEvent(event)
end
