--- Tests the marks for Paladins and Hunters who cover a resistance instead of a shaman.

local lu = require("luaunit")
local Raid = require("raid")
local shaman = require("shaman")

TestCovers = {}

local SETTLE = 40 -- seconds; longer than any delay in Sync/Group.lua
local STILLWIND, WILD_KING, ONYXIA = 3343, 3349, 1084

local function NewRaid()
	local raid = Raid.New({
		{ first = "Lead", surname = "One", class = "WARRIOR", rank = 2 },
		{ first = "Assist", surname = "Two", rank = 1, group = 2 },
		{ first = "Sham", surname = "Three" },
		{ first = "Pal", surname = "Four", class = "PALADIN", group = 2 },
		{ first = "Hunt", surname = "Five", class = "HUNTER" },
	})
	raid:Run(SETTLE)
	return raid
end

local function Set(raid, first, id, key, name)
	local ns = raid.players[first].ns
	ns.Covers.Set(ns.Encounters.byId[id], key, name)
end

--- Returns who covers what on an encounter, as one client sees it.
local function Found(raid, first, id)
	local ns, list = raid.players[first].ns, {}
	for key, member in pairs(ns.Covers.Find(ns.Group.Shown(), ns.Encounters.byId[id])) do
		list[#list + 1] = key .. "=" .. member.name
	end
	table.sort(list)
	return table.concat(list, " ")
end

local function AssertAll(raid, id, expected, reason)
	for first in pairs(raid.players) do
		lu.assertEquals(Found(raid, first, id), expected, first .. " " .. (reason or ""))
	end
end

-------------------------------------------------------------------------------
-- Sharing
-------------------------------------------------------------------------------

function TestCovers:testAMarkReachesEveryoneAndBelongsToOneEncounter()
	local raid = NewRaid()
	Set(raid, "Lead", ONYXIA, "fireresist", "Pal Four")
	raid:Run(5)
	AssertAll(raid, ONYXIA, "fireresist=Pal Four")
	AssertAll(raid, STILLWIND, "")
	Set(raid, "Assist", ONYXIA, "fireresist", nil)
	raid:Run(5)
	AssertAll(raid, ONYXIA, "", "after it was removed")
end

--- An error in one kind of message must not keep the others from being sent, also not after /reload, when
-- the mark is sent again.
function TestCovers:testAMarkThatCannotBeSentDoesNotBlockTheRest()
	local raid, errors = NewRaid(), 0
	local function Break()
		local lead = raid.players.Lead
		lead.client.onError = function()
			errors = errors + 1
		end
		lead.ns.Codec.EncodeCovers = function()
			error("broken")
		end
	end
	local function AssertShared(key)
		raid:Edit("Lead", "Sham", "air", key)
		raid:Run(SETTLE)
		lu.assertEquals(raid.players.Sham.ns.Group.Live().plan:Totem("Sham Three", "air"), key)
	end
	Break()
	Set(raid, "Lead", ONYXIA, "fireresist", "Pal Four")
	AssertShared("windfury")
	lu.assertTrue(errors > 0, "the error is still reported")
	raid:Reload("Lead")
	Break()
	AssertShared("grounding")
end

function TestCovers:testLateJoinersAndReloadsGetTheMarks()
	local raid = NewRaid()
	Set(raid, "Lead", WILD_KING, "natureresist", "Hunt Five")
	raid:Run(5)
	raid:Join({ first = "Late", surname = "Six" })
	raid:Reload("Sham")
	raid:Reload("Lead")
	raid:Run(SETTLE)
	AssertAll(raid, WILD_KING, "natureresist=Hunt Five")
end

--- A mark set while messages are blocked must not be lost if the interface is reloaded.
function TestCovers:testAReloadDoesNotLoseAnUnsentMark()
	local raid = NewRaid()
	raid:SetLocked("Lead", true)
	Set(raid, "Lead", ONYXIA, "fireresist", "Pal Four")
	raid:Run(2)
	lu.assertEquals(Found(raid, "Sham", ONYXIA), "")
	raid:Reload("Lead")
	raid:Run(SETTLE)
	AssertAll(raid, ONYXIA, "fireresist=Pal Four")
end

function TestCovers:testAMarkThatCanNoLongerBeSentIsUndone()
	local raid = NewRaid()
	Set(raid, "Lead", ONYXIA, "fireresist", "Pal Four")
	raid:Run(5)
	raid:SetLocked("Assist", true)
	Set(raid, "Assist", ONYXIA, "fireresist", nil)
	lu.assertEquals(Found(raid, "Assist", ONYXIA), "")
	raid:SetRank("Assist", 0)
	raid:Run(SETTLE)
	raid:SetLocked("Assist", false)
	raid:Run(SETTLE)
	AssertAll(raid, ONYXIA, "fireresist=Pal Four")
end

--- The same, with a reload before the message could be sent.
function TestCovers:testAnUnsentMarkIsUndoneAlsoAfterAReload()
	local raid = NewRaid()
	raid:SetLocked("Assist", true)
	Set(raid, "Assist", ONYXIA, "fireresist", "Pal Four")
	raid:SetRank("Assist", 0)
	raid:Reload("Assist")
	raid:SetLocked("Assist", true)
	raid:Run(SETTLE)
	raid:SetLocked("Assist", false)
	raid:Run(SETTLE)
	AssertAll(raid, ONYXIA, "")
end

function TestCovers:testOnlyTheLeaderAndAssistantsCanSetMarks()
	local raid = NewRaid()
	Set(raid, "Sham", ONYXIA, "fireresist", "Pal Four")
	raid.players.Sham.ns.Transport.Send("forged", function()
		return { "1C:1084:8184,Pal Four,1000,Lead One" }
	end)
	raid:Run(5)
	AssertAll(raid, ONYXIA, "")
end

function TestCovers:testUnusableMessagesAreIgnored()
	local raid = NewRaid()
	raid.players.Lead.ns.Transport.Send("odd", function()
		return {
			"1C:1084:8184,Pal Four,99999999999,Lead One", -- from the future
			"1C:999999:8184,Pal Four,1000,Lead One", -- an encounter this version doesn't know
			"1C:1084:8143,Pal Four,1000,Lead One", -- Tremor
			"1C:1084:8184,|cffPal,1000,Lead One",
			"1C:1084",
		}
	end)
	raid:Run(10)
	lu.assertEquals(raid.players.Sham.env.TotemMootCharDB.group.covers, {})
	lu.assertEquals(raid.players.Sham.client.errors or {}, {})
end

function TestCovers:testAMarkCountsOnlyWhileThePlayerIsThere()
	local raid = NewRaid()
	Set(raid, "Lead", ONYXIA, "fireresist", "Pal Four")
	raid:Run(5)
	raid:Disconnect("Pal")
	raid:Run(5)
	AssertAll(raid, ONYXIA, "", "while they are offline")
	raid:Reconnect("Pal")
	raid:Run(SETTLE)
	AssertAll(raid, ONYXIA, "fireresist=Pal Four")
	raid:Leave("Pal")
	raid:Run(5)
	lu.assertEquals(Found(raid, "Lead", ONYXIA), "", "after they left")
end

--- An assistant who comes back shares the marks that the others have missed.
function TestCovers:testAMarkSurvivesIfOnlyAnAbsentAssistantHasIt()
	local raid = NewRaid()
	raid:SetRank("Sham", 1)
	raid:Disconnect("Sham")
	Set(raid, "Assist", ONYXIA, "fireresist", "Pal Four")
	raid:Disconnect("Lead")
	raid:Run(5)
	raid:Disconnect("Assist")
	raid:Reconnect("Sham")
	raid:Reconnect("Lead")
	raid:Run(SETTLE)
	raid:Reconnect("Assist")
	raid:Run(SETTLE)
	AssertAll(raid, ONYXIA, "fireresist=Pal Four")
end

function TestCovers:testLeavingTheGroupForgetsTheMarks()
	local raid = NewRaid()
	Set(raid, "Lead", ONYXIA, "fireresist", "Pal Four")
	raid:Run(5)
	raid:Leave("Sham")
	raid:Run(5)
	lu.assertEquals(raid.players.Sham.env.TotemMootCharDB.group.covers, {})
end

--- A Paladin has one aura, so marking them for a second totem takes away the first.
function TestCovers:testOnePlayerCoversOneTotemPerEncounter()
	local raid = NewRaid()
	Set(raid, "Lead", STILLWIND, "fireresist", "Pal Four")
	raid:Run(5)
	Set(raid, "Lead", STILLWIND, "frostresist", "Pal Four")
	raid:Run(5)
	AssertAll(raid, STILLWIND, "frostresist=Pal Four")
	Set(raid, "Lead", STILLWIND, "frostresist", nil)
	raid:Run(5)
	AssertAll(raid, STILLWIND, "", "the first one doesn't come back")

	Set(raid, "Lead", STILLWIND, "fireresist", "Pal Four")
	Set(raid, "Assist", STILLWIND, "frostresist", "Pal Four")
	raid:Run(SETTLE)
	local seen = Found(raid, "Lead", STILLWIND)
	lu.assertTrue(seen == "fireresist=Pal Four" or seen == "frostresist=Pal Four", seen)
	AssertAll(raid, STILLWIND, seen, "after two marks at the same time")
end

function TestCovers:testTheMessage()
	local codec = NewRaid().players.Lead.ns.Codec
	local marks = {
		fireresist = { totem = "Pal Four", by = "Lead One", at = 1000 },
		frostresist = { totem = "none", by = "Assist Two", at = 1001 },
	}
	local messages = codec.EncodeCovers(STILLWIND, marks)
	lu.assertEquals(#messages, 1)
	lu.assertEquals(codec.Decode(messages[1]), { kind = "covers", encounter = STILLWIND, marks = marks })
	for _, cell in pairs(marks) do
		cell.totem, cell.by = ("x"):rep(78), ("y"):rep(78)
	end
	messages = codec.EncodeCovers(STILLWIND, marks)
	lu.assertEquals(#messages, 2, "names that are too long for one message")
	for _, message in ipairs(messages) do
		lu.assertTrue(#message <= 255)
	end
end

-------------------------------------------------------------------------------
-- The board
-------------------------------------------------------------------------------

local function Open(rank, second)
	local c, ns = shaman.Start(function(c)
		c.group = {
			{ first = "Thrainn", surname = "Mysticae", class = "SHAMAN", rank = rank or 2, group = 1 },
			{ first = "Mira", surname = "Vale", class = "SHAMAN", group = 2 },
			{ first = "Bran", surname = "Holt", class = second or "PALADIN", group = 3 },
		}
		c.me, c.inGroup, c.inRaid = c.group[1], true, true
	end)
	ns.Window.Open("board")
	ns.Settings.account.encounter = STILLWIND
	ns.Group.NotifyChanged()
	return c, ns, TotemMootFrame.tabs[1].panel
end

local function Chip(board, key)
	for _, chip in ipairs(board.encounter.chips) do
		if chip.shown and chip.advice.keys[1] == key then
			return chip
		end
	end
end

local function Labels(menu)
	local labels = {}
	for index, option in ipairs(menu.options) do
		labels[index] = option.label
	end
	return labels
end

local function Tooltip(chip)
	local lines = {}
	GameTooltip.SetText = function(_, text)
		lines[#lines + 1] = text
	end
	GameTooltip.AddLine = GameTooltip.SetText
	GameTooltip.AddDoubleLine = function(_, left, right)
		lines[#lines + 1] = left .. "|" .. right
	end
	chip.scripts.OnEnter(chip)
	return lines
end

function TestCovers:testMarkingAPaladinFromTheMenu()
	local c, ns, board = Open()
	local chip = Chip(board, "fireresist")
	lu.assertEquals(chip.coverage.state, "missing")
	chip.scripts.OnClick(chip)
	lu.assertEquals(c.menu.titles, { "Assign fireresist", "Covered by Fire Resistance Aura" })
	lu.assertEquals(Labels(c.menu), { "Thrainn, group 1", "Mira, group 2", "Bran, group 3" })
	c.menu.options[3].pick()
	lu.assertEquals(chip.coverage.state, "covered")
	lu.assertEquals(Tooltip(chip)[3], "Bran|Fire Resistance Aura")
	lu.assertNil(ns.Group.Shown().plan.rows["Bran Holt"], "no totem was assigned")

	local frost = Chip(board, "frostresist")
	frost.scripts.OnClick(frost)
	lu.assertStrContains(Labels(c.menu)[3], "replaces Fire Resistance Aura")
	c.menu.options[3].pick()
	lu.assertEquals({ chip.coverage.state, frost.coverage.state }, { "missing", "covered" })
	c.menu.options[3].pick()
	lu.assertEquals(frost.coverage.state, "missing", "again to take it back")
end

function TestCovers:testTheChipShowsTheAuraAndLosesItsColor()
	local _, ns, board = Open()
	local chip, color, icon = Chip(board, "fireresist"), nil, nil
	chip.background.SetColorTexture = function(_, ...)
		color = { ... }
	end
	chip.icon.SetTexture = function(_, texture)
		icon = texture
	end
	C_Spell.GetSpellTexture = function(id)
		return id
	end
	ns.Group.NotifyChanged()
	lu.assertEquals({ color, icon }, { { 1, 0.6, 0.1, 0.3 }, 8184 })
	ns.Covers.Set(ns.Encounters.byId[STILLWIND], "fireresist", "Bran Holt")
	lu.assertEquals({ color, icon }, { { 1, 1, 1, 0.08 }, 19891 })
end

function TestCovers:testWhoIsOffered()
	local c, _, board = Open(0)
	local chip = Chip(board, "fireresist")
	chip.scripts.OnClick(chip)
	lu.assertEquals(Labels(c.menu), { "Thrainn, group 1" }, "members without a rank only assign themselves")

	local ns
	c, ns, board = Open(2, "HUNTER")
	chip = Chip(board, "fireresist")
	chip.scripts.OnClick(chip)
	lu.assertEquals(#c.menu.options, 2, "a Hunter has no Fire Resistance")
	lu.assertEquals(#c.menu.titles, 1)
	ns.Settings.account.encounter = WILD_KING
	ns.Group.NotifyChanged()
	chip = Chip(board, "natureresist")
	chip.scripts.OnClick(chip)
	lu.assertEquals(Labels(c.menu)[3], "Bran, group 3")
	lu.assertEquals(c.menu.titles[2], "Covered by Aspect of the Wild")
end

function TestCovers:testATotemOnTopOfTheMarkIsARedWarning()
	local _, ns, board = Open()
	ns.Group.Edit("Mira Vale", "water", "fireresist")
	lu.assertEquals(board.status.text_:find("warning"), nil)
	ns.Covers.Set(ns.Encounters.byId[STILLWIND], "fireresist", "Bran Holt")
	local problem = board.list.rows[2].cells[3].problem
	lu.assertEquals({ problem.kind, problem.severity, problem.other }, { "duplicate", "high", "Bran Holt" })
	lu.assertEquals(board.status.text_, ns.L.CLASHES_ONE)
	ns.Settings.account.encounter = ONYXIA
	ns.Group.NotifyChanged()
	lu.assertNil(board.list.rows[2].cells[3].problem, "the mark is for another encounter")
end

function TestCovers:testAutoFillAndRemindersLeaveItOut()
	local _, ns = Open()
	local encounter = ns.Encounters.byId[STILLWIND]
	local function Suggested()
		local group, keys = ns.Group.Live(), {}
		local changes = ns.Suggest.Fill(encounter, group.roster, group.plan, group.known, function()
			return true
		end, false, ns.Covers.Find(group, encounter))
		for _, change in ipairs(changes) do
			keys[change.to or change.from] = true
		end
		return keys
	end
	local function Missing()
		return table.concat(ns.Attention.Missing(ns.Group.Live(), false), "\n")
	end
	lu.assertTrue(Suggested().fireresist)
	lu.assertStrContains(Missing(), "fireresist")
	ns.Covers.Set(encounter, "fireresist", "Bran Holt")
	lu.assertNil(Suggested().fireresist)
	lu.assertTrue(Suggested().frostresist)
	lu.assertNotStrContains(Missing(), "fireresist")
	lu.assertStrContains(Missing(), "frostresist")
end

--- A totem that someone else covers may make room for one that is needed.
function TestCovers:testAutoFillMayReplaceACoveredTotem()
	local _, ns = Open()
	local group, encounter = ns.Group.Live(), ns.Encounters.byId[WILD_KING]
	local cover = { name = "Bran Holt" }
	for _, name in ipairs({ "Thrainn Mysticae", "Mira Vale" }) do
		ns.Group.Edit(name, "air", "natureresist")
	end
	local changes = ns.Suggest.Fill(encounter, group.roster, group.plan, group.known, function()
		return true
	end, false, { natureresist = cover })
	local air = {}
	for _, change in ipairs(changes) do
		if change.element == "air" then
			air[#air + 1] = change.to
		end
	end
	table.sort(air)
	lu.assertEquals(air, { "graceofair", "windfury" })
end

function TestCovers:testTheExampleRaidHasAHunterAndAPaladin()
	local c, ns, board = Open(0)
	SlashCmdList.TOTEMMOOT("test")
	for id, key in pairs({ [WILD_KING] = "natureresist", [ONYXIA] = "fireresist" }) do
		ns.Settings.account.encounter = id
		ns.Group.NotifyChanged()
		local chip = Chip(board, key)
		chip.scripts.OnClick(chip)
		c.menu.options[#c.menu.options].pick()
		lu.assertEquals(chip.coverage.state, "covered")
	end
	lu.assertEquals(TotemMootCharDB.group.covers, {}, "nothing is saved")
end
