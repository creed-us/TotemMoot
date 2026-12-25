---@diagnostic disable: lowercase-global
--- A simulated shaman, with spells, macros and Call slots that behave as measured in the game.
-- Writing in combat raises an error, so a test fails if the addon doesn't wait.

local client = require("client")

local M = {}

-- [first rank] = { name, slot, highest rank }
local SPELLS = {
	[8075] = { "Strength of Earth Totem", 2, 10442 },
	[8143] = { "Tremor Totem", 2, 8143 },
	[3599] = { "Searing Totem", 1, 10438 },
	[5675] = { "Mana Spring Totem", 3, 10497 },
	[8512] = { "Windfury Totem", 4, 10614 },
	[8177] = { "Grounding Totem", 4, 8177 },
}
local COOLDOWNS = { [8177] = 15000 }

--- Starts the addon for a shaman who has just logged in, with the window code loaded.
-- `before(c)` can change the client before anything loads, for example to put the player in a
-- group.
function M.Start(before)
	local c = client.New()
	if before then
		before(c)
	end
	c.macros = {} -- array of { name, body }, sorted by name as the game does
	c.slots = {} -- [action] = spell ID
	c.writes = 0 -- number of macro and Call writes
	c.forgotten = {} -- [first rank] = true for totems not learned
	c.calls = { [66842] = true, [66843] = true }

	local names, highest = {}, {}
	for first, spell in pairs(SPELLS) do
		names[first], names[spell[3]] = spell[1], spell[1]
		highest[first] = spell[3]
	end
	names[66842], names[66843] = "Call of the Elements", "Call of the Ancestors"
	names[19888], names[19891] = "Frost Resistance Aura", "Fire Resistance Aura"
	names[20043] = "Aspect of the Wild"

	local function Write()
		assert(not c.inCombat, "wrote during combat")
		c.writes = c.writes + 1
	end

	Constants = { MacroConsts = { MAX_ACCOUNT_MACROS = 120, MAX_CHARACTER_MACROS = 30 } }
	C_ActionBar = {
		GetMultiCastBarIndex = function()
			return 12
		end,
	}
	C_Spell = {
		GetSpellName = function(id)
			return names[id]
		end,
		GetSpellTexture = function()
			return 1
		end,
	}
	C_SpellBook = {
		IsSpellKnown = function(id)
			return c.calls[id] or (SPELLS[id] ~= nil and not c.forgotten[id])
		end,
	}
	GetSpellBaseCooldown = function(id)
		return COOLDOWNS[id] or 0
	end
	GetMultiCastTotemSpells = function(slot)
		local list = {}
		for first, spell in pairs(SPELLS) do
			if spell[2] == slot and not c.forgotten[first] then
				list[#list + 1] = highest[first]
			end
		end
		return unpack(list)
	end

	GetActionInfo = function(action)
		if c.slots[action] then
			return "spell", c.slots[action]
		end
	end
	SetMultiCastSpell = function(action, spell)
		Write()
		c.slots[action] = spell ~= 0 and spell or nil
	end

	local function Sort()
		table.sort(c.macros, function(a, b)
			return a.name < b.name
		end)
	end
	c.accountMacros = {} -- array of { name, body }
	GetMacroIndexByName = function(name)
		for index, macro in ipairs(c.accountMacros) do
			if macro.name == name then
				return index
			end
		end
		for index, macro in ipairs(c.macros) do
			if macro.name == name then
				return 120 + index
			end
		end
		return 0
	end
	GetMacroInfo = function(index)
		local macro = c.macros[index - 120]
		return macro.name, 1, macro.body
	end
	GetNumMacros = function()
		return c.fullAccount and 120 or #c.accountMacros, c.fullMacros and 30 or #c.macros
	end
	CreateMacro = function(name, _, body, perCharacter)
		Write()
		assert(#name <= 16 and #body <= 255)
		if not perCharacter then
			table.insert(c.accountMacros, { name = name, body = body })
			return #c.accountMacros
		end
		table.insert(c.macros, { name = name, body = body })
		Sort()
		return GetMacroIndexByName(name)
	end
	EditMacro = function(index, name, icon, body)
		Write()
		assert(name == nil and icon == nil, "the player's name and icon are kept")
		c.macros[index - 120].body = body
	end
	PickupMacro = function(index)
		c.pickedUp = c.macros[index - 120].name
	end

	function c:Macro(name)
		for _, macro in ipairs(self.macros) do
			if macro.name == name then
				return macro.body
			end
		end
	end
	function c:SetMacro(name, body)
		self:DeleteMacro(name)
		table.insert(self.macros, { name = name, body = body })
		Sort()
	end
	function c:DeleteMacro(name)
		for index = #self.macros, 1, -1 do
			if self.macros[index].name == name then
				table.remove(self.macros, index)
			end
		end
	end
	--- Opens the game's macro window with one of the player's own macros selected.
	function c:OpenMacroWindow()
		self:SetMacro("A mine", "/dance") -- sorts first, so its index doesn't change
		MacroFrame, MacroPopupFrame, MacroFrameText = client.NewWidget(), client.NewWidget(), client.NewWidget()
		MacroPopupFrame:Hide()
		MacroFrameText:SetText("/dance")
		MacroFrame.GetSelectedIndex = function()
			return 1
		end
		MacroFrame.GetMacroDataIndex = function(_, index)
			return 120 + index
		end
	end
	function c:EnterCombat()
		self.inCombat = true
	end
	function c:LeaveCombat()
		self.inCombat = false
		self:Fire("PLAYER_REGEN_ENABLED")
	end

	local ns = c:Load("TotemMoot", client.TocFiles("TotemMoot.toc"))
	c:Fire("ADDON_LOADED", "TotemMoot")
	c:Fire("PLAYER_LOGIN")
	c:Fire("PLAYER_ENTERING_WORLD", not c.reloading, c.reloading or false)
	return c, ns
end

return M
