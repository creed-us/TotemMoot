local _, ns = ...

--- The reminder above the game's ready check window. It lists recommended totems that nobody is
-- assigned, and other problems worth fixing before the pull.

local ReadyCheck = {}
ns.ReadyCheck = ReadyCheck

local L = ns.L
local Attention, Group, Options, Widgets = ns.Attention, ns.Group, ns.Options, ns.Widgets

local WIDTH, PADDING = 323, 10 -- as wide as the ready check window

local frame

--- Returns the text of the reminder as an array of lines. It is empty if there is nothing to fix.
function ReadyCheck.Lines()
	local group = Group.Live()
	if Attention.IsIgnored(group) then
		return {}
	end
	local lines = Attention.Missing(group, Options.Get("readyCheck") == "essentials")
	lines[#lines + 1] = Attention.Warnings(group)
	if ns.isShaman and ns.Apply.WaitingFor() then
		lines[#lines + 1] = L.READY_WAITING
	end
	return lines
end

local function CreateReminder()
	-- As a child of the game's frame it disappears when the player answers or the ready check
	-- ends. The game also shows that frame, without its contents, to whoever started the check.
	frame = CreateFrame("Button", "TotemMootReadyCheck", ReadyCheckFrame, "TooltipBackdropTemplate")
	frame:SetPoint("BOTTOM", ReadyCheckFrame, "TOP", 0, 6)
	frame:SetScript("OnClick", ns.Window.ShowBoard)
	Widgets.SetTooltip(frame, function()
		GameTooltip:SetText(L.READY_CLICK)
	end)
	frame.text = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	frame.text:SetPoint("TOPLEFT", PADDING, -PADDING)
	frame.text:SetWidth(WIDTH - 2 * PADDING)
	frame.text:SetJustifyH("LEFT")
	frame.text:SetSpacing(4)
end

local function OnReadyCheck()
	local lines = ReadyCheck.Lines()
	if #lines > 0 then
		if not frame then
			CreateReminder()
		end
		frame.text:SetText(table.concat(lines, "\n"))
		frame:SetSize(WIDTH, frame.text:GetStringHeight() + 2 * PADDING)
	end
	if frame then
		frame:SetShown(#lines > 0)
	end
end

local function OnOptionChanged(value)
	if value == "off" then
		ns.Events.Off("READY_CHECK", OnReadyCheck)
		if frame then
			frame:Hide()
		end
	else
		ns.Events.On("READY_CHECK", OnReadyCheck)
	end
end

--- Call at login.
function ReadyCheck.Start()
	Options.OnChange("readyCheck", OnOptionChanged)
	OnOptionChanged(Options.Get("readyCheck"))
end
