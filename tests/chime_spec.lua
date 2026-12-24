--- Tests the chime: when it plays, with which settings, and how a player picks another sound.

local lu = require("luaunit")
local shaman = require("shaman")

TestChime = {}

local ME, OTHER = "Thrainn Mysticae", "Mira Vale"
local IN_ORDER = { [ME] = { air = "windfury", earth = "strength" }, [OTHER] = { air = "graceofair" } }

--- Starts a raid with two shamans. Timers wait until Advance is called.
local function Start(when, rank)
	local c, ns = shaman.Start(function(c)
		c.group = {
			{ first = "Thrainn", surname = "Mysticae", class = "SHAMAN", rank = rank or 2, group = 1 },
			{ first = "Mira", surname = "Vale", class = "SHAMAN", group = 2 },
			{ first = "Bran", surname = "Holt", class = "MAGE", group = 3 },
		}
		c.inGroup, c.inRaid, c.me = true, true, c.group[1]
	end)
	local due = {}
	C_Timer.After = function(delay, callback)
		due[#due + 1] = { at = c.now + delay, callback = callback }
	end
	--- Lets time pass and returns how many chimes started in that time.
	function c.Advance(seconds)
		local before, finish = #c.sounds, c.now + seconds
		while true do
			local first
			for index, timer in ipairs(due) do
				if timer.at <= finish and (not first or timer.at < due[first].at) then
					first = index
				end
			end
			if not first then
				break
			end
			local timer = table.remove(due, first)
			c.now = math.max(c.now, timer.at)
			timer.callback()
		end
		c.now = finish
		return #c.sounds - before
	end
	c.Advance(10)
	if when then
		ns.Options.Set("chime", when)
		c.Advance(1)
	end
	c.sounds = {}
	return c, ns
end

local function Assign(ns, plan)
	for name, totems in pairs(plan) do
		for element, key in pairs(totems) do
			ns.Group.Edit(name, element, key)
		end
	end
end

function TestChime:testOffByDefault()
	local c, ns = Start()
	Assign(ns, IN_ORDER)
	c.Advance(10)
	ns.Group.Edit(ME, "earth", nil)
	c:Fire("READY_CHECK", "raid1", 30)
	lu.assertEquals(c.Advance(100), 0)
	for _, frame in ipairs(c.frames) do
		lu.assertNil(frame.events.READY_CHECK)
	end
end

function TestChime:testPlaysOnceWhenSomethingGoesWrong()
	local c, ns = Start("broken")
	lu.assertEquals(c.Advance(100), 0, "nothing while the raid is still being assigned")
	ns.Group.Edit(ME, "air", "windfury")
	lu.assertEquals(c.Advance(100), 0)
	Assign(ns, IN_ORDER)
	lu.assertEquals(c.Advance(100), 0, "in order")

	ns.Group.Edit(ME, "earth", nil)
	lu.assertEquals(c.Advance(4), 0, "only if it lasts")
	lu.assertEquals(c.Advance(3), 1)
	lu.assertEquals(c.Advance(300), 0, "no repeats")
	ns.Group.Edit(OTHER, "air", nil)
	lu.assertEquals(c.Advance(300), 0, "it hasn't been in order since")
	Assign(ns, IN_ORDER)
	c.Advance(10)
	ns.Group.Edit(OTHER, "air", nil)
	lu.assertEquals(c.Advance(10), 1)
end

--- Shamans can lock slots long before anyone uses the board. That isn't a plan that can break.
function TestChime:testLockedSlotsAloneAreNotAPlan()
	local c, ns = Start("broken")
	local function Lock(isLocked)
		for name, totems in pairs(IN_ORDER) do
			ns.Group.Live().plan:SetLocks(name, isLocked and totems or nil)
		end
		ns.Group.NotifyChanged()
		return c.Advance(100)
	end
	lu.assertEquals(Lock(true), 0)
	lu.assertEquals(Lock(false), 0)

	ns.Group.Edit(ME, "fire", "searing")
	lu.assertEquals(Lock(true), 0)
	lu.assertEquals(Lock(false), 1, "it is one as soon as something is assigned")
end

function TestChime:testQuickChangesDontCount()
	local c, ns = Start("broken")
	Assign(ns, IN_ORDER)
	c.Advance(10)
	for _ = 1, 5 do
		ns.Group.Edit(ME, "earth", nil)
		lu.assertEquals(c.Advance(4), 0)
		ns.Group.Edit(ME, "earth", "strength")
		lu.assertEquals(c.Advance(4), 0)
	end
end

function TestChime:testAtMostOneAMinute()
	local c, ns = Start("broken")
	Assign(ns, IN_ORDER)
	c.Advance(10)
	ns.Group.Edit(ME, "earth", nil)
	lu.assertEquals(c.Advance(6), 1)
	ns.Group.Edit(ME, "earth", "strength")
	c.Advance(2)
	ns.Group.Edit(ME, "earth", nil)
	lu.assertEquals(c.Advance(40), 0)
	lu.assertEquals(c.Advance(30), 1, "still a problem after a minute")
end

function TestChime:testAShamanWhoLeaves()
	local c, ns = Start("broken")
	Assign(ns, IN_ORDER)
	c.Advance(10)
	c.group[2].online = false
	c:Fire("GROUP_ROSTER_UPDATE")
	lu.assertEquals(c.Advance(10), 0, "nobody else has a free Air slot, so there is nothing to fix")

	c.group[2].online = nil
	c:Fire("GROUP_ROSTER_UPDATE")
	c.Advance(10)
	ns.Group.Edit(ME, "earth", nil)
	ns.Group.Edit(OTHER, "earth", "strength")
	c.Advance(10)
	c.group[2].online = false
	c:Fire("GROUP_ROSTER_UPDATE")
	lu.assertEquals(c.Advance(10), 1, "the player could take over Strength of Earth")
end

function TestChime:testWaitsForTheEndOfCombat()
	local c, ns = Start("broken")
	Assign(ns, IN_ORDER)
	c.Advance(10)
	ns.Group.Edit(ME, "earth", nil)
	c.inCombat = true
	lu.assertEquals(c.Advance(100), 0)
	c.inCombat = false
	c:Fire("PLAYER_REGEN_ENABLED")
	lu.assertEquals(c.Advance(10), 1)
end

function TestChime:testSilentWhileTheBoardIsOpen()
	local c, ns = Start("broken")
	Assign(ns, IN_ORDER)
	c.Advance(10)
	ns.Window.ShowBoard()
	ns.Group.Edit(ME, "earth", nil)
	lu.assertEquals(c.Advance(10), 0)
	TotemMootFrame:Hide()
	ns.Group.Edit(ME, "water", "manaspring")
	lu.assertEquals(c.Advance(100), 0, "the player has seen it")
end

function TestChime:testReadyChecks()
	local c, ns = Start("ready")
	c:Fire("READY_CHECK", "raid1", 30)
	lu.assertEquals(c.Advance(1), 0, "after the game's own sound")
	lu.assertEquals(c.Advance(1), 1)
	Assign(ns, IN_ORDER)
	c:Fire("READY_CHECK", "raid1", 30)
	lu.assertEquals(c.Advance(10), 0, "all is well")
	ns.Group.Edit(ME, "earth", nil)
	lu.assertEquals(c.Advance(100), 0, "only for ready checks")

	ns.Options.Set("chime", "both")
	Assign(ns, IN_ORDER)
	c.Advance(10)
	ns.Group.Edit(ME, "earth", nil)
	c:Fire("READY_CHECK", "raid1", 30)
	lu.assertEquals(c.Advance(100), 1, "one chime for the same problem")
	ns.Options.Set("chime", "off")
	c:Fire("READY_CHECK", "raid1", 30)
	lu.assertEquals(c.Advance(100), 0)
end

function TestChime:testOnlyForProblemsThePlayerCanFix()
	local c, ns = Start("both", 0)
	c:Fire("READY_CHECK", "raid1", 30)
	lu.assertEquals(c.Advance(10), 0, "a member can't assign the missing totems")
	ns.Group.Edit(ME, "air", "windfury")
	lu.assertEquals(c.Advance(10), 0)
	ns.Group.Edit(ME, "fire", "flametongue")
	lu.assertEquals(c.Advance(10), 1, "their own totems clash")
end

function TestChime:testSettingsAreUsedAndHeard()
	local c, ns = Start("ready")
	ns.Options.Set("chimeVolume", 20)
	ns.Options.Set("chimeVolume", 25)
	ns.Options.Set("chimeChannel", "SFX")
	ns.Options.Set("chimeSound", 3175)
	lu.assertEquals(c.Advance(1), 1, "one preview for all changes")
	lu.assertEquals(c.sounds[1], { soundKitID = 3175, uiSoundSubType = "SFX", volumeOverride = 0.25 })

	ns.Options.Set("chime", "off")
	ns.Options.Set("chimeVolume", 50)
	lu.assertEquals(c.Advance(1), 0, "silent while it is off")
end

function TestChime:testEnteringASound()
	local c, ns = Start("ready")
	local dialog = {
		GetEditBox = function(self)
			return self.box
		end,
		Hide = function(self)
			self.hidden = true
		end,
	}
	dialog.box = {
		GetText = function(self)
			return self.value
		end,
		GetParent = function()
			return dialog
		end,
	}
	local function Enter(text)
		ns.Chime.AskForSound()
		lu.assertEquals(c.popup.text1, ns.L.CHIME_PROMPT)
		dialog.box.value = text
		StaticPopupDialogs[c.popup.which].OnAccept(dialog)
		c.Advance(1)
		return ns.Options.Get("chimeSound")
	end
	SOUNDKIT = { MAP_PING = 3175 }
	lu.assertEquals(Enter(" 8960 "), 8960)
	lu.assertEquals(c.sounds[#c.sounds].soundKitID, 8960, "played, so that the player can hear it")
	lu.assertEquals(ns.Options.ChoiceLabel(8960), "Sound ID 8960")
	lu.assertEquals(Enter("map ping"), 3175)
	lu.assertEquals(ns.Options.ChoiceLabel(3175), "Map Ping")

	c.missingSounds = { [77] = true }
	for _, text in ipairs({ "77", "no such sound", "-5", "1.5", "99999999999" }) do
		lu.assertEquals(Enter(text), 3175, text)
		lu.assertStrContains(c.popup.text1, text)
	end
	lu.assertEquals(Enter("  "), 3175)
	lu.assertEquals(c.popup.text1, ns.L.CHIME_PROMPT, "no complaint about an empty box")

	c.muted = true
	lu.assertEquals(Enter("77"), 77, "can't be checked while sound is off")
	c.muted = false
	ns.Chime.Play()
	lu.assertEquals(c.sounds[#c.sounds].soundKitID, 316447, "a sound that doesn't exist is replaced")

	dialog.box.value = "8960"
	StaticPopupDialogs.TOTEMMOOT_SOUND.EditBoxOnEnterPressed(dialog.box)
	lu.assertEquals(ns.Options.Get("chimeSound"), 8960)
	lu.assertTrue(dialog.hidden)
end
