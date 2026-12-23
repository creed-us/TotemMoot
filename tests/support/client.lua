---@diagnostic disable: lowercase-global
--- A pretend WoW client, just big enough to load and drive the addon.
--
-- client.New() resets every stubbed global and returns the client's state. Specs change
-- that state (client.inCombat = true), fire events, and run timers by hand.

local M = {}

--- Reads the .lua files a TOC loads, in order, with forward slashes.
function M.TocFiles(tocPath)
	local files = {}
	for line in io.lines(tocPath) do
		line = line:gsub("[\r\n]+$", "")
		if line ~= "" and not line:match("^#") then
			files[#files + 1] = (line:gsub("\\", "/"))
		end
	end
	return files
end

--- A stand-in for any frame, texture or text. It remembers what specs look at (scripts,
-- text, shown, checked, enabled, menu); every other method does nothing.
--
-- As in the game, OnShow and OnHide run when a frame really appears or disappears, which
-- includes its parent being shown or hidden.
function M.NewWidget(parent)
	local widget = {
		events = {}, scripts = {}, shown = true, enabled = true, parent = parent, children = {},
	}
	if parent then
		table.insert(parent.children, widget)
	end
	widget.ScrollBar = parent and M.NewWidget() or nil

	local function Announce(frame, script)
		if frame.scripts[script] then frame.scripts[script](frame) end
		for _, child in ipairs(frame.children) do
			if child.shown then Announce(child, script) end
		end
	end
	function widget:IsVisible()
		return self.shown and (not self.parent or self.parent:IsVisible())
	end

	function widget:RegisterEvent(event) self.events[event] = true end
	function widget:UnregisterEvent(event) self.events[event] = nil end
	function widget:SetScript(name, script) self.scripts[name] = script end
	function widget:HookScript(name, script)
		local original = self.scripts[name]
		self.scripts[name] = function(...)
			if original then original(...) end
			script(...)
		end
	end

	function widget:GetScript(name) return self.scripts[name] end
	function widget:IsShown() return self.shown end
	function widget:SetShown(shown)
		shown = shown and true or false
		if shown ~= self.shown then
			self.shown = shown
			if not self.parent or self.parent:IsVisible() then
				Announce(self, shown and "OnShow" or "OnHide")
			end
		end
	end
	function widget:Show() self:SetShown(true) end
	function widget:Hide() self:SetShown(false) end

	function widget:SetPoint(...) self.point = { ... } end
	function widget:GetPoint() return unpack(self.point or {}) end
	function widget:GetParent() return self.parent end
	function widget:SetParent(new) self.parent = new end
	function widget:SetTexture(texture) self.texture = texture end
	function widget:SetAtlas(atlas) self.atlas = atlas end
	function widget:SetText(text) self.text_ = text end
	function widget:GetText() return self.text_ end
	function widget:SetChecked(checked) self.checked = checked end
	function widget:GetChecked() return self.checked end
	function widget:LockHighlight() self.highlighted = true end
	function widget:UnlockHighlight() self.highlighted = false end
	function widget:SetVerticalScroll(offset) self.scroll = offset end
	function widget:GetVerticalScroll() return self.scroll or 0 end
	function widget:SetEnabled(enabled) self.enabled = enabled end

	-- Like the real dropdown, the menu is built as soon as it is set up.
	function widget:SetupMenu(generator)
		self.generator = generator
		self:GenerateMenu()
	end
	function widget:GenerateMenu()
		self.options, self.titles = {}, {}
		self.generator(self, {
			CreateTitle = function(_, text) table.insert(self.titles, text) end,
			CreateButton = function(_, label)
				local submenu = M.NewWidget()
				self.submenus = self.submenus or {}
				self.submenus[label] = submenu
				local root
				submenu:SetupMenu(function(_, inner) root = inner end)
				return root
			end,
			CreateCheckbox = function(_, label, isSelected, select, data)
				table.insert(self.options, {
					label = label,
					selected = isSelected(data),
					pick = function() select(data) end,
				})
			end,
			CreateRadio = function(_, label, isSelected, select, data)
				table.insert(self.options, {
					label = label,
					selected = isSelected(data),
					pick = function() select(data) end,
				})
			end,
		})
	end

	return setmetatable(widget, {
		__index = function(_, key)
			if key:match("^Create") or key:match("^Get.*Texture$") then
				return function() return M.NewWidget() end
			elseif key:match("^%u") then
				return function() end
			end
		end,
	})
end

function M.New()
	local client = {
		class = "SHAMAN",
		chat = {},
		frames = {},
		timers = {},
		inCombat = false,
		inGroup = false,
		inRaid = false,
	}

	wipe = function(t)
		for key in pairs(t) do
			t[key] = nil
		end
		return t
	end

	CreateFrame = function(_, name, parent)
		local frame = M.NewWidget(parent)
		client.frames[#client.frames + 1] = frame
		if name then
			_G[name] = frame
		end
		return frame
	end

	DEFAULT_CHAT_FRAME = {
		AddMessage = function(_, text) client.chat[#client.chat + 1] = text end,
	}
	C_Timer = {
		After = function(_, callback) client.timers[#client.timers + 1] = callback end,
	}
	C_AddOns = { GetAddOnMetadata = function() return "1.2.3" end }
	SlashCmdList = {}

	-- client.group is an array of { first, surname, class, rank, group, online }. In a group of five,
	-- as in the game, "party1" is the first member who isn't us.
	client.me = { first = "Thrainn", surname = "Mysticae" }
	client.group = {}
	local function Member(unit)
		if unit == "player" then
			return client.me
		end
		local kind, index = unit:match("^(%a+)(%d+)$")
		index = tonumber(index)
		if kind == "raid" then
			return client.group[index]
		end
		for _, member in ipairs(client.group) do
			if member ~= client.me then
				index = index - 1
				if index == 0 then return member end
			end
		end
	end
	UNKNOWNOBJECT = "Unknown"
	UnitName = function(unit)
		local member = Member(unit)
		return member and member.first, member and member.surname
	end
	UnitClass = function(unit)
		return "Localized", unit == "player" and client.class or Member(unit).class
	end
	UnitIsConnected = function(unit) return Member(unit).online ~= false end
	UnitGroupRolesAssigned = function(unit) return Member(unit).role or "NONE" end
	TANK, HEALER, DAMAGER = "Tank", "Healer", "Damage"
	GetMicroIconForRole = function(role) return "icon-" .. role end
	UnitIsGroupLeader = function(unit) return Member(unit).rank == 2 end
	GetNumGroupMembers = function() return #client.group end
	GetRaidRosterInfo = function(index)
		local member = client.group[index]
		return member.first, member.rank or 0, member.group or 1
	end
	LE_PARTY_CATEGORY_INSTANCE = 2
	IsInGroup = function(category) return client.inGroup and category == nil end
	IsInRaid = function() return client.inRaid end

	client.now = 1000000
	GetInstanceInfo = function() return "", "none", 0, "", 0, 0, false, client.instance or 0 end
	GetRealZoneText = function() return client.zone or "" end
	UnitGUID = function(unit) return unit == "target" and client.target or nil end
	UnitIsDead = function() return client.targetIsDead == true end
	strsplit = function(separator, text)
		local parts = {}
		for part in text:gmatch("[^" .. separator .. "]+") do
			parts[#parts + 1] = part
		end
		return unpack(parts)
	end
	GetServerTime = function() return math.floor(client.now) end
	GetTime = function() return client.now end
	date = os.date
	client.addonMessages = {}
	Enum = { SendAddonMessageResult = {
		Success = 0, AddonMessageThrottle = 3, NotInGroup = 5, ChannelThrottle = 8,
		GeneralError = 9, AddOnMessageLockdown = 11,
	} }
	C_ChatInfo = {
		RegisterAddonMessagePrefix = function() end,
		InChatMessagingLockdown = function() return client.locked or false end,
		SendAddonMessage = function(_, text)
			assert(#text <= 255, "message too long")
			if client.sendResult then return client.sendResult end
			table.insert(client.addonMessages, text)
			return 0
		end,
	}
	InCombatLockdown = function() return client.inCombat end
	IsShiftKeyDown = function() return client.shift == true end

	-- The minimap is 200 wide, centred on 0,0.
	Minimap = M.NewWidget()
	function Minimap:GetWidth() return 200 end
	function Minimap:GetHeight() return 200 end
	function Minimap:GetCenter() return 0, 0 end
	function Minimap:GetEffectiveScale() return 2 end
	GetMinimapShape = nil
	client.cursor = { 0, 0 }
	GetCursorPosition = function() return unpack(client.cursor) end

	-- The game's options. client.optionsPage has what addons put there, once registered.
	SettingsPanel = M.NewWidget()
	function SettingsPanel:HasUnappliedSettings() return client.unappliedSettings or false end
	HideUIPanel = function(frame)
		assert(not client.inCombat, "blocked in combat")
		frame:Hide()
	end
	CreateSettingsButtonInitializer = function(name, buttonText, click, _, addSearchTags)
		assert(name and buttonText and addSearchTags ~= nil)
		return { text = buttonText, click = click }
	end
	Settings = {
		VarType = { Boolean = "boolean", String = "string" },
		RegisterVerticalLayoutCategory = function(name)
			local page = { name = name, buttons = {}, settings = {}, checkboxes = {}, dropdowns = {} }
			return page, { AddInitializer = function(_, initializer)
				table.insert(page.buttons, initializer)
			end }
		end,
		RegisterProxySetting = function(page, variable, variableType, name, default, get, set)
			assert(type(name) == "string" and type(variable) == "string")
			assert(type(default) == variableType, "the default must match the type")
			assert(not page.settings[variable], "registered twice")
			local setting = { name = name, default = default, GetValue = get, updates = 0 }
			function setting.SetValue(_, value)
				assert(type(value) == variableType)
				if value ~= get() then set(value) end
			end
			function setting:NotifyUpdate() self.updates = self.updates + 1 end
			page.settings[variable] = setting
			return setting
		end,
		CreateCheckbox = function(page, setting) table.insert(page.checkboxes, setting) end,
		CreateDropdown = function(page, setting, options)
			table.insert(page.dropdowns, { setting = setting, options = options() })
		end,
		CreateControlTextContainer = function()
			local data = {}
			return {
				Add = function(_, value, label)
					assert(value ~= nil and type(label) == "string")
					data[#data + 1] = { value = value, label = label }
				end,
				GetData = function() return data end,
			}
		end,
		RegisterAddOnCategory = function(page) client.optionsPage = page end,
	}

	issecretvalue = function() return false end
	UIParent = M.NewWidget()
	GameTooltip = M.NewWidget()
	GameTooltip_Hide = function() end
	MacroFrame = nil
	StaticPopupDialogs = {}
	StaticPopup_Show = function(which, text1, text2, data)
		client.popup = { which = which, text1 = text1, text2 = text2, data = data }
	end
	UISpecialFrames = {}
	PanelTemplates_SetNumTabs = function() end
	PanelTemplates_SetTab = function() end
	MenuUtil = { CreateContextMenu = function(owner, generator)
		client.menu = M.NewWidget()
		client.menu:SetupMenu(function(_, root) generator(owner, root) end)
	end }
	SOUNDKIT = {}
	PlaySound = function() end
	C_AddOns.IsAddOnLoaded = function(name) return name == client.otherAddon end

	TotemMootDB, TotemMootCharDB = nil, nil
	TotemMootProbeDB, TotemMootProbeCharDB = nil, nil

	--- Delivers an event to every frame registered for it, like the client does.
	function client:Fire(event, ...)
		for _, frame in ipairs(self.frames) do
			if frame.events[event] then
				frame.scripts.OnEvent(frame, event, ...)
			end
		end
	end

	--- Runs the timers that are waiting now, not ones they start.
	function client:RunTimers()
		local due = self.timers
		self.timers = {}
		for _, callback in ipairs(due) do
			callback()
		end
	end

	--- Loads files as the client would, all sharing one namespace. Returns the namespace.
	function client:Load(addonName, files)
		local ns = {}
		for _, path in ipairs(files) do
			-- Use our own globals, which differ when several clients are simulated at once.
			setfenv(assert(loadfile(path)), getfenv(1))(addonName, ns)
		end
		return ns
	end

	function client:ChatText()
		return table.concat(self.chat, "\n")
	end

	return client
end

return M
