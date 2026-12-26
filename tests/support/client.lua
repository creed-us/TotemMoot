---@diagnostic disable: lowercase-global
--- A simulated WoW client with the functions the addon uses.
--
-- client.New() resets all stubbed globals and returns the client's state. Specs change that
-- state (client.inCombat = true), fire events and run timers themselves.

local Layout = require("layout")

local M = {}

--- Returns the .lua files listed in a TOC, in order, with forward slashes.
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

--- A stub for any frame, texture or font string. It stores the values that specs check (scripts,
-- text, shown, checked, enabled, menu). Other methods do nothing.
--
-- As in the game, OnShow and OnHide run when a frame becomes visible or hidden, including when
-- that is caused by its parent.
function M.NewWidget(parent)
	local widget = {
		events = {},
		scripts = {},
		shown = true,
		enabled = true,
		parent = parent,
		children = {},
	}
	if parent then
		table.insert(parent.children, widget)
	end
	widget.ScrollBar = parent and M.NewWidget() or nil
	widget.TitleContainer = parent and M.NewWidget() or nil
	widget.Instructions = parent and M.NewWidget() or nil

	local function Announce(frame, script)
		if frame.scripts[script] then
			frame.scripts[script](frame)
		end
		for _, child in ipairs(frame.children) do
			if child.shown then
				Announce(child, script)
			end
		end
	end
	function widget:IsVisible()
		return self.shown and (not self.parent or self.parent:IsVisible())
	end

	function widget:RegisterEvent(event)
		self.events[event] = true
	end
	function widget:UnregisterEvent(event)
		self.events[event] = nil
	end
	function widget:SetScript(name, script)
		self.scripts[name] = script
	end
	function widget:HookScript(name, script)
		local original = self.scripts[name]
		self.scripts[name] = function(...)
			if original then
				original(...)
			end
			script(...)
		end
	end

	function widget:GetScript(name)
		return self.scripts[name]
	end
	function widget:IsShown()
		return self.shown
	end
	function widget:SetShown(shown)
		shown = shown and true or false
		if shown ~= self.shown then
			self.shown = shown
			if not self.parent or self.parent:IsVisible() then
				Announce(self, shown and "OnShow" or "OnHide")
			end
		end
	end
	function widget:Show()
		self:SetShown(true)
	end
	function widget:Hide()
		self:SetShown(false)
	end

	Layout.AddTo(widget)
	function widget:GetParent()
		return self.parent
	end
	function widget:SetParent(new)
		self.parent = new
	end
	function widget:SetTexture(texture)
		self.texture = texture
	end
	function widget:SetDesaturated(isGrey)
		self.desaturated = isGrey
	end
	function widget:SetAtlas(atlas)
		self.atlas = atlas
	end
	function widget:SetText(text)
		self.text_ = text
		Layout.Forget()
	end
	function widget:GetText()
		return self.text_
	end
	function widget:GetStringHeight()
		return 12
	end
	function widget:GetStringWidth()
		return 6 * #(self.text_ or "")
	end
	function widget:SetSize(width, height)
		self.width, self.height = width, height
		Layout.Forget()
	end
	function widget:SetScale(scale)
		self.scale = scale
	end
	function widget:GetScale()
		return self.scale or 1
	end
	function widget:GetEffectiveScale()
		return self:GetScale() * (self.parent and self.parent:GetEffectiveScale() or 1)
	end
	function widget:SetHeight(height)
		self.height = height
		Layout.Forget()
	end
	function widget:SetWidth(width)
		self.width = width
		Layout.Forget()
	end
	function widget:Play()
		self.plays = (self.plays or 0) + 1
	end -- for animations
	function widget:SetChecked(checked)
		self.checked = checked
	end
	function widget:GetChecked()
		return self.checked
	end
	function widget:LockHighlight()
		self.highlighted = true
	end
	function widget:UnlockHighlight()
		self.highlighted = false
	end
	function widget:SetVerticalScroll(offset)
		if offset ~= self:GetVerticalScroll() then
			Layout.Forget()
		end
		self.scroll = offset
	end
	function widget:GetVerticalScroll()
		return self.scroll or 0
	end
	function widget:SetEnabled(enabled)
		self.enabled = enabled
	end
	function widget:IsEnabled()
		return self.enabled
	end
	function widget:OpenMenu() -- the game's own menu of a dropdown
		self.opened = true
	end
	function widget:SetMenuAnchor(anchor)
		self.menuAnchor = anchor
	end
	function widget:SetSelectionText(getText)
		self.getText = getText
	end

	-- Like the game's dropdown, this builds the menu when it is set up.
	function widget:SetupMenu(generator)
		self.generator = generator
		self:GenerateMenu()
	end
	function widget:GenerateMenu()
		self.options, self.titles, self.sliders, self.order = {}, {}, {}, {}
		self.generator(self, {
			CreateTitle = function(_, text)
				table.insert(self.titles, text)
				table.insert(self.order, "# " .. text)
			end,
			CreateDivider = function()
				table.insert(self.order, "-")
			end,
			CreateTemplate = function(_, template)
				assert(template == "MinimalSliderWithSteppersTemplate")
				local slider = M.NewMenuSlider()
				table.insert(self.sliders, slider)
				table.insert(self.order, "slider")
				return slider
			end,
			SetEnabled = function(_, isEnabled) -- of a submenu
				self.enabled = isEnabled
			end,
			SetScrollMode = function() end,
			CreateButton = function(_, label, click)
				table.insert(self.order, label .. (click and "" or " >"))
				if click then
					local option = {
						label = label,
						pick = click,
						enabled = true,
						SetTooltip = function(option, show)
							option.showTooltip = show
						end,
						SetEnabled = function(option, enabled)
							option.enabled = enabled
						end,
					}
					table.insert(self.options, option)
					return option
				end
				local submenu = M.NewWidget()
				self.submenus = self.submenus or {}
				self.submenus[label] = submenu
				local root
				submenu:SetupMenu(function(_, inner)
					root = inner
				end)
				return root
			end,
			CreateCheckbox = function(_, label, isSelected, select, data)
				table.insert(self.order, label)
				local option = {
					label = label,
					selected = isSelected(data),
					pick = function()
						select(data)
					end,
					SetTooltip = function(option, show)
						option.showTooltip = show
					end,
				}
				table.insert(self.options, option)
				return option
			end,
			CreateRadio = function(_, label, isSelected, select, data)
				local option = {
					label = label,
					selected = isSelected(data),
					pick = function()
						select(data)
					end,
					SetTooltip = function(option, show)
						option.showTooltip = show
					end,
				}
				table.insert(self.options, option)
				return option
			end,
		})
	end

	return setmetatable(widget, {
		__index = function(_, key)
			if key:match("^Create") or key:match("^Get.*Texture$") then
				return function(owner)
					local region = M.NewWidget()
					region.parent = owner -- it has no scripts, so the owner doesn't list it as a child
					return region
				end
			elseif key:match("^%u") then
				return function() end
			end
		end,
	})
end

--- Adds what the game's slider has to a frame: the slider itself, and an arrow button on either side of it.
local function MakeSlider(frame)
	local callbacks = {}
	local function SetValue(value)
		frame.value = math.max(frame.low, math.min(value, frame.high))
		frame.Back:SetEnabled(frame.value > frame.low)
		frame.Forward:SetEnabled(frame.value < frame.high)
		for owner, callback in pairs(callbacks) do
			callback(owner, frame.value)
		end
	end
	frame.Slider = CreateFrame("Slider", nil, frame)
	frame.Slider:SetPoint("TOPLEFT", 19, 0)
	frame.Slider:SetPoint("BOTTOMRIGHT", -19, 0)
	frame.Slider:SetScript("OnMouseDown", function() end) -- the D-pad stops at any frame that has this
	frame.Back, frame.Forward = CreateFrame("Button", nil, frame), CreateFrame("Button", nil, frame)
	frame.Back:SetSize(11, 19)
	frame.Back:SetPoint("RIGHT", frame.Slider, "LEFT", -4, 0)
	frame.Back:SetScript("OnClick", function()
		SetValue(frame.value - frame.step)
	end)
	frame.Forward:SetSize(9, 18)
	frame.Forward:SetPoint("LEFT", frame.Slider, "RIGHT", 4, 0)
	frame.Forward:SetScript("OnClick", function()
		SetValue(frame.value + frame.step)
	end)

	function frame:Init(value, low, high, steps, formatters)
		self.low, self.high, self.step = low, high, (high - low) / steps
		self.format = formatters[MinimalSliderWithSteppersMixin.Label.Top]
		SetValue(value)
	end
	function frame:RegisterCallback(event, callback, owner)
		assert(event == "OnValueChanged")
		callbacks[owner] = callback
	end
	function frame:UnregisterCallback(event, owner)
		assert(event == "OnValueChanged")
		callbacks[owner] = nil
	end
	function frame:Release()
		self.isReleased = true
	end
	--- Drags the slider. Like in the game, the value isn't always exactly a whole number.
	function frame:Drag(value)
		SetValue(value - 0.0000001)
	end
	function frame:Text()
		return self.format(self.value)
	end
	function frame:CheckReleased()
		assert(next(callbacks) == nil, "the next menu would change the option")
		assert(self.isReleased)
	end
end

--- An entry of a menu with the game's slider. The menu calls the initializers whenever it draws the entry, and the
-- resetters when it closes. The game then uses the same frame in other menus.
function M.NewMenuSlider()
	local initializers, resetters = {}, {}
	local frame = CreateFrame("Frame", nil, nil, "MinimalSliderWithSteppersTemplate")
	local slider = { frame = frame }

	function slider:AddInitializer(initializer)
		table.insert(initializers, initializer)
	end
	function slider:AddResetter(resetter)
		table.insert(resetters, resetter)
	end

	function slider:Draw()
		for _, initializer in ipairs(initializers) do
			local width, height = initializer(frame)
			assert(width > 0 and height > 0, "the menu needs the size")
		end
	end
	function slider:Close()
		for _, resetter in ipairs(resetters) do
			resetter(frame)
		end
		frame:CheckReleased()
	end
	return slider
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

	CreateFrame = function(kind, name, parent, template)
		local frame = M.NewWidget(parent)
		frame.kind = kind
		frame:SetSize(unpack(Layout.TEMPLATE_SIZES[template] or {}))
		if template == "PortraitFrameTemplate" then
			frame.CloseButton = CreateFrame("Button", nil, frame, "UIPanelCloseButtonDefaultAnchors")
		elseif template == "MinimalSliderWithSteppersTemplate" then
			MakeSlider(frame)
		elseif template == "UIPanelCloseButtonDefaultAnchors" then
			frame:SetSize(28, 28)
			frame:SetPoint("TOPRIGHT", 0, 3)
		end
		client.frames[#client.frames + 1] = frame
		if name then
			_G[name] = frame
		end
		return frame
	end

	DEFAULT_CHAT_FRAME = {
		AddMessage = function(_, text)
			client.chat[#client.chat + 1] = text
		end,
	}
	-- What the addon passes to this is shown to the player as an error. Here it is raised by the next timer,
	-- so that the test fails, unless the test sets client.onError.
	CallErrorHandler = function(message)
		if client.onError then
			client.onError(message)
		else
			C_Timer.After(0, function()
				error(message, 0)
			end)
		end
	end
	C_Timer = {
		After = function(_, callback)
			client.timers[#client.timers + 1] = callback
		end,
	}
	C_AddOns = {
		GetAddOnMetadata = function()
			return client.version or "1.2.3"
		end,
	}
	SlashCmdList = {}

	-- client.group is an array of { first, surname, class, rank, group, online }. In a group of
	-- five, "party1" is the first member other than the player, as in the game.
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
				if index == 0 then
					return member
				end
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
	UnitIsConnected = function(unit)
		return Member(unit).online ~= false
	end
	UnitGroupRolesAssigned = function(unit)
		return Member(unit).role or "NONE"
	end
	TANK, HEALER, DAMAGER = "Tank", "Healer", "Damage"
	GetMicroIconForRole = function(role)
		return "icon-" .. role
	end
	UnitIsGroupLeader = function(unit)
		return Member(unit).rank == 2
	end
	GetNumGroupMembers = function()
		return #client.group
	end
	GetRaidRosterInfo = function(index)
		local member = client.group[index]
		return member.first, member.rank or 0, member.group or 1
	end
	LE_PARTY_CATEGORY_INSTANCE = 2
	IsInGroup = function(category)
		return client.inGroup and (category == nil or client.queued == true)
	end
	IsInRaid = function()
		return client.inRaid
	end

	client.now = 1000000
	GetInstanceInfo = function()
		return "", client.instance and "raid" or "none", client.difficulty or 0, "", 0, 0, false, client.instance or 0
	end
	GetRealZoneText = function()
		return client.zone or ""
	end
	-- client.lockouts is an array of { instance, difficulty, expired, killed = { [encounter ID] = true } }.
	client.lockouts, client.raidInfoRequests = {}, 0
	RequestRaidInfo = function()
		client.raidInfoRequests = client.raidInfoRequests + 1
	end
	GetNumSavedInstances = function()
		return #client.lockouts
	end
	GetSavedInstanceInfo = function(index)
		local lockout = client.lockouts[index]
		return "Localized",
			index,
			0,
			lockout.difficulty,
			not lockout.expired,
			false,
			0,
			true,
			20,
			"",
			0,
			0,
			false,
			lockout.instance
	end
	C_RaidLocks = {
		IsEncounterComplete = function(instance, encounter, difficulty)
			for _, lockout in ipairs(client.lockouts) do
				if lockout.instance == instance and lockout.difficulty == difficulty then
					return lockout.killed[encounter] == true
				end
			end
			return false
		end,
	}
	-- client.friends is an array of names, and members with `guild = true` are in the player's
	-- guild. A player's GUID is their name.
	client.friends = {}
	UnitGUID = function(unit)
		local member = Member(unit)
		return member and "Player-" .. member.first .. " " .. member.surname
	end
	UnitIsInMyGuild = function(unit)
		return Member(unit).guild == true
	end
	-- Members with a `guildName` are in that guild. It isn't available for those who are `far` away.
	GetGuildInfo = function(unit)
		local member = Member(unit)
		return (unit == "player" or not member.far) and member.guildName or nil
	end
	C_FriendList = {
		IsFriend = function(guid)
			for _, name in ipairs(client.friends) do
				if guid == "Player-" .. name then
					return true
				end
			end
			return false
		end,
	}
	C_BattleNet = {
		GetAccountInfoByGUID = function(guid)
			return guid == "Player-" .. (client.accountFriend or "") and { isFriend = true } or nil
		end,
	}
	ReadyCheckFrame = M.NewWidget()
	ReadyCheckFrame:Hide()
	GetServerTime = function()
		return math.floor(client.now)
	end
	GetTime = function()
		return client.now
	end
	date = os.date
	client.addonMessages = {}
	Enum = {
		SendAddonMessageResult = {
			Success = 0,
			AddonMessageThrottle = 3,
			NotInGroup = 5,
			ChannelThrottle = 8,
			GeneralError = 9,
			AddOnMessageLockdown = 11,
		},
		AddOnRestrictionType = { Combat = 0, Encounter = 1 },
		AddOnRestrictionState = { Inactive = 0, Activating = 1, Active = 2 },
	}
	client.whispers = {} -- array of { to, text }
	client.colorblind = false
	C_CVar = {
		GetCVarBool = function(name)
			assert(name == "colorblindMode")
			return client.colorblind
		end,
	}
	C_ChatInfo = {
		RegisterAddonMessagePrefix = function() end,
		SendChatMessage = function(text, kind, language, target)
			assert(kind == "WHISPER" and language == nil and #text <= 255)
			assert(not client.inCombat and not client.locked, "whispered at a bad moment")
			table.insert(client.whispers, { target, text })
		end,
		InChatMessagingLockdown = function()
			return client.locked or false
		end,
		SendAddonMessage = function(_, text)
			assert(#text <= 255, "message too long")
			if client.sendResult then
				return client.sendResult
			end
			table.insert(client.addonMessages, text)
			return 0
		end,
	}
	InCombatLockdown = function()
		return client.inCombat
	end
	IsShiftKeyDown = function()
		return client.shift == true
	end

	-- The minimap is 200 wide and centered on 0,0.
	Minimap = M.NewWidget()
	function Minimap:GetWidth()
		return 200
	end
	function Minimap:GetHeight()
		return 200
	end
	function Minimap:GetCenter()
		return 0, 0
	end
	function Minimap:GetEffectiveScale()
		return 2
	end
	GetMinimapShape = nil
	client.cursor = { 0, 0 }
	GetCursorPosition = function()
		return unpack(client.cursor)
	end

	-- The game's options. client.optionsPage holds the addon's page once it has been
	-- registered.
	SettingsPanel = M.NewWidget()
	function SettingsPanel:HasUnappliedSettings()
		return client.unappliedSettings or false
	end
	HideUIPanel = function(frame)
		assert(not client.inCombat, "blocked in combat")
		frame:Hide()
	end
	-- Rows of the page. `row.parent` is the row it is indented below, if any.
	local function NewRow(row)
		function row:SetParentInitializer(parent, isEnabled)
			assert(parent ~= nil and parent ~= self)
			self.parent, self.isEnabled = parent, isEnabled
		end
		return row
	end
	CreateSettingsButtonInitializer = function(name, buttonText, click, tooltip, addSearchTags)
		assert(name and buttonText and addSearchTags ~= nil)
		return NewRow({ name = name, text = buttonText, click = click, tooltip = tooltip })
	end
	CreateSettingsListSectionHeaderInitializer = function(name)
		return { heading = name }
	end
	Settings = {
		VarType = { Boolean = "boolean", String = "string", Number = "number" },
		RegisterVerticalLayoutCategory = function(name)
			local page = { name = name, buttons = {}, settings = {}, checkboxes = {}, dropdowns = {} }
			page.headings, page.sliders = {}, {}
			function page.GetID()
				return 7
			end
			return page,
				{
					AddInitializer = function(_, initializer)
						table.insert(initializer.heading and page.headings or page.buttons, initializer)
					end,
				}
		end,
		RegisterProxySetting = function(page, variable, variableType, name, default, get, set)
			assert(type(name) == "string" and type(variable) == "string")
			assert(type(default) == variableType, "the default must match the type")
			assert(not page.settings[variable], "registered twice")
			local setting = { name = name, default = default, GetValue = get, updates = 0 }
			function setting.SetValue(_, value)
				assert(type(value) == variableType)
				if value ~= get() then
					set(value)
				end
			end
			function setting:NotifyUpdate()
				self.updates = self.updates + 1
			end
			page.settings[variable] = setting
			return setting
		end,
		CreateCheckbox = function(page, setting, tooltip)
			setting.tooltip = tooltip
			table.insert(page.checkboxes, setting)
			return NewRow({ setting = setting })
		end,
		CreateSliderOptions = function(low, high, step)
			local options = { low = low, high = high, step = step }
			function options:SetLabelFormatter(label, format)
				self.label, self.format = label, format
			end
			return options
		end,
		CreateSlider = function(page, setting, options, tooltip)
			assert(setting.default >= options.low and setting.default <= options.high and options.format)
			setting.tooltip = tooltip
			local slider = NewRow({ setting = setting, options = options })
			table.insert(page.sliders, slider)
			return slider
		end,
		CreateDropdown = function(page, setting, options, tooltip)
			setting.tooltip = tooltip
			local dropdown = NewRow({ setting = setting, options = options(), build = options })
			table.insert(page.dropdowns, dropdown)
			return dropdown
		end,
		CreateControlTextContainer = function()
			local data = {}
			return {
				Add = function(_, value, label)
					assert(value ~= nil and type(label) == "string")
					data[#data + 1] = { value = value, label = label }
				end,
				AddCheckbox = function(_, value, label)
					assert(type(value) == "number" and type(label) == "string")
					data[#data + 1] = { value = value, label = label, isCheckbox = true }
				end,
				GetData = function()
					return data
				end,
			}
		end,
		RegisterAddOnCategory = function(page)
			client.optionsPage = page
		end,
		OpenToCategory = function(id)
			assert(not client.inCombat, "blocked in combat")
			client.openedPage = id
		end,
	}

	issecretvalue = function()
		return false
	end
	C_Texture = {
		GetAtlasInfo = function()
			return { width = 20, height = 24 }
		end,
	}
	UIParent = M.NewWidget()
	Minimap:SetSize(200, 200)
	Minimap:SetPoint("TOPRIGHT", UIParent, -10, -10)
	GameTooltip = M.NewWidget()
	GameTooltip_Hide = function() end
	MacroFrame = nil
	StaticPopupDialogs = {}
	StaticPopup_Show = function(which, text1, text2, data)
		assert(not client.gamepad, "the game's popups don't work with a controller")
		client.popup = { which = which, text1 = text1, text2 = text2, data = data }
	end
	UISpecialFrames = {}
	PanelTemplates_SetNumTabs = function(_, count)
		for index = 2, count do
			_G["TotemMootFrameTab" .. index]:SetPoint("LEFT", _G["TotemMootFrameTab" .. index - 1], "RIGHT", 3, 0)
		end
	end
	PanelTemplates_SetTab = function() end
	MenuUtil = {
		CreateContextMenu = function(owner, generator)
			assert(not client.gamepad, "the game's menus don't work with a controller")
			client.menu = M.NewWidget()
			client.menu:SetupMenu(function(_, root)
				generator(owner, root)
			end)
		end,
	}
	ACCEPT, CANCEL = "Accept", "Cancel"
	SOUNDKIT = {}
	PlaySound = function() end
	-- client.sounds lists the sounds that addons started and didn't stop at once.
	client.sounds, client.missingSounds = {}, {}
	C_Sound = {
		PlaySoundWithOptions = function(params)
			if client.muted or client.missingSounds[params.soundKitID] then
				return
			end
			table.insert(client.sounds, params)
			client.soundAt = client.now
			return true, params
		end,
	}
	StopSound = function(params)
		if client.sounds[#client.sounds] == params and client.soundAt == client.now then
			table.remove(client.sounds)
		end
	end
	MinimalSliderWithSteppersMixin = { Label = { Right = 2, Top = 3 }, Event = { OnValueChanged = "OnValueChanged" } }
	AnchorUtil = {
		CreateAnchor = function(_, relativeTo)
			return { relativeTo = relativeTo }
		end,
	}
	tContains = function(list, value)
		for _, each in ipairs(list) do
			if each == value then
				return true
			end
		end
		return false
	end
	strtrim = function(text)
		return (text:match("^%s*(.-)%s*$"))
	end
	C_AddOns.IsAddOnLoaded = function(name)
		return name == client.otherAddon
	end

	-- The game's controller interface. client.gamepad turns it on. client.focus is the frame with the
	-- D-pad, client.selected the button it is on, and client.shownFrames the registered frames. As in
	-- the game, nothing can be registered in combat.
	client.gamepad, client.restricted = false, false
	client.shownFrames, client.skipped, client.stops = {}, {}, {}
	local returnTo, lastSelected = {}, {}
	local function Check()
		assert(client.gamepad, "called without a controller")
		assert(not client.restricted, "blocked in combat")
	end
	local function Select(button)
		client.selected = button
		if button and client.focus.SmartNavigationOnSelect then
			client.focus.SmartNavigationOnSelect(client.focus, button)
		end
	end
	local function SetFocus(frame)
		if client.focus then
			lastSelected[client.focus] = client.selected
		end
		client.focus = frame
		Select(frame and lastSelected[frame] or nil)
	end
	local function Show(frame)
		Check()
		assert(not tContains(client.shownFrames, frame), "registered twice")
		table.insert(client.shownFrames, frame)
		SetFocus(frame)
	end
	local function Hide(frame)
		Check()
		for index, shown in ipairs(client.shownFrames) do
			if shown == frame then
				table.remove(client.shownFrames, index)
			end
		end
		if client.focus == frame then
			SetFocus(returnTo[frame] or client.shownFrames[1])
		end
		returnTo[frame], lastSelected[frame] = nil, nil
	end
	InputUtil = {
		IsGamepadUIEnabled = function()
			return client.gamepad
		end,
	}
	C_RestrictedActions = {
		IsAddOnRestrictionActive = function(kind)
			return kind == Enum.AddOnRestrictionType.Combat and client.restricted
		end,
	}
	GamepadMode = {
		FrameControlsManager = {
			FrameShown = function(_, frame)
				Show(frame)
			end,
			FrameHidden = function(_, frame)
				Hide(frame)
			end,
			HandlePopupShown = function(_, frame)
				local previous = client.focus
				Show(frame)
				returnTo[frame] = previous
			end,
			HandlePopupHide = function(_, frame)
				Hide(frame)
			end,
		},
	}
	SmartNavigation = {
		SetTargetButtonForFrame = function(_, frame, button)
			Check()
			if client.focus == frame and client.selected ~= button then -- otherwise the game does nothing
				Select(button)
			end
		end,
		RemovePanelInfo = function()
			Check()
		end,
	}
	SmartNavigation_MarkFrameIgnored = function(frame)
		Check()
		client.skipped[frame] = true
	end
	SmartNavigation_MarkFrameFocusable = function(frame)
		Check()
		client.stops[frame] = true
	end
	SMART_NAV_INPUT_DIRECTION = {
		UP = { x = 0, y = 1 },
		DOWN = { x = 0, y = -1 },
		LEFT = { x = -1, y = 0 },
		RIGHT = { x = 1, y = 0 },
	}
	SmartNavigation_AddJumpNavigationOverride = function(button, direction, target)
		Check()
		button.jumps = button.jumps or {}
		button.jumps[assert(direction)] = target
	end

	--- Returns the frames in `frame` that the D-pad can stop at, and the scroll frame each of them is in.
	function client:Stops(frame, scroll, found, scrolls)
		found, scrolls = found or {}, scrolls or {}
		if frame.kind == "ScrollFrame" then
			scroll = frame
		end
		for _, child in ipairs(frame.children) do
			if child.shown and not self.skipped[child] then
				local isButton = (child.kind or ""):find("Button$") or child.kind == "EditBox"
				if isButton or child.scripts.OnMouseDown or self.stops[child] then
					found[#found + 1], scrolls[child] = child, scroll
				end
				self:Stops(child, scroll, found, scrolls)
			end
		end
		return found, scrolls
	end

	--- Presses the D-pad: "UP", "DOWN", "LEFT" or "RIGHT". Returns the button it is on afterwards. The game
	-- goes where the addon told it to. Otherwise it goes to the button with the nearest center that is at most 45
	-- degrees off, and only considers what isn't scrolled out of view.
	function client:Press(name)
		local direction = SMART_NAV_INPUT_DIRECTION[name]
		local jump = self.selected.jumps and self.selected.jumps[direction]
		if jump == true then
			return self.selected
		elseif jump and jump:IsVisible() then
			Select(jump)
			return jump
		end
		local x, y = self.selected:GetCenter()
		local nearest, shortest
		local stops, scrolls = self:Stops(self.focus)
		for _, button in ipairs(stops) do
			local otherX, otherY = button:GetCenter()
			assert(otherX, "has no position")
			local scroll = scrolls[button]
			local isInView = not scroll or otherY < scroll:GetTop() and otherY > scroll:GetBottom()
			local dx, dy = otherX - x, otherY - y
			local along, off = dx * direction.x + dy * direction.y, math.abs(dx * direction.y - dy * direction.x)
			local distance = dx * dx + dy * dy
			if along > 0 and off <= along and isInView and (not shortest or distance < shortest) then
				nearest, shortest = button, distance
			end
		end
		if nearest then
			local scroll = scrolls[nearest]
			if scroll then -- to the middle
				local offset = scroll:GetVerticalScroll()
					+ select(2, scroll:GetCenter())
					- select(2, nearest:GetCenter())
				scroll:SetVerticalScroll(math.max(0, math.min(offset, scroll:GetVerticalScrollRange())))
			end
			Select(nearest)
		end
		return self.selected
	end
	function client:StartCombat()
		self:Fire("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
		self.restricted, self.inCombat = true, true
		self:Fire("PLAYER_REGEN_DISABLED")
	end
	function client:EndCombat()
		self.restricted, self.inCombat = false, false
		self:Fire("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
		self:Fire("PLAYER_REGEN_ENABLED")
	end
	function client:PressB()
		assert(self.focus.SmartNavigationCloseHandler(self.focus) == true)
	end

	TotemMootDB, TotemMootCharDB = nil, nil
	TotemMootProbeDB, TotemMootProbeCharDB = nil, nil

	--- Sends an event to every frame registered for it.
	function client:Fire(event, ...)
		for _, frame in ipairs(self.frames) do
			if frame.events[event] then
				frame.scripts.OnEvent(frame, event, ...)
			end
		end
	end

	--- Runs the timers that are due now, but not the ones they start.
	function client:RunTimers()
		local due = self.timers
		self.timers = {}
		for _, callback in ipairs(due) do
			callback()
		end
	end

	--- Loads files in the way the client does, with one shared namespace, and returns the
	-- namespace.
	function client:Load(addonName, files)
		local ns = {}
		for _, path in ipairs(files) do
			-- Use the simulated client's own globals, which differ when several clients run at
			-- once.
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
