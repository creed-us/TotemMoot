local _, ns = ...

--- Small building blocks shared by the window's tabs.

local Widgets = {}
ns.Widgets = Widgets

--- Our logo. The .toc names it too. The original is docs/logo.png.
Widgets.LOGO = "Interface\\AddOns\\TotemMoot\\Media\\Logo.tga"
Widgets.EMPTY_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

--- `build` adds lines to GameTooltip each time the tooltip opens.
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

local openPopup

--- A hidden panel in the middle of `parent`, with a title and Accept and Cancel buttons. Only
-- one is open at a time. `onClosed` is optional and runs however it was closed.
function Widgets.NewPopup(parent, width, height, onAccept, onClosed)
	local popup = CreateFrame("Frame", nil, parent, "TooltipBackdropTemplate")
	popup:Hide()
	popup:SetFrameStrata("DIALOG")
	popup:SetSize(width, height)
	popup:SetPoint("CENTER", 0, -20)
	popup:EnableMouse(true)
	local background = popup:CreateTexture(nil, "BACKGROUND", nil, 1) -- so the parent doesn't show through
	background:SetPoint("TOPLEFT", 4, -4)
	background:SetPoint("BOTTOMRIGHT", -4, 4)
	background:SetColorTexture(0.05, 0.05, 0.05, 1)

	popup.title = Widgets.NewText(popup, "GameFontNormal", 14, -12, "")
	popup.cancel = Widgets.NewButton(popup, 110, ns.L.POPUP_CANCEL, function()
		popup:Hide()
	end)
	popup.cancel:SetPoint("BOTTOMRIGHT", -12, 12)
	popup.accept = Widgets.NewButton(popup, 110, ns.L.POPUP_ACCEPT, onAccept)
	popup.accept:SetPoint("RIGHT", popup.cancel, "LEFT", -6, 0)

	popup:SetScript("OnShow", function(self)
		if openPopup and openPopup ~= self then
			openPopup:Hide()
		end
		openPopup = self
	end)
	popup:SetScript("OnHide", function(self)
		if onClosed then
			onClosed(self)
		end
		self:Hide() -- also when only the window was closed, so it doesn't come back with it
	end)
	return popup
end

--- `buildMenu(root)` runs whenever the dropdown needs its menu or its current text.
function Widgets.NewDropdown(parent, x, y, width, buildMenu)
	local dropdown = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	dropdown:SetPoint("TOPLEFT", x, y)
	dropdown:SetWidth(width)
	dropdown:SetupMenu(function(_, root)
		buildMenu(root)
	end)
	return dropdown
end

--- A totem's icon and name, for menus.
function Widgets.TotemLabel(key)
	return ("|T%s:16|t %s"):format(ns.Spells.Icon(key) or Widgets.EMPTY_ICON, ns.Spells.DisplayName(key))
end

--- The name without "Totem", for where that says nothing and space is short.
function Widgets.TotemName(key)
	return (ns.Spells.DisplayName(key):gsub(ns.L.TOTEM_NAME_ENDING, ""))
end

--- The full name of a choice in the plan, which may also be "Own choice" or "Not set".
function Widgets.ChoiceName(choice)
	if choice == ns.Assignments.OWN_CHOICE then
		return ns.L.OWN_CHOICE
	elseif choice == ns.Assignments.CLEARED then
		return ns.L.NOT_SET
	end
	return ns.Spells.DisplayName(choice)
end

--- Fills a menu with an element's totems, under headings if the player wants them grouped.
-- `add(totem)` adds one totem; `include(totem)` decides whether to offer it.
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
