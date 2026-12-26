local _, ns = ...

--- Controls shared by the window's tabs.

local Widgets = {}
ns.Widgets = Widgets

--- The logo for the window's round portrait. It is drawn smaller and slightly above the center,
-- because the portrait's mask cuts off the edges and more of the bottom than the top.
Widgets.LOGO = "Interface\\AddOns\\TotemMoot\\Media\\Logo.tga"
--- The logo for small icons, also referenced in the TOC. The game would skip pixels of a larger file.
Widgets.LOGO_SMALL = "Interface\\AddOns\\TotemMoot\\Media\\Icon.tga"
Widgets.EMPTY_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

--- Adds a tooltip to a frame. `build` is called each time the tooltip opens and adds lines to
-- GameTooltip.
function Widgets.SetTooltip(frame, build)
	frame:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		build(self)
		GameTooltip:Show()
	end)
	frame:SetScript("OnLeave", GameTooltip_Hide)
end

function Widgets.NewText(parent, font, x, y, text)
	local fontString = parent:CreateFontString(nil, "ARTWORK", font)
	fontString:SetPoint("TOPLEFT", x, y)
	fontString:SetJustifyH("LEFT")
	fontString:SetText(text)
	return fontString
end

function Widgets.NewCheckbox(parent, x, y, onClick)
	local checkbox = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	checkbox:SetSize(26, 26)
	checkbox:SetPoint("TOPLEFT", x, y)
	checkbox:SetScript("OnClick", function(self)
		onClick(self:GetChecked())
	end)
	return checkbox
end

function Widgets.NewButton(parent, width, text, onClick)
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(width, 22)
	button:SetText(text)
	button:SetScript("OnClick", onClick)
	return button
end

--- Changes a window's size to `percent` of the normal size, around its center.
function Widgets.Resize(window, percent)
	local old, new = window:GetScale(), percent / 100
	local x, y = window:GetCenter()
	window:SetScale(new)
	if x and y then
		window:ClearAllPoints()
		window:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * old / new, y * old / new)
	end
end

--- Shows a frame at the same size as `owner`, whichever parents the two have.
function Widgets.MatchScale(frame, owner)
	frame:SetScale(owner:GetEffectiveScale() / UIParent:GetEffectiveScale())
end

--- Creates a hidden frame with the look of a tooltip and an opaque background. `host` is described in
-- UI/Gamepad.lua.
function Widgets.NewPanel(host, width, height)
	local panel = CreateFrame("Frame", nil, host, "TooltipBackdropTemplate")
	panel:Hide()
	panel:SetSize(width, height)
	panel:EnableMouse(true)
	local background = panel:CreateTexture(nil, "BACKGROUND", nil, 1)
	background:SetPoint("TOPLEFT", 4, -4)
	background:SetPoint("BOTTOMRIGHT", -4, 4)
	background:SetColorTexture(0.05, 0.05, 0.05, 1)
	return panel
end

local openPopup

--- Creates a hidden panel centered on `parent`, with a title, an Accept button and a Cancel
-- button. Only one such panel is open at a time. `onClosed` is optional, and is called
-- whichever way the panel is closed. With a controller, the player starts on `popup.start`, which is the
-- Accept button unless it is changed.
function Widgets.NewPopup(parent, width, height, onAccept, onClosed)
	local popup
	local function Close()
		popup:Hide()
	end
	local host = ns.Gamepad.NewHost(true, Close)
	popup = Widgets.NewPanel(host, width, height)
	popup:SetFrameStrata("DIALOG")
	popup:SetPoint("CENTER", parent, "CENTER", 0, -20)
	parent:HookScript("OnHide", Close)

	popup.title = Widgets.NewText(popup, "GameFontNormal", 14, -12, "")
	popup.cancel = Widgets.NewButton(popup, 110, ns.L.POPUP_CANCEL, Close)
	popup.cancel:SetPoint("BOTTOMRIGHT", -12, 12)
	popup.accept = Widgets.NewButton(popup, 110, ns.L.POPUP_ACCEPT, onAccept)
	popup.accept:SetPoint("RIGHT", popup.cancel, "LEFT", -6, 0)
	popup.start = popup.accept
	popup.owner = parent

	popup:SetScript("OnShow", function(self)
		if openPopup and openPopup ~= self then
			openPopup:Hide()
		end
		openPopup = self
		Widgets.MatchScale(self, parent)
		ns.Gamepad.Focus(host, self.start)
	end)
	popup:SetScript("OnHide", function(self)
		if onClosed then
			onClosed(self)
		end
		self:Hide() -- also runs when the whole interface is hidden, so that the panel doesn't reappear with it
		ns.Gamepad.Release(host)
	end)
	return popup
end

--- Gives the open panel the size of its window again. Call this when the window's size changes.
function Widgets.ResizePopup()
	if openPopup then
		Widgets.MatchScale(openPopup, openPopup.owner)
	end
end

--- Creates a dropdown. `buildMenu(root)` is called each time the dropdown needs its menu or its
-- text.
function Widgets.NewDropdown(parent, x, y, width, buildMenu)
	local dropdown = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	dropdown:SetPoint("TOPLEFT", x, y)
	dropdown:SetWidth(width)
	ns.Menus.SetUp(dropdown, buildMenu)
	return dropdown
end

--- Creates the gear button in the top right corner of a tab. `tab` is described at Options.SECTIONS.
function Widgets.NewGearButton(panel, tab)
	local gear = CreateFrame("DropdownButton", nil, panel, "UIPanelIconDropdownButtonTemplate")
	gear:SetPoint("TOPRIGHT", -15, -33)
	-- The board's menu has the slider for the window's size. The menu belongs to a spot on the screen instead of the
	-- gear, so that it doesn't move while the window changes its size.
	local spot = CreateFrame("Frame", nil, UIParent)
	gear:SetMenuAnchor(
		AnchorUtil.CreateAnchor(gear.menuPoint, spot, gear.menuRelativePoint, gear.menuPointX, gear.menuPointY)
	)
	ns.Menus.SetUp(gear, function(root) -- also called whenever the menu is opened
		local left, top = gear:GetLeft(), gear:GetTop()
		if left and top then
			local scale = gear:GetEffectiveScale() / UIParent:GetEffectiveScale()
			spot:SetSize(gear:GetWidth() * scale, gear:GetHeight() * scale)
			spot:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * scale, top * scale)
		end
		ns.Options.FillMenu(root, tab)
	end)
	Widgets.SetTooltip(gear, function()
		GameTooltip:SetText(ns.L.OPTIONS)
	end)
	return gear
end

--- Returns the text for the button that pauses assignments, in light red, or resumes them, in light
-- green.
function Widgets.PauseLabel()
	if ns.Trust.IsPaused() then
		return "|cff90ee90" .. ns.L.RESUME .. "|r"
	end
	return "|cffff8080" .. ns.L.PAUSE .. "|r"
end

--- Pauses assignments, or resumes them if they are paused.
function Widgets.TogglePause()
	ns.Trust.SetPaused(not ns.Trust.IsPaused())
end

--- Returns a totem's icon and name for use in a menu.
function Widgets.TotemLabel(key)
	return ("|T%s:16|t %s"):format(ns.Spells.Icon(key) or Widgets.EMPTY_ICON, ns.Spells.DisplayName(key))
end

--- Returns the totem's name without the word "Totem", for places with little space.
function Widgets.TotemName(key)
	return (ns.Spells.DisplayName(key):gsub(ns.L.TOTEM_NAME_ENDING, ""))
end

--- Returns raid groups as text, such as "group 2" or "groups 2, 3". `groups` is an array of numbers.
function Widgets.GroupList(groups)
	return (#groups == 1 and ns.L.GROUPS_ONE or ns.L.GROUPS):format(table.concat(groups, ", "))
end

--- Returns the full name of a choice in the plan: a totem's name, "Own Choice" or "Not Set".
function Widgets.ChoiceName(choice)
	if choice == ns.Assignments.OWN_CHOICE then
		return ns.L.OWN_CHOICE
	elseif choice == ns.Assignments.CLEARED then
		return ns.L.NOT_SET
	end
	return ns.Spells.DisplayName(choice)
end

--- Fills a menu with an element's totems, under headings if that option is on. `add(totem)` adds
-- one totem. `include(totem)` returns whether to list it.
function Widgets.AddTotems(root, element, include, add)
	local offered = {}
	for _, totem in ipairs(ns.Totems.byElement[element]) do
		if include(totem) then
			offered[#offered + 1] = totem
		end
	end

	if not ns.Options.Get("groupByEffect") then
		for _, totem in ipairs(offered) do
			add(totem)
		end
		return
	end
	for _, effect in ipairs(ns.Totems.EFFECTS) do
		local hasHeading = false
		for _, totem in ipairs(offered) do
			if ns.Totems.Effect(totem) == effect then
				if not hasHeading then
					hasHeading = true
					root:CreateTitle(ns.L["EFFECT_" .. effect])
				end
				add(totem)
			end
		end
	end
end
