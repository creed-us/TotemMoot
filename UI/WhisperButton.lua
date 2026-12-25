local _, ns = ...

--- The Whisper Totems button on the Moot Board. It is shown only while there is something it could be
-- used for; see Sync/Whispers.lua.

local WhisperButton = {}
ns.WhisperButton = WhisperButton

local L = ns.L
local Whispers, Widgets = ns.Whispers, ns.Widgets

-- Events after which the button may have to be enabled or disabled.
local EVENTS = { "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "ADDON_RESTRICTION_STATE_CHANGED" }

local button
local waiting = false -- true while a refresh is scheduled for the end of the cooldown

--- Updates the button. Called each time the board is redrawn.
function WhisperButton.Refresh()
	button:SetShown(Whispers.IsAvailable())
	if not button:IsShown() then
		return
	end
	local problem, seconds = Whispers.Problem()
	button:SetEnabled(problem == nil)
	if problem == "wait" and not waiting then
		waiting = true
		C_Timer.After(seconds, function()
			waiting = false
			WhisperButton.Refresh()
		end)
	end
end

--- The game's state changes just after these events, so this waits for the next frame.
local function RefreshSoon()
	C_Timer.After(0, WhisperButton.Refresh)
end

local function BuildTooltip()
	local pending = Whispers.Pending()
	local problem, seconds = Whispers.Problem()
	GameTooltip:SetText(L.WHISPER_BUTTON, 1, 1, 1)
	if #pending > 0 then
		GameTooltip:AddLine(L.WHISPER_TIP, 1, 0.82, 0, true)
		for _, whisper in ipairs(pending) do
			local name = ns.Roster.ShortName(ns.Group.Live().roster, whisper.name)
			GameTooltip:AddLine(L.NOTICE_CHANGE:format(name, whisper.totems or L.WHISPER_NO_TOTEMS), 1, 1, 1, true)
		end
	end
	if problem then
		GameTooltip:AddLine(L["WHISPER_" .. problem]:format(seconds), 0.8, 0.8, 0.8, true)
	end
end

--- Creates the button and returns it. The board positions it.
function WhisperButton.Create(parent)
	button = Widgets.NewButton(parent, 110, L.WHISPER_BUTTON, function(self)
		Whispers.Send()
		self:GetScript("OnEnter")(self) -- the mouse is still over the button, so update its tooltip
	end)
	button:Hide()
	button:SetMotionScriptsWhileDisabled(true)
	Widgets.SetTooltip(button, BuildTooltip)
	button:SetScript("OnShow", function()
		for _, event in ipairs(EVENTS) do
			ns.Events.On(event, RefreshSoon)
		end
	end)
	button:SetScript("OnHide", function()
		for _, event in ipairs(EVENTS) do
			ns.Events.Off(event, RefreshSoon)
		end
	end)
	return button
end
