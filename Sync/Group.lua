local _, ns = ...

--- Shares the plan between clients and checks who may change it.
--
-- Synchronization rules:
--   * An edit is sent immediately, as the shaman's whole row.
--   * A client that joins or reloads requests the plan. The leader answers first, then
--     assistants, then each shaman for their own row. A client doesn't answer if another
--     client already has.
--   * A client that receives an out-of-date row sends the newer one, if it may edit that row.
--   * Clients learn about a promotion at different times, so some may reject an edit made right
--     after one. Such rows are sent again a few seconds later.
--   * For the same reason, rows from a member who was just demoted are accepted for a few
--     seconds.
--   * If a member is demoted before their edit has been sent, the edit is undone.
--   * Shamans can let guild members, friends and players they trust change their totems without a
--     rank. Only the shaman's client can check this, so such a change is sent as a proposal. The shaman's client
--     makes the change and sends the row. Other clients ignore proposals.
--
-- A row is accepted only from the leader, an assistant or the shaman it belongs to. The sender's
-- name is supplied by the game and can't be forged.
--
-- Shamans can lock slots. A shaman's hello lists the locked ones and their totems. Every client shows those
-- and doesn't change them; see Model/Assignments.lua.

local Group = {}
ns.Group = Group

local Assignments, Codec, Events = ns.Assignments, ns.Codec, ns.Events
local Roster, Spells, Totems, Transport = ns.Roster, ns.Spells, ns.Totems, ns.Transport

local KEEP_AFTER_LOGOUT = 10 * 60 -- seconds; allows for a disconnect
local MAX_CLOCK_AHEAD = 5 * 60 -- seconds; changes dated later than this are rejected
local ADDON_REPLY_TIME = 15 -- seconds without a hello before a shaman is shown as not having the addon
local NOTICE_DELAY = 1.5
local NAME_RETRY_DELAY = 2 -- seconds; the client loads the names of new members with a delay
local GUILD_SCAN_INTERVAL = 10 -- seconds between checks for the guilds of members who have come nearby
local ANSWER_TIME = 5 -- seconds to wait for the answer to a proposal
local ROSTER_LAG = 3 -- seconds after which every client is assumed to have processed a roster change

local CHANNELS = { RAID = true, PARTY = true, INSTANCE_CHAT = true }

--- Stands for a version whose messages this one can't read.
Group.INCOMPATIBLE = "incompatible"

--- The data shown on the Moot Board: { roster, plan, covers, known, notFollowing, versions, openTo }, and
-- `steps` and `undone`, the changes that can be undone and redone; see Sync/History.lua.
-- `live` is the real group. `preview` is the example raid from /moot test, which is never sent, saved or
-- used for macros.
local live = {
	roster = { members = {}, shamans = {} },
	plan = Assignments.New(),
	covers = Assignments.New(), -- who covers a resistance instead of a shaman; see Sync/Covers.lua
	known = {}, -- [shaman] = set of totem keys, or nil if they haven't sent a hello
	notFollowing = {}, -- [shaman] = true if they follow nobody, or the set of editors they don't follow
	versions = {}, -- [shaman] = version of the addon, or Group.INCOMPATIBLE
	openTo = {}, -- [shaman] = who may change their totems without a rank; see Trust.IsOpenToMe
}
local preview

local firstSeen = {} -- [shaman] = GetTime() when they were first seen in the group
local listening = false -- true while in a group
local pendingShares = {} -- [shaman] = { firmUntil } for each scheduled share
local agreed = Assignments.New() -- for shamans with unsent edits, the row as the rest of the group has it
local proposals = {} -- [shaman] = { [element] = choice } for the changes that haven't been answered
local unanswered -- a shaman who didn't answer the last proposal, or nil
local demotedAt = {} -- [member] = GetTime() when they lost the right to edit other rows
local pendingRequest -- identifies the scheduled request
local rankSignature -- ranks at the last roster update, used to detect promotions and demotions
local sentHello -- the last hello sent, as an array of messages; used to detect changes
local scanningGuilds = false -- true while ScanGuilds is scheduled
local noticeBefore -- [element] = this character's totem before the changes that are waiting to be announced
local refreshScheduled = false
local helloScheduled = false
local helloCheckScheduled = false
local nameRetryScheduled = false
local notifyScheduled = false

local listeners = {}

--- Calls `listener()` each time the group, the plan or the selected encounter changes.
function Group.OnChange(listener)
	listeners[#listeners + 1] = listener
end

function Group.NotifyChanged()
	for _, listener in ipairs(listeners) do
		listener()
	end
end

--- Same as NotifyChanged, but redraws once for all changes received in the same frame.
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

--- Returns a random delay, so that clients answering the same request don't all send at once.
local function Between(low, high)
	return low + math.random() * (high - low)
end

local function CanIEdit(name)
	return Roster.CanEdit(live.roster, live.roster.me, name)
end

--- True if the player has no rank and this shaman lets them change their totems anyway.
local function CanPropose(name)
	local shaman, openTo = live.roster.members[name], live.openTo[name]
	return shaman ~= nil and shaman.online and openTo ~= nil and ns.Trust.IsOpenToMe(name, openTo)
end

--- True if a shaman doesn't follow whoever assigned this slot, but does follow `by`. Assigning the
-- same totem again is then a change, because the shaman's macros start to use it.
local function TakesOver(group, name, element, by)
	local cell = group.plan:Cell(name, element)
	return cell ~= nil
		and cell.by ~= by
		and Group.IgnoresAssignments(name, cell.by, group)
		and not Group.IgnoresAssignments(name, by, group)
end

--- Call after one of this character's assignments has changed. `previous` is the one before. If the
-- player doesn't follow whoever made the change, the previous one is kept, because their macros
-- still use it.
local function KeepReplaced(element, previous)
	local replaced = ns.Settings.character.group.replaced
	if ns.Trust.Follows(live.plan:Cell(live.roster.me, element).by) then
		replaced[element] = nil
	elseif previous then
		replaced[element] = replaced[element] or {}
		replaced[element][previous.by] = previous
	end
end

--- Shows this character's own locked slots on the board.
local function UpdateMyLocks()
	if ns.isShaman and live.roster.me then
		live.plan:SetLocks(live.roster.me, ns.Loadout.LockedChoices())
	end
end

--- Stores a change made on this client. Returns false if it changes nothing.
local function StoreEdit(group, name, element, choice, by)
	local before = {}
	for other, cell in pairs(group.plan.rows[name] or {}) do
		before[other] = cell -- cells are replaced rather than modified, so copying the references is enough
	end
	if not group.plan:Set(name, element, choice, by, GetServerTime(), TakesOver(group, name, element, by)) then
		return false
	end
	if group == live then
		agreed.rows[name] = agreed.rows[name] or before
		if name == live.roster.me then
			KeepReplaced(element, before[element])
		end
	end
	return true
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
				return { Codec.EncodeRequest(ns.Version.MINE) }
			end)
		end
	end)
end

Group.RequestPlan = RequestPlan

--- Queues a shaman's row. The message is built when it is sent, so it has the latest changes.
local function SendRow(name)
	Transport.Send("row " .. name, function()
		local row = live.plan.rows[name]
		if not row then
			return {}
		elseif CanIEdit(name) then
			agreed.rows[name] = nil
			return Codec.EncodeRow(name, row)
		end
		-- The player lost the right to edit this row while it was queued, so the edit can't be
		-- shared.
		if agreed.rows[name] then
			live.plan.rows[name], agreed.rows[name] = agreed.rows[name], nil
			RequestPlan()
			Group.NotifyChanged()
		end
		return {}
	end)
end

--- Queues the changes the player wants to make to a shaman's row. The board shows them when the
-- shaman's client has made them.
local function SendProposal(name)
	local choices = proposals[name]
	unanswered = nil
	Transport.Send("proposal " .. name, function()
		C_Timer.After(ANSWER_TIME, function()
			-- While messages are blocked, this one is still in the queue.
			if proposals[name] == choices and not Transport.Problem() then
				proposals[name], unanswered = nil, name
				Group.NotifyChanged()
			end
		end)
		return { Codec.EncodeProposal(name, choices) }
	end)
end

--- Sends a row after `delay` seconds, unless another client sends it first. Rows from other
-- clients are disregarded for this purpose during the first `firmFor` seconds, because some
-- members may still be rejecting them.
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

--- Returns how long to wait before answering a request. The leader has the shortest delay.
local function MyTurn()
	local me = live.roster.members[live.roster.me]
	if me and me.rank == Roster.LEADER then
		return Between(0.5, 1)
	elseif me and me.rank == Roster.ASSISTANT then
		return Between(2.5, 5)
	end
	return Between(6, 9)
end

--- Schedules a share of every row the player may edit. Rows are spaced by
-- Transport.SEND_INTERVAL to match the rate at which they are sent. Without the spacing,
-- assistants would start answering while the leader's rows were still queued.
local function ShareAll(firmFor)
	for index, shaman in ipairs(live.roster.shamans) do
		local delay = (firmFor or 0) + MyTurn() + (index - 1) * Transport.SEND_INTERVAL
		ScheduleShare(shaman.name, delay, firmFor)
	end
	ns.Covers.ShareAll((firmFor or 0) + MyTurn() + #live.roster.shamans * Transport.SEND_INTERVAL, firmFor)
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

--- Returns the player's hello as an array of messages.
local function MyHello(known)
	local isFollowing = not ns.Trust.IgnoresEveryone()
	local openTo = ns.Trust.OpenTo()
	local messages = Codec.EncodeTrusted(openTo)
	table.insert(
		messages,
		1,
		Codec.EncodeHello({
			known = known,
			follows = isFollowing,
			refused = isFollowing and ns.Trust.Refused() or {},
			openTo = openTo,
			locked = ns.Loadout.LockedChoices(),
			version = ns.Version.MINE,
		})
	)
	return messages
end

local function SendHello()
	if not listening or not live.roster.me then
		return
	end
	local known = MyKnownTotems()
	live.known[live.roster.me] = known
	sentHello = MyHello(known)
	Transport.Send("hello", function()
		return { unpack(sentHello) } -- a copy, because Transport removes the messages it has sent
	end)
	Group.NotifyChanged()
end

--- Sends a hello after a random delay. Further calls before it is sent have no effect.
local function SendHelloSoon(low, high)
	if helloScheduled then
		return
	end
	helloScheduled = true
	C_Timer.After(Between(low, high), function()
		helloScheduled = false
		SendHello()
	end)
end

-------------------------------------------------------------------------------
-- Assignments for this character
-------------------------------------------------------------------------------

--- Returns the totem assigned to this character on the board for an element and who assigned it, or
-- nil if nothing is assigned or the slot is locked. The player may not follow whoever that is.
function Group.MyAssignment(element)
	if not listening or not live.roster.me or ns.Loadout.IsLocked(element) then
		return nil
	end
	local key = live.plan:Totem(live.roster.me, element)
	if key then
		return key, live.plan:Cell(live.roster.me, element).by
	end
	return nil
end

--- Returns the assigned totem that this character's macros use for an element and who assigned it,
-- or nil if they use the player's preference, as in a locked slot. It comes from the latest change by
-- someone the player follows. Someone they don't follow may have changed the slot on the board since then.
function Group.MyFollowedAssignment(element)
	if not listening or not live.roster.me or ns.Loadout.IsLocked(element) then
		return nil
	end
	local latest = live.plan:Cell(live.roster.me, element)
	if latest and not ns.Trust.Follows(latest.by) then
		latest = nil
		for _, cell in pairs(ns.Settings.character.group.replaced[element] or {}) do
			if ns.Trust.Follows(cell.by) and Assignments.IsNewer(cell, latest) then
				latest = cell
			end
		end
	end
	if latest and Totems.byKey[latest.totem] then
		return latest.totem, latest.by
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
	-- Several people may have made changes since the last announcement.
	local changes, editors = {}, {}
	for _, element in ipairs(Totems.ELEMENTS) do
		local cell = live.plan:Cell(me, element)
		local isDifferent = before[element] ~= nil and before[element] ~= (Group.MyFollowedAssignment(element) or false)
		local isTheirs = cell and cell.by ~= me and ns.Trust.Follows(cell.by) and not ns.Loadout.IsLocked(element)
		if isTheirs and isDifferent then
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

--- Stores the assigned totem in use before another player's change and schedules the announcement. The
-- short delay combines changes made in quick succession into one chat message.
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

--- True if this member lost the right to edit other rows a moment ago.
local function WasJustDemoted(sender)
	local demoted = demotedAt[sender.name]
	return demoted ~= nil and GetTime() - demoted < ROSTER_LAG
end

local function MaySend(sender, name)
	return Roster.CanEdit(live.roster, sender.name, name) or WasJustDemoted(sender) and live.roster.members[name] ~= nil
end

--- False if a change received from another client is dated in the future.
function Group.IsTimeValid(at)
	return at <= GetServerTime() + MAX_CLOCK_AHEAD
end

--- Makes the changes that another member asked for, if this character lets them.
local function OnProposal(sender, message)
	local me = live.roster.me
	if message.name ~= me or not ns.isShaman or not ns.Trust.Accepts(sender.name) then
		return
	end
	local changed = false
	for element, choice in pairs(message.choices) do
		local previousKey = Group.MyFollowedAssignment(element)
		if not ns.Loadout.IsLocked(element) and StoreEdit(live, me, element, choice, sender.name) then
			NoteMyChange(element, previousKey)
			changed = true
		end
	end
	SendRow(me) -- even if nothing has changed, because the sender's copy may be out of date
	if changed then
		ns.Apply.Request()
		NotifySoon()
	end
end

--- Removes the proposed changes that a shaman's row now has, and those to slots they have locked.
local function CheckProposal(name)
	local choices = proposals[name]
	if not choices then
		return
	end
	for element, choice in pairs(choices) do
		if live.plan:Choice(name, element) == choice or live.plan:IsLocked(name, element) then
			choices[element] = nil
		end
	end
	if not next(choices) then
		proposals[name] = nil
	end
end

local function OnRow(sender, message)
	if not MaySend(sender, message.name) then
		return
	end

	local mine = message.name == live.roster.me
	local changed, senderIsBehind = false, false
	for element, cell in pairs(message.cells) do
		if Group.IsTimeValid(cell.at) then
			local previous = live.plan:Cell(message.name, element)
			local previousKey = mine and Group.MyFollowedAssignment(element)
			if agreed.rows[message.name] then
				agreed:Merge(message.name, element, cell)
			end
			if live.plan:Merge(message.name, element, cell) then
				changed = true
				if mine then
					KeepReplaced(element, previous)
					NoteMyChange(element, previousKey)
				end
			elseif Assignments.IsNewer(live.plan:Cell(message.name, element), cell) then
				senderIsBehind = true
			end
		end
	end

	CheckProposal(message.name)
	if senderIsBehind then
		ScheduleShare(message.name, Between(1, 3))
	else
		-- The sender has just shared everything known about this shaman, so our own share isn't
		-- needed.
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
	if prefix ~= Transport.PREFIX or not CHANNELS[channel] or issecretvalue(text) or issecretvalue(senderName) then
		return
	end
	local sender = Roster.Resolve(live.roster, senderName)
	local message = sender and sender.name ~= live.roster.me and Codec.Decode(text)
	if not message then
		return
	end

	if message.version and ns.Version.Saw(message.version) then
		NotifySoon()
	end
	if message.kind == "incompatible" then
		if sender.isShaman and live.versions[sender.name] ~= Group.INCOMPATIBLE then
			live.versions[sender.name] = Group.INCOMPATIBLE
			NotifySoon()
		end
	elseif message.kind == "row" then
		OnRow(sender, message)
	elseif message.kind == "proposal" then
		OnProposal(sender, message)
	elseif message.kind == "hello" then
		live.known[sender.name] = message.known
		live.notFollowing[sender.name] = not message.follows or message.refused
		live.versions[sender.name] = message.version
		live.openTo[sender.name] = message.openTo
		live.plan:SetLocks(sender.name, message.locked)
		CheckProposal(sender.name)
		message.openTo.players, message.openTo.guilds = {}, {} -- sent separately, after the hello
		NotifySoon()
	elseif message.kind == "trusted" then
		local openTo = live.openTo[sender.name]
		for _, name in ipairs(openTo and message.names or {}) do
			openTo[message.list][ns.Trust.Key(name)] = true
		end
		NotifySoon()
	elseif message.kind == "whispered" then
		if Roster.IsLeading(live.roster, sender.name) then
			ns.Whispers.OnSent(message.names)
			NotifySoon()
		end
	elseif message.kind == "covers" then
		local isAllowed = Roster.IsLeading(live.roster, sender.name) or WasJustDemoted(sender)
		if isAllowed and ns.Covers.OnReceived(message) then
			NotifySoon()
		end
	elseif message.kind == "request" then
		-- Every client receives the answer, so one request is enough. The exception is a request
		-- from someone who can send rows: they don't answer it themselves, and may have a change
		-- that this client has missed.
		if not sender.isShaman and not Roster.IsLeading(live.roster, sender.name) then
			pendingRequest = nil
		end
		ShareAll()
		if ns.isShaman then
			SendHelloSoon(0.5, 4)
		end
	end
end

-------------------------------------------------------------------------------
-- Joining, leaving and roster changes
-------------------------------------------------------------------------------

--- Sends a new hello and updates the macros if the contents of the hello have changed. That
-- happens when a totem is learned, or when a change to the options or the group affects whose
-- assignments are followed. The two-second delay is there because the events that call this fire
-- several times in a row.
function Group.CheckHello()
	if helloCheckScheduled then
		return
	end
	helloCheckScheduled = true
	C_Timer.After(2, function()
		helloCheckScheduled = false
		if
			listening
			and sentHello
			and table.concat(MyHello(MyKnownTotems()), "\n") ~= table.concat(sentHello, "\n")
		then
			SendHello()
			ns.Apply.Request()
		end
	end)
end

--- Looks for members' guilds at intervals while the player is in a group and trusts a guild.
local function ScanGuilds()
	if scanningGuilds or not listening or not ns.isShaman or #ns.Trust.Listed("guilds") == 0 then
		return
	end
	scanningGuilds = true
	if ns.Trust.FindGuilds() then
		Group.CheckHello() -- also updates the macros if someone is now trusted
	end
	C_Timer.After(GUILD_SCAN_INTERVAL, function()
		scanningGuilds = false
		ScanGuilds()
	end)
end

--- The friends list and guild information can load after the player joins the group.
local FRIEND_EVENTS = { "FRIENDLIST_UPDATE", "BN_FRIEND_LIST_SIZE_CHANGED", "PLAYER_GUILD_UPDATE" }

local function OnFriendsChanged()
	ns.Trust.ForgetRelations()
	if ns.isShaman and ns.Trust.UsesFriends() then
		Group.CheckHello()
	end
	NotifySoon() -- the player may now be able to change more shamans' totems, or fewer
end

local OnRosterUpdate

--- GROUP_ROSTER_UPDATE isn't guaranteed to fire when a member disconnects or comes back.
local function OnConnectionChanged(_, unit)
	if unit:match("^raid%d") or unit:match("^party%d") then
		OnRosterUpdate()
	end
end

local function Join()
	listening = true
	preview = nil
	Events.On("CHAT_MSG_ADDON", OnMessage)
	Events.On("UNIT_CONNECTION", OnConnectionChanged)
	for _, event in ipairs(FRIEND_EVENTS) do
		Events.On(event, OnFriendsChanged)
	end
	RequestPlan()
	C_Timer.After(ROSTER_LAG, function()
		for name in pairs(agreed.rows) do
			SendRow(name) -- edits that were still queued when the interface was reloaded
		end
		ns.Covers.SendUnsent()
		-- After a disconnect, this may be the only client that still has a mark and may share it.
		ns.Covers.ShareAll(MyTurn())
	end)
	if ns.isShaman then
		Events.On("SPELLS_CHANGED", Group.CheckHello)
		ScanGuilds()
		C_Timer.After(Between(2, 4), function()
			SendHello()
			ns.Apply.Request() -- a plan saved before a reload may already have assignments for this character
		end)
	end
end

--- Discards everything saved about the group.
local function ForgetPlan()
	live.plan:Clear()
	agreed:Clear()
	ns.Settings.character.group.replaced = {}
	ns.Settings.character.group.saves = {}
	live.steps, live.undone = nil, nil
	ns.Trust.Forget()
	ns.Covers.Forget()
	ns.Whispers.Forget()
end

local function Leave()
	listening = false
	Events.Off("CHAT_MSG_ADDON", OnMessage)
	Events.Off("UNIT_CONNECTION", OnConnectionChanged)
	Events.Off("SPELLS_CHANGED", Group.CheckHello)
	for _, event in ipairs(FRIEND_EVENTS) do
		Events.Off(event, OnFriendsChanged)
	end
	Transport.Clear()
	ForgetPlan()
	live.known, live.notFollowing, live.versions, live.openTo = {}, {}, {}, {}
	firstSeen, pendingShares, demotedAt, proposals, unanswered = {}, {}, {}, {}, nil
	pendingRequest, rankSignature, sentHello = nil, nil, nil
	if ns.isShaman then
		ns.Apply.Request() -- macros go back to this character's own preferences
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

--- Redraws the board once new shamans, and those who have reconnected, have had time to send a
-- hello. Those who haven't are then shown as not having the addon. `before` is the previous
-- roster.
local function TrackShamans(before)
	local present, isNew = {}, false
	for _, shaman in ipairs(live.roster.shamans) do
		present[shaman.name] = true
		if not firstSeen[shaman.name] then
			firstSeen[shaman.name] = GetTime()
			isNew = true
			-- An edit for a new member can arrive before the roster update that adds them.
			ScheduleShare(shaman.name, ROSTER_LAG + MyTurn(), ROSTER_LAG)
		end
		local previous = before.members[shaman.name]
		if previous and shaman.online and not previous.online then
			firstSeen[shaman.name] = GetTime()
			isNew = true
		end
	end
	for name in pairs(firstSeen) do
		if not present[name] then
			firstSeen[name], live.known[name] = nil, nil
			live.notFollowing[name], live.versions[name], live.openTo[name] = nil, nil, nil
			live.plan:SetLocks(name, nil)
			ns.Whispers.Forget(name)
			proposals[name] = nil
			if unanswered == name then
				unanswered = nil
			end
		end
	end
	if isNew then
		C_Timer.After(ADDON_REPLY_TIME + 0.5, Group.NotifyChanged)
	end
end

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
	UpdateMyLocks()
	ns.Trust.ForgetRelations()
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
		TrackShamans(before)
		local signature = RankSignature()
		if rankSignature and signature ~= rankSignature then
			ShareAll(ROSTER_LAG)
		end
		if
			ns.isShaman
			and (
				signature ~= rankSignature
				or live.roster.inRaid ~= before.inRaid
				or live.roster.isQueued ~= before.isQueued
			)
		then
			Group.CheckHello()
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
		RefreshRoster() -- immediately, in case the player joins another group in the same moment
	elseif not refreshScheduled then
		refreshScheduled = true
		C_Timer.After(0, RefreshRoster)
	end
end

--- Removes assignments of totems that no longer exist in the addon.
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

--- Restores the saved plan. `reloading` is true after /reload. After a login the plan is kept
-- only if the logout was recent, because the player may be in a different group by now.
local function OnEnteringWorld(_, _, reloading)
	Events.Off("PLAYER_ENTERING_WORLD", OnEnteringWorld)

	local saved = ns.Settings.character.group
	if not reloading and GetServerTime() - saved.savedAt > KEEP_AFTER_LOGOUT then
		saved.rows, saved.agreed, saved.replaced, saved.editors, saved.guilds = {}, {}, {}, {}, {}
		saved.saves, saved.told, saved.covers, saved.agreedCovers = {}, {}, {}, {}
	end
	live.plan = Assignments.New(DropUnknownTotems(saved.rows))
	agreed = Assignments.New(DropUnknownTotems(saved.agreed))
	ns.Covers.Restore(saved)
	RefreshRoster()

	-- The group may not be available right after login, so the saved plan is kept for a while
	-- first.
	C_Timer.After(10, function()
		if not listening then
			ForgetPlan()
		end
	end)
end

--- Applies a change to the settings that Core/Trust.lua uses.
local function OnTrustChanged()
	if ns.isShaman then
		ScanGuilds()
		ns.Apply.Request()
		Group.CheckHello()
	end
	Group.NotifyChanged()
end

--- Call once, when the addon loads.
function Group.Start()
	C_ChatInfo.RegisterAddonMessagePrefix(Transport.PREFIX)
	Events.On("PLAYER_ENTERING_WORLD", OnEnteringWorld)
	Events.On("GROUP_ROSTER_UPDATE", OnRosterUpdate)
	Events.On("PLAYER_ROLES_ASSIGNED", OnRosterUpdate)
	for _, option in ipairs({ "ignoreQueued", "followInRaid", "followInGroup" }) do
		ns.Options.OnChange(option, OnTrustChanged)
	end
	ns.Trust.OnChange(OnTrustChanged)
	Events.On("PLAYER_LOGOUT", function()
		ns.Settings.character.group.savedAt = GetServerTime()
	end)
end

-------------------------------------------------------------------------------
-- Functions for the Moot Board
-------------------------------------------------------------------------------

--- Returns the data to show, for the real group or the example raid: { roster, plan, covers, known,
-- notFollowing, versions, openTo }.
function Group.Shown()
	return preview or live
end

--- Returns the data of the real group, even while the example raid is shown.
function Group.Live()
	return live
end

function Group.IsPreview()
	return preview ~= nil
end

function Group.SetPreview(group)
	preview = group
	Group.NotifyChanged()
end

--- True if the player may change this shaman's totems.
function Group.CanEdit(name)
	local group = Group.Shown()
	return Roster.CanEdit(group.roster, group.roster.me, name) or group == live and CanPropose(name)
end

--- True if a shaman has locked this slot. Nobody else can change it.
function Group.IsLocked(name, element)
	return Group.Shown().plan:IsLocked(name, element)
end

--- True if the player may change this slot by clicking it. In a locked slot of their own, that changes
-- their totem preference.
function Group.CanEditSlot(name, element)
	if Group.IsLocked(name, element) then
		return not preview and name == live.roster.me
	end
	return Group.CanEdit(name)
end

--- True if a function that assigns totems, such as Auto Fill, may change this slot. They all leave locked
-- slots alone, including the player's own.
function Group.CanAssign(name, element)
	return Group.CanEdit(name) and not Group.IsLocked(name, element)
end

--- Updates everything that depends on the player's locked slots, and shares them.
local function OnMyLocksChanged()
	UpdateMyLocks()
	SendHelloSoon(0.3, 0.6) -- several changes in a row are sent as one
	ns.Apply.Request()
	Group.NotifyChanged()
end

--- Sets the player's preferred totem for an element, or nil for no preference. If the element is locked,
-- the totem on the board changes too.
function Group.SetMyPick(element, key)
	ns.Loadout.SetPick(element, key)
	if ns.Loadout.IsLocked(element) then
		OnMyLocksChanged()
	else
		ns.Apply.Request()
	end
end

--- Locks or unlocks one of the player's elements.
function Group.SetMyLock(element, isLocked)
	ns.Loadout.SetLocked(element, isLocked)
	OnMyLocksChanged()
end

--- Applies one edit, or adds it to the shaman's proposal if the player has no rank. Nothing is
-- sent yet. Returns false if the slot is locked, if the player may not make the edit or if it changes
-- nothing.
local function EditCell(name, element, key)
	local group = Group.Shown()
	if Group.IsLocked(name, element) then
		return false
	elseif Roster.CanEdit(group.roster, group.roster.me, name) then
		return StoreEdit(group, name, element, key, group.roster.me)
	elseif group ~= live or not CanPropose(name) then
		return false
	end
	local choice = key or Assignments.CLEARED
	local proposed = proposals[name] or {}
	if
		proposed[element] == choice
		or not proposed[element]
			and live.plan:Choice(name, element) == choice
			and not TakesOver(live, name, element, live.roster.me)
	then
		return false
	end
	proposed[element] = choice
	proposals[name] = proposed
	return true
end

--- Applies several edits, given as an array of { name, element, key }. `key` is a totem key,
-- Assignments.OWN_CHOICE, or nil to reset the slot. Each shaman's row is sent once and the
-- window is redrawn once. Returns false if nothing changed.
--
-- `label` names the change on the Undo button. Without it, the change can't be undone.
function Group.EditAll(edits, label)
	local changed, isChanged = {}, {} -- the names in order, and the same names as a set
	local group, step = Group.Shown(), { label = label }
	for _, edit in ipairs(edits) do
		local from = group.plan:Choice(edit.name, edit.element)
		if EditCell(edit.name, edit.element, edit.key) then
			step[#step + 1] = {
				name = edit.name,
				element = edit.element,
				from = from,
				to = edit.key or Assignments.CLEARED,
			}
			if not isChanged[edit.name] then
				isChanged[edit.name] = true
				changed[#changed + 1] = edit.name
			end
		end
	end
	if #changed == 0 then
		return false
	end
	if label then
		ns.History.Add(group, step)
	end

	if not Group.IsPreview() then
		for _, name in ipairs(changed) do
			if CanIEdit(name) then
				SendRow(name)
			else
				SendProposal(name)
			end
		end
		if isChanged[live.roster.me] and ns.isShaman then
			ns.Apply.Request()
		end
	end
	Group.NotifyChanged()
	return true
end

--- Applies a single edit. See EditAll. In a locked slot of the player's own, it changes their preference
-- instead and can't be undone from the board.
function Group.Edit(name, element, key)
	if Group.IsLocked(name, element) then
		if not Group.CanEditSlot(name, element) then
			return false
		end
		Group.SetMyPick(element, Totems.byKey[key] and key or nil)
		return true
	end
	local label = ns.L.TIP_CELL:format(Roster.ShortName(Group.Shown().roster, name), ns.L[element])
	return Group.EditAll({ { name = name, element = element, key = key } }, label)
end

--- Returns the name of a shaman who didn't make the change the player last asked for, or nil.
-- Their client may be offline, or not have the player on its friends list.
function Group.Unanswered()
	return unanswered
end

--- True if a shaman has had time to send a hello and hasn't.
function Group.LacksAddon(name)
	local group = Group.Shown()
	if group == preview then
		return group.known[name] == nil
	end
	return group.known[name] == nil
		and group.versions[name] == nil
		and name ~= group.roster.me
		and firstSeen[name] ~= nil
		and GetTime() - firstSeen[name] >= ADDON_REPLY_TIME
end

--- True if this shaman's macros don't use assignments made by `editor`. The second value is the
-- reason; see Trust.Follows. If `editor` is left out, it stands for the player. In the player's
-- own row, it then stands for everyone else. `group` is the one shown unless it is given.
function Group.IgnoresAssignments(name, editor, group)
	group = group or Group.Shown()
	local me = group.roster.me
	if editor == name then
		return false
	elseif name == me and group == preview then
		return ns.Trust.IsPaused() or not ns.Trust.FollowsSomeone("followInRaid"),
			ns.Trust.IsPaused() and "paused" or "off"
	elseif name == me and editor then
		local follows, reason = ns.Trust.Follows(editor)
		return not follows, reason
	elseif name == me then
		local reason = ns.Trust.IgnoresEveryone()
		return reason ~= nil, reason
	end
	local ignored = group.notFollowing[name]
	if type(ignored) == "table" then
		return ignored[editor or me] or false, "refused"
	end
	return ignored or false, "off"
end

--- Returns Group.INCOMPATIBLE if this shaman's version can't exchange messages with this one, or
-- their version number if it is older than this one. Otherwise returns nil.
function Group.OtherVersion(name)
	local version = Group.Shown().versions[name]
	if version == Group.INCOMPATIBLE or version and ns.Version.IsNewer(ns.Version.MINE, version) then
		return version
	end
	return nil
end

--- Returns the most recent change to a current member of the group: shaman, element, cell.
function Group.LatestChange()
	local group = Group.Shown()
	local latestName, latestElement, latest
	for _, shaman in ipairs(group.roster.shamans) do
		for element, cell in pairs(group.plan.rows[shaman.name] or {}) do
			if Assignments.IsNewer(cell, latest) and not group.plan:IsLocked(shaman.name, element) then
				latestName, latestElement, latest = shaman.name, element, cell
			end
		end
	end
	return latestName, latestElement, latest
end
