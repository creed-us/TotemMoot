local _, ns = ...

--- An optional sound for problems with the assignments. It is off by default, and is for the same
-- problems that change the color of the minimap icon.
--
-- It can play when a ready check starts, and when assignments that were in order no longer are,
-- for example because a shaman has left. For the second case:
--
--   - Nothing plays while a new group is still being assigned.
--   - The problem has to last a few seconds, so that a quick change doesn't count.
--   - It plays once. The assignments have to be in order again before it can play another time.
--   - Nothing plays in combat, or while the player has the Moot Board open.

local Chime = {}
ns.Chime = Chime

local L = ns.L
local Attention, Group, Options = ns.Attention, ns.Group, ns.Options

local CHECK_DELAY = 0.5 -- seconds; combines changes made in quick succession into one check
local SETTLE = 5 -- seconds a problem has to last
local INTERVAL = 60 -- seconds between two chimes for new problems
local READY_DELAY = 1.5 -- seconds after a ready check starts, so that its own sound can be heard
local PREVIEW_DELAY = 0.3 -- seconds; a slider sends many changes while it is dragged
local MAX_SOUND = 9999999

local checkAt, brokenSince, lastPlayed, playing, previewAt
local wasFine = false -- true if the assignments were in order at the last check

-------------------------------------------------------------------------------
-- Playing the sound
-------------------------------------------------------------------------------

--- Plays a sound with the player's channel and volume. Returns its handle, or nil if nothing plays.
local function PlayKit(id)
	local isPlaying, handle = C_Sound.PlaySoundWithOptions({
		soundKitID = id,
		uiSoundSubType = Options.Get("chimeChannel"),
		volumeOverride = Options.Get("chimeVolume") / 100,
	})
	return isPlaying and handle or nil
end

--- Plays the chime. Stops the previous one if it is still playing.
function Chime.Play()
	if playing then
		StopSound(playing)
	end
	playing = PlayKit(Options.Get("chimeSound")) or PlayKit(ns.Settings.DEFAULT_OPTIONS.chimeSound)
end

--- Plays the chime after its settings have changed, so that the player can hear the difference.
local function Preview()
	if Options.Get("chime") == "off" then
		return
	end
	local at = GetTime() + PREVIEW_DELAY
	previewAt = at
	C_Timer.After(PREVIEW_DELAY, function()
		if previewAt == at then
			Chime.Play()
		end
	end)
end

-------------------------------------------------------------------------------
-- Entering a sound
-------------------------------------------------------------------------------

--- True if the game has a sound with this ID. Nothing plays either if the player has turned sound
-- off, so in that case any ID is accepted.
local function Exists(id)
	local handle = PlayKit(id)
	local isFound = handle ~= nil
	if not isFound then
		handle = PlayKit(ns.Settings.DEFAULT_OPTIONS.chimeSound)
		isFound = handle == nil
	end
	if handle then
		StopSound(handle)
	end
	return isFound
end

--- Returns the ID for what the player typed, or nil if there is no such sound. This can be an ID or
-- one of the names in the game's SOUNDKIT table, such as "Map Ping" for MAP_PING.
function Chime.FindSound(text)
	text = strtrim(text)
	local id = tonumber(text) or SOUNDKIT[text:upper():gsub("%s+", "_")]
	if id and id >= 1 and id <= MAX_SOUND and id % 1 == 0 and Exists(id) then
		return id
	end
	return nil
end

local function OnSoundEntered(text)
	local id = Chime.FindSound(text)
	if id then
		Options.Set("chimeSound", id)
	elseif strtrim(text) ~= "" then
		-- The game closes the popup after this function, so open it again in the next frame.
		C_Timer.After(0, function()
			StaticPopup_Show("TOTEMMOOT_SOUND", L.CHIME_NOT_FOUND:format(text))
		end)
	end
end

StaticPopupDialogs.TOTEMMOOT_SOUND = {
	text = "%s",
	button1 = ACCEPT,
	button2 = CANCEL,
	hasEditBox = true,
	maxLetters = 60,
	OnAccept = function(dialog)
		OnSoundEntered(dialog:GetEditBox():GetText())
	end,
	EditBoxOnEnterPressed = function(editBox)
		OnSoundEntered(editBox:GetText())
		editBox:GetParent():Hide()
	end,
	EditBoxOnEscapePressed = function(editBox)
		editBox:GetParent():Hide()
	end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
}

--- Asks the player for a sound. With a controller, the game's popups have the same problem as its menus; see
-- UI/Menus.lua.
function Chime.AskForSound()
	if ns.Gamepad.IsOn() then
		ns.Print(L.CHIME_KEYBOARD)
	else
		StaticPopup_Show("TOTEMMOOT_SOUND", L.CHIME_PROMPT)
	end
end

-------------------------------------------------------------------------------
-- When to play
-------------------------------------------------------------------------------

--- True if any shaman in the group has been assigned a totem. Totems that shamans have locked themselves
-- don't count.
local function HasAssignments(group)
	for _, shaman in ipairs(group.roster.shamans) do
		for _, element in ipairs(ns.Totems.ELEMENTS) do
			if group.plan:Totem(shaman.name, element) and not group.plan:IsLocked(shaman.name, element) then
				return true
			end
		end
	end
	return false
end

local Check

--- Runs Check after `delay` seconds. If an earlier check is due, that one is enough: it starts another
-- one if needed.
local function CheckIn(delay)
	local at = GetTime() + delay
	if checkAt and checkAt <= at then
		return
	end
	checkAt = at
	C_Timer.After(delay, function()
		if checkAt == at then
			checkAt = nil
			Check()
		end
	end)
end

function Check()
	if InCombatLockdown() then
		return -- checked again when combat ends
	end
	local group = Group.Live()
	if #Attention.Problems(group) == 0 then
		-- In a group whose assignments the player ignores, there are never any problems.
		wasFine = group.roster.inGroup and not Attention.IsIgnored(group) and HasAssignments(group)
		brokenSince = nil
		return
	elseif not wasFine then
		return
	elseif ns.Window.IsBoardOpen() then
		wasFine, brokenSince = false, nil -- the player can see it
		return
	end

	local now = GetTime()
	brokenSince = brokenSince or now
	local playAt = math.max(brokenSince + SETTLE, lastPlayed and lastPlayed + INTERVAL or 0)
	if now < playAt then
		CheckIn(playAt - now)
	else
		wasFine, brokenSince, lastPlayed = false, nil, now
		Chime.Play()
	end
end

local function CheckSoon()
	local when = Options.Get("chime")
	if when == "broken" or when == "both" then
		CheckIn(CHECK_DELAY)
	end
end

local function OnReadyCheck()
	C_Timer.After(READY_DELAY, function()
		if not InCombatLockdown() and #Attention.Problems(Group.Live()) > 0 then
			wasFine, brokenSince = false, nil -- so that the same problem doesn't cause a second chime
			Chime.Play()
		end
	end)
end

local function OnOptionChanged(when)
	local Events = ns.Events
	local onReady = (when == "ready" or when == "both") and Events.On or Events.Off
	local onBroken = (when == "broken" or when == "both") and Events.On or Events.Off
	onReady("READY_CHECK", OnReadyCheck)
	onBroken("PLAYER_REGEN_ENABLED", CheckSoon)
	wasFine, brokenSince = false, nil
	CheckSoon()
end

--- Call at login.
function Chime.Start()
	OnOptionChanged(Options.Get("chime"))
	Options.OnChange("chime", function(when)
		OnOptionChanged(when)
		Preview()
	end)
	for _, option in ipairs({ "chimeSound", "chimeVolume", "chimeChannel" }) do
		Options.OnChange(option, Preview)
	end
	Group.OnChange(CheckSoon)
end
