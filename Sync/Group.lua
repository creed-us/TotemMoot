local _, ns = ...

--- Keeps the shared plan the same on everyone's screen, and applies who may change what.
--
-- How clients stay in step:
--   * An edit is sent at once, as the shaman's whole row.
--   * Someone who joins or reloads asks for the plan. The leader answers; assistants, then
--     each shaman for their own row, answer only if nobody has yet.
--   * Anyone allowed to who sees an out-of-date row being sent, sends the newer one.
--   * Not everyone hears about a promotion at the same moment, so an edit made just after
--     one can be turned away by some. Rows are therefore sent again a little later.
--   * For the same reason, someone demoted can still finish what they sent just before.
--   * Someone demoted before an edit could be sent goes back to what the others have.
-- A row can only come from someone allowed to edit it. The game supplies the sender's name,
-- so that can't be faked.

local Group = {}
ns.Group = Group

local Assignments, Codec, Events = ns.Assignments, ns.Codec, ns.Events
local Roster, Spells, Totems, Transport = ns.Roster, ns.Spells, ns.Totems, ns.Transport

local KEEP_AFTER_LOGOUT = 10 * 60 -- seconds; long enough to come back from a disconnect
local MAX_CLOCK_AHEAD = 5 * 60 -- a change dated later than this is a mistake
local ADDON_REPLY_TIME = 15 -- seconds before a silent shaman is shown as not having it
local NOTICE_DELAY = 1.5
local NAME_RETRY_DELAY = 2 -- seconds; the game loads the names of new arrivals a little later
local ROSTER_LAG = 3 -- seconds by which everyone has surely heard about a roster change

local CHANNELS = { RAID = true, PARTY = true, INSTANCE_CHAT = true }

--- What the board shows: { roster, plan, known }. `live` is the real group. `preview` is
-- the made-up raid from /moot test, which is never sent, saved or used for macros.
local live = {
	roster = { members = {}, shamans = {} },
	plan = Assignments.New(),
	known = {}, -- [shaman] = set of totem keys; present only if they have the addon
}
local preview

local firstSeen = {} -- [shaman] = GetTime() when they appeared
local listening = false -- true while in a group
local pendingShares = {} -- [shaman] = { firmUntil } for each scheduled send
local agreed = Assignments.New() -- rows as the others have them, while ours has unsent edits
local demotedAt = {} -- [member] = GetTime() when they stopped being able to edit for others
local pendingRequest -- token
local rankSignature -- who had which rank last time we looked
local sentKnown -- the last hello, to notice newly learned totems
local noticeBefore -- [element] = our totem before the changes about to be announced
local refreshScheduled = false
local spellCheckScheduled = false
local nameRetryScheduled = false
local notifyScheduled = false

--- Set by the window, to redraw.
Group.onChanged = nil

function Group.NotifyChanged()
	if Group.onChanged then
		Group.onChanged()
	end
end

--- As NotifyChanged, but once for everything that arrives in the same frame.
local function NotifySoon()
	if notifyScheduled then
		return
	end
	notifyScheduled = true
	C_Timer.After(0, function()
		notifyScheduled = false
		Group.NotifyChanged()
	end)
end

--- A random delay, so that clients answering the same question don't all talk at once.
local function Between(low, high)
	return low + math.random() * (high - low)
end

local function CanIEdit(name)
	return Roster.CanEdit(live.roster, live.roster.me, name)
end

-------------------------------------------------------------------------------
-- Sending
-------------------------------------------------------------------------------

local function RequestPlan()
	local token = {}
	pendingRequest = token
	C_Timer.After(Between(2, 4), function()
		if pendingRequest == token then
			pendingRequest = nil
			Transport.Send("request", function()
				return { Codec.EncodeRequest() }
			end)
		end
	end)
end

--- Queues a row as it will be when it is actually sent.
local function SendRow(name)
	Transport.Send("row " .. name, function()
		local row = live.plan.rows[name]
		if not row then
			return {}
		elseif CanIEdit(name) then
			agreed.rows[name] = nil
			return Codec.EncodeRow(name, row)
		end
		-- We lost the right to edit while this waited, so nobody will ever see it.
		if agreed.rows[name] then
			live.plan.rows[name], agreed.rows[name] = agreed.rows[name], nil
			RequestPlan()
			Group.NotifyChanged()
		end
		return {}
	end)
end

--- Sends a row later, unless someone else sends it first. That doesn't count during the
-- first `firmFor` seconds, when some may still be turning that person's rows away.
local function ScheduleShare(name, delay, firmFor)
	if pendingShares[name] and not firmFor or not CanIEdit(name) then
		return
	end
	local share = { firmUntil = GetTime() + (firmFor or 0) }
	pendingShares[name] = share
	C_Timer.After(delay, function()
		if pendingShares[name] == share then
			pendingShares[name] = nil
			SendRow(name)
		end
	end)
end

--- How soon we should answer. The leader goes first, so the others usually find it done.
local function MyTurn()
	local me = live.roster.members[live.roster.me]
	if me and me.rank == Roster.LEADER then
		return Between(0.5, 1)
	elseif me and me.rank == Roster.ASSISTANT then
		return Between(2.5, 5)
	end
	return Between(6, 9)
end

--- Offers every row we may send.
local function ShareAll(firmFor)
	for _, shaman in ipairs(live.roster.shamans) do
		ScheduleShare(shaman.name, (firmFor or 0) + MyTurn(), firmFor)
	end
end

local function MyKnownTotems()
	local known = {}
	for key in pairs(Totems.byKey) do
		if Spells.IsKnown(key) then
			known[key] = true
		end
	end
	return known
end

local function SendHello()
	if not listening or not live.roster.me then
		return
	end
	local known = MyKnownTotems()
	live.known[live.roster.me] = known
	sentKnown = Codec.EncodeHello(known)
	Transport.Send("hello", function()
		return { sentKnown }
	end)
	Group.NotifyChanged()
end

-------------------------------------------------------------------------------
-- Our own totems
-------------------------------------------------------------------------------

--- The totem the group gave this character, and who chose it. Nil when nothing was assigned.
function Group.MyAssignment(element)
	if not listening or not live.roster.me then
		return nil
	end
	local key = live.plan:Totem(live.roster.me, element)
	if key then
		return key, live.plan:Cell(live.roster.me, element).by
	end
	return nil
end

local function ChoiceText(choice)
	if choice == Assignments.OWN_CHOICE then
		return ns.L.OWN_CHOICE
	elseif choice == Assignments.CLEARED then
		return ns.L.NOT_SET
	end
	return Spells.DisplayName(choice)
end

local function PrintNotice()
	local before = noticeBefore
	noticeBefore = nil
	if not listening or not ns.Options.Get("announceChanges") then
		return
	end

	local me = live.roster.me
	-- Usually one person, but two assistants can both have changed something.
	local changes, editors = {}, {}
	for _, element in ipairs(Totems.ELEMENTS) do
		local cell = live.plan:Cell(me, element)
		local isDifferent = before[element] ~= nil
			and before[element] ~= (live.plan:Totem(me, element) or false)
		if cell and isDifferent and cell.by ~= me then
			if not changes[cell.by] then
				changes[cell.by] = {}
				editors[#editors + 1] = cell.by
			end
			table.insert(changes[cell.by], ns.L.NOTICE_CHANGE:format(ns.L[element], ChoiceText(cell.totem)))
		end
	end
	for _, editor in ipairs(editors) do
		ns.Print(ns.L.NOTICE:format(editor, table.concat(changes[editor], ", ")))
	end
end

--- Remembers what a totem was before someone else's change, and announces it shortly, so
-- that several quick changes make one line of chat.
local function NoteMyChange(element, previousKey)
	if not noticeBefore then
		noticeBefore = {}
		C_Timer.After(NOTICE_DELAY, PrintNotice)
	end
	if noticeBefore[element] == nil then
		noticeBefore[element] = previousKey or false
	end
end

-------------------------------------------------------------------------------
-- Receiving
-------------------------------------------------------------------------------

local function MaySend(sender, name)
	local demoted = demotedAt[sender.name]
	return Roster.CanEdit(live.roster, sender.name, name)
		or demoted ~= nil and GetTime() - demoted < ROSTER_LAG and live.roster.members[name] ~= nil
end

local function OnRow(sender, message)
	if not MaySend(sender, message.name) then
		return
	end

	local mine = message.name == live.roster.me
	local changed, senderIsBehind = false, false
	local latestAllowed = GetServerTime() + MAX_CLOCK_AHEAD
	for element, cell in pairs(message.cells) do
		if cell.at <= latestAllowed then
			local previousKey = live.plan:Totem(message.name, element)
			if agreed.rows[message.name] then
				agreed:Merge(message.name, element, cell)
			end
			if live.plan:Merge(message.name, element, cell) then
				changed = true
				if mine then
					NoteMyChange(element, previousKey)
				end
			elseif Assignments.IsNewer(live.plan:Cell(message.name, element), cell) then
				senderIsBehind = true
			end
		end
	end

	if senderIsBehind then
		ScheduleShare(message.name, Between(1, 3))
	else
		-- They just told everyone all we know about this shaman, so we needn't.
		local complete = true
		for element in pairs(live.plan.rows[message.name] or {}) do
			complete = complete and message.cells[element] ~= nil
		end
		local share = pendingShares[message.name]
		if complete and share and GetTime() >= share.firmUntil then
			pendingShares[message.name] = nil
		end
	end

	if changed then
		if mine and ns.isShaman then
			ns.Apply.Request()
		end
		NotifySoon()
	end
end

local function OnMessage(_, prefix, text, channel, senderName)
	if prefix ~= Transport.PREFIX or not CHANNELS[channel]
		or issecretvalue(text) or issecretvalue(senderName) then
		return
	end
	local sender = Roster.Resolve(live.roster, senderName)
	local message = sender and sender.name ~= live.roster.me and Codec.Decode(text)
	if not message then
		return
	end

	if message.kind == "row" then
		OnRow(sender, message)
	elseif message.kind == "hello" then
		live.known[sender.name] = message.known
		NotifySoon()
	elseif message.kind == "request" then
		pendingRequest = nil -- the answer goes to everyone, us included
		ShareAll()
		if ns.isShaman then
			C_Timer.After(Between(0.5, 4), SendHello)
		end
	end
end

-------------------------------------------------------------------------------
-- Joining, leaving and roster changes
-------------------------------------------------------------------------------

local function OnSpellsChanged()
	-- Wait out the burst of events, then speak up only if something was learned.
	if spellCheckScheduled then
		return
	end
	spellCheckScheduled = true
	C_Timer.After(2, function()
		spellCheckScheduled = false
		if listening and sentKnown and Codec.EncodeHello(MyKnownTotems()) ~= sentKnown then
			SendHello()
		end
	end)
end

local function Join()
	listening = true
	preview = nil
	Events.On("CHAT_MSG_ADDON", OnMessage)
	RequestPlan()
	C_Timer.After(ROSTER_LAG, function()
		for name in pairs(agreed.rows) do
			SendRow(name) -- edits a reload interrupted
		end
	end)
	if ns.isShaman then
		Events.On("SPELLS_CHANGED", OnSpellsChanged)
		C_Timer.After(Between(2, 4), function()
			SendHello()
			ns.Apply.Request() -- a plan kept from before a reload may already include us
		end)
	end
end

local function Leave()
	listening = false
	Events.Off("CHAT_MSG_ADDON", OnMessage)
	Events.Off("SPELLS_CHANGED", OnSpellsChanged)
	Transport.Clear()
	live.plan:Clear()
	agreed:Clear()
	live.known, firstSeen, pendingShares, demotedAt = {}, {}, {}, {}
	pendingRequest, rankSignature, sentKnown = nil, nil, nil
	if ns.isShaman then
		ns.Apply.Request() -- back to this character's own picks
	end
end

local function RankSignature()
	local ranks = {}
	for name, member in pairs(live.roster.members) do
		if member.rank > Roster.MEMBER then
			ranks[#ranks + 1] = name .. member.rank
		end
	end
	table.sort(ranks)
	return table.concat(ranks, ",")
end

--- Anyone who has been here a while without answering doesn't have the addon. Look again
-- once that can be said of new arrivals.
local function TrackShamans()
	local present, isNew = {}, false
	for _, shaman in ipairs(live.roster.shamans) do
		present[shaman.name] = true
		if not firstSeen[shaman.name] then
			firstSeen[shaman.name] = GetTime()
			isNew = true
			-- An edit for them can also arrive before the news that they joined.
			ScheduleShare(shaman.name, ROSTER_LAG + MyTurn(), ROSTER_LAG)
		end
	end
	for name in pairs(firstSeen) do
		if not present[name] then
			firstSeen[name], live.known[name] = nil, nil
		end
	end
	if isNew then
		C_Timer.After(ADDON_REPLY_TIME + 0.5, Group.NotifyChanged)
	end
end

local OnRosterUpdate

local function RetryNames()
	if nameRetryScheduled then
		return
	end
	nameRetryScheduled = true
	C_Timer.After(NAME_RETRY_DELAY, function()
		nameRetryScheduled = false
		OnRosterUpdate()
	end)
end

local function RefreshRoster()
	refreshScheduled = false
	local before = live.roster
	live.roster = Roster.Read()
	for name, member in pairs(live.roster.members) do
		local previous = before.members[name]
		if previous and previous.rank > member.rank then
			demotedAt[name] = GetTime()
		end
	end

	if live.roster.inGroup then
		if not listening then
			Join()
		end
		TrackShamans()
		local signature = RankSignature()
		if rankSignature and signature ~= rankSignature then
			ShareAll(ROSTER_LAG)
		end
		rankSignature = signature
	elseif listening then
		Leave()
	end
	if live.roster.isLoading then
		RetryNames()
	end
	Group.NotifyChanged()
end

function OnRosterUpdate()
	if listening and not IsInGroup() then
		RefreshRoster() -- at once, in case another group is joined straight away
	elseif not refreshScheduled then
		refreshScheduled = true
		C_Timer.After(0, RefreshRoster)
	end
end

--- Removes saved choices of totems that have since been dropped from the addon.
local function DropUnknownTotems(rows)
	for _, row in pairs(rows) do
		for element, cell in pairs(row) do
			local isTotem = cell.totem ~= Assignments.OWN_CHOICE and cell.totem ~= Assignments.CLEARED
			if isTotem and not Totems.byKey[cell.totem] then
				row[element] = nil
			end
		end
	end
	return rows
end

--- `reloading` is true after /reload. After a real login the saved plan is kept only if it
-- is recent, because it could belong to an earlier group.
local function OnEnteringWorld(_, _, reloading)
	Events.Off("PLAYER_ENTERING_WORLD", OnEnteringWorld)

	local saved = ns.Settings.character.group
	if not reloading and GetServerTime() - saved.savedAt > KEEP_AFTER_LOGOUT then
		saved.rows, saved.agreed = {}, {}
	end
	live.plan = Assignments.New(DropUnknownTotems(saved.rows))
	agreed = Assignments.New(DropUnknownTotems(saved.agreed))
	RefreshRoster()

	-- Just after login the group can take a moment to appear, so don't discard it too soon.
	C_Timer.After(10, function()
		if not listening then
			live.plan:Clear()
			agreed:Clear()
		end
	end)
end

--- Call once at load.
function Group.Start()
	C_ChatInfo.RegisterAddonMessagePrefix(Transport.PREFIX)
	Events.On("PLAYER_ENTERING_WORLD", OnEnteringWorld)
	Events.On("GROUP_ROSTER_UPDATE", OnRosterUpdate)
	Events.On("PLAYER_ROLES_ASSIGNED", OnRosterUpdate)
	Events.On("PLAYER_LOGOUT", function()
		ns.Settings.character.group.savedAt = GetServerTime()
	end)
end

-------------------------------------------------------------------------------
-- For the board
-------------------------------------------------------------------------------

--- The group to show, real or made up: { roster, plan, known }.
function Group.Shown()
	return preview or live
end

function Group.IsPreview()
	return preview ~= nil
end

function Group.SetPreview(group)
	preview = group
	Group.NotifyChanged()
end

function Group.CanEdit(name)
	local roster = Group.Shown().roster
	return Roster.CanEdit(roster, roster.me, name)
end

--- Makes one edit without sending it. Returns false if it isn't allowed or changes nothing.
local function EditCell(name, element, key)
	local group = Group.Shown()
	if not Group.CanEdit(name) then
		return false
	end
	local before = {}
	for other, cell in pairs(group.plan.rows[name] or {}) do
		before[other] = cell -- cells are replaced, never edited, so this is a true copy
	end
	if not group.plan:Set(name, element, key, group.roster.me, GetServerTime()) then
		return false
	end
	if group == live then
		agreed.rows[name] = agreed.rows[name] or before
	end
	return true
end

--- Makes several edits, an array of { name, element, key }. Each shaman's row is sent once,
-- however many of its totems changed, and the window is redrawn once. `key` can also be
-- Assignments.OWN_CHOICE, or nil to clear the slot. Returns false if nothing changed.
function Group.EditAll(edits)
	local changed, isChanged = {}, {} -- names in order, and as a set
	for _, edit in ipairs(edits) do
		if EditCell(edit.name, edit.element, edit.key) and not isChanged[edit.name] then
			isChanged[edit.name] = true
			changed[#changed + 1] = edit.name
		end
	end
	if #changed == 0 then
		return false
	end

	if not Group.IsPreview() then
		for _, name in ipairs(changed) do
			SendRow(name)
		end
		if isChanged[live.roster.me] and ns.isShaman then
			ns.Apply.Request()
		end
	end
	Group.NotifyChanged()
	return true
end

--- Makes one edit, as in EditAll.
function Group.Edit(name, element, key)
	return Group.EditAll({ { name = name, element = element, key = key } })
end

--- True once a shaman has had time to answer and hasn't.
function Group.LacksAddon(name)
	local group = Group.Shown()
	if group == preview then
		return group.known[name] == nil
	end
	return group.known[name] == nil and name ~= group.roster.me
		and firstSeen[name] ~= nil and GetTime() - firstSeen[name] >= ADDON_REPLY_TIME
end

--- The most recent change to anyone still in the group: shaman, element, cell.
function Group.LatestChange()
	local group = Group.Shown()
	local latestName, latestElement, latest
	for _, shaman in ipairs(group.roster.shamans) do
		for element, cell in pairs(group.plan.rows[shaman.name] or {}) do
			if Assignments.IsNewer(cell, latest) then
				latestName, latestElement, latest = shaman.name, element, cell
			end
		end
	end
	return latestName, latestElement, latest
end
