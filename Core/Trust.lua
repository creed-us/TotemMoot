local _, ns = ...

--- Decides whose assignments this character's macros and Call use, and who may change them
-- without being the leader or an assistant.
--
-- The player ticks the editors they follow: the leader, assistants, guild members, friends and
-- the players and guilds on their trusted list. An editor who is any one of those is followed. All
-- but the first two can also change this character's totems without a rank. Assignments can be
-- paused, and can be ignored in battlegrounds. The Moot Board shows every assignment regardless.

local Trust = {}
ns.Trust = Trust

local Options, Roster = ns.Options, ns.Roster

local relations = {} -- [member] = { guild, friends }, kept until Trust.ForgetRelations is called
local hasNewGuild = false -- true if a member's guild has been learned since the last Trust.FindGuilds
local onChanged

local function Live()
	return ns.Group.Live().roster
end

--- The option that applies to the current group.
local function CurrentOption()
	return Live().inRaid and "followInRaid" or "followInGroup"
end

local function LookUp(unit)
	local found = { guild = UnitIsInMyGuild(unit) or false, friends = false }
	local guid = UnitGUID(unit)
	if issecretvalue(guid) or not guid then
		return found, false
	end
	local account = C_BattleNet.GetAccountInfoByGUID(guid)
	found.friends = C_FriendList.IsFriend(guid) or account ~= nil and account.isFriend or false
	return found, true
end

--- Returns whether a member of the group is a guild member and a friend: { guild, friends }.
local function Relations(name)
	if relations[name] then
		return relations[name]
	end
	local member = Live().members[name]
	-- Unit tokens are given to other players when the group changes.
	if not member or Roster.UnitFullName(member.unit) ~= name then
		return {}
	end
	local found, isComplete = LookUp(member.unit)
	if isComplete then
		relations[name] = found
	end
	return found
end

-------------------------------------------------------------------------------
-- The trusted list
-------------------------------------------------------------------------------

--- Names are compared in lowercase, because players type them.
function Trust.Key(name)
	return name:lower()
end

--- True if a name is on the trusted list. `list` is "players" or "guilds".
function Trust.IsListed(list, name)
	return ns.Settings.account.trusted[list][Trust.Key(name)] ~= nil
end

--- Adds a name to the trusted list or removes it.
function Trust.SetListed(list, name, isListed)
	ns.Settings.account.trusted[list][Trust.Key(name)] = isListed and name or nil
	onChanged()
end

--- Returns the names on the trusted list, in order.
function Trust.Listed(list)
	local names = {}
	for _, name in pairs(ns.Settings.account.trusted[list]) do
		names[#names + 1] = name
	end
	table.sort(names)
	return names
end

local function HasGuilds()
	return next(ns.Settings.account.trusted.guilds) ~= nil
end

--- Returns the name of a member's guild, or nil if it isn't known. The game only tells the guild of
-- players who are nearby, so the last answer is kept until the player leaves the group.
function Trust.GuildOf(name)
	local guilds = ns.Settings.character.group.guilds
	local member = Live().members[name]
	if member and Roster.UnitFullName(member.unit) == name then
		local guild = GetGuildInfo(member.unit)
		if not issecretvalue(guild) and guild and guild ~= guilds[name] then
			guilds[name] = guild
			hasNewGuild = true
		end
	end
	return guilds[name]
end

--- Looks for members whose guild isn't known yet. Returns true if any guild has been learned since
-- the last call. Does nothing unless there is a trusted guild.
function Trust.FindGuilds()
	if HasGuilds() then
		local guilds = ns.Settings.character.group.guilds
		for name in pairs(Live().members) do
			if not guilds[name] then
				Trust.GuildOf(name)
			end
		end
	end
	local isNew = hasNewGuild
	hasNewGuild = false
	return isNew
end

local function IsTrusted(name)
	if Trust.IsListed("players", name) then
		return true
	end
	local guild = HasGuilds() and Trust.GuildOf(name)
	return guild and Trust.IsListed("guilds", guild) or false
end

-------------------------------------------------------------------------------
-- Pausing
-------------------------------------------------------------------------------

function Trust.IsPaused()
	return ns.Options.Get("paused")
end

--- Pauses assignments or resumes them. While they are paused, the player's own totems are used.
function Trust.SetPaused(isPaused)
	ns.Options.Set("paused", isPaused)
end
ns.Options.OnChange("paused", function()
	onChanged()
end)

--- Calls `listener()` when the trusted list changes and when assignments are paused or resumed.
function Trust.OnChange(listener)
	onChanged = listener
end

-------------------------------------------------------------------------------
-- Rules
-------------------------------------------------------------------------------

--- True if a member of the group is a guild member or friend and `kinds` includes that:
-- { guild, friends }.
function Trust.IsRelated(name, kinds)
	if not kinds.guild and not kinds.friends then
		return false
	end
	local found = Relations(name)
	return kinds.guild and found.guild or kinds.friends and found.friends or false
end

--- Call when the group, the guild or a friends list changes.
function Trust.ForgetRelations()
	relations = {}
end

--- True if the assignments used depend on the guild or a friends list.
function Trust.UsesFriends()
	local option = CurrentOption()
	return Options.IsTicked(option, "guild") or Options.IsTicked(option, "friends")
end

--- True if a checklist has an entry that someone can match. The trusted list may be empty.
function Trust.FollowsSomeone(option)
	for _, value in ipairs(Options.CHECKLISTS[option]) do
		if
			Options.IsTicked(option, value)
			and (value ~= "trusted" or HasGuilds() or next(ns.Settings.account.trusted.players))
		then
			return true
		end
	end
	return false
end

--- Returns the reason why only the player's own assignments are used, or nil if others' are too:
--
--   paused  the player has paused assignments
--   off     nobody is ticked for this kind of group
--   queued  the player is in a battleground and ignores assignments there
function Trust.IgnoresEveryone()
	if Trust.IsPaused() then
		return "paused"
	elseif not Trust.FollowsSomeone(CurrentOption()) then
		return "off"
	elseif Options.Get("ignoreQueued") and Live().isQueued then
		return "queued"
	end
	return nil
end

--- Returns who may change this character's totems without a rank: { guild, friends, players, guilds }.
-- The first two are true or false. The others are arrays of names from the trusted list. `players` has
-- only those who are in the group.
function Trust.OpenTo()
	local openTo = { guild = false, friends = false, players = {}, guilds = {} }
	if Trust.IgnoresEveryone() then
		return openTo
	end
	local option = CurrentOption()
	openTo.guild, openTo.friends = Options.IsTicked(option, "guild"), Options.IsTicked(option, "friends")
	if Options.IsTicked(option, "trusted") then
		local roster = Live()
		for name in pairs(roster.members) do
			if name ~= roster.me and Trust.IsListed("players", name) then
				table.insert(openTo.players, name)
			end
		end
		table.sort(openTo.players)
		openTo.guilds = Trust.Listed("guilds")
	end
	return openTo
end

--- True if a member may change this character's totems without a rank. This is the check that
-- counts, and it doesn't rely on anything the member's client says.
function Trust.Accepts(name)
	if Trust.IgnoresEveryone() then
		return false
	end
	local option = CurrentOption()
	return Options.IsTicked(option, "trusted") and IsTrusted(name)
		or Trust.IsRelated(name, {
			guild = Options.IsTicked(option, "guild"),
			friends = Options.IsTicked(option, "friends"),
		})
end

--- True if a shaman's client says that the player may change the shaman's totems. `openTo` is what it
-- said: { guild, friends, players, guilds }, the last two as sets of keys.
function Trust.IsOpenToMe(shaman, openTo)
	if openTo.players[Trust.Key(Live().me)] then
		return true
	end
	local guild = next(openTo.guilds) and GetGuildInfo("player")
	return guild and openTo.guilds[Trust.Key(guild)] or Trust.IsRelated(shaman, openTo)
end

--- Returns what is known about an editor: { leader, assistants, guild, friends }, each true or
-- nil. This is kept until the player leaves the group, so that the assignments of a leader who
-- passes on the lead or leaves stay in use.
local function Describe(editor)
	local editors = ns.Settings.character.group.editors
	local facts = editors[editor] or {}
	local member = Live().members[editor]
	if not member then
		return facts
	end
	editors[editor] = facts
	local found = Relations(editor)
	facts.leader = facts.leader or member.rank == Roster.LEADER or nil
	facts.assistants = facts.assistants or member.rank == Roster.ASSISTANT or nil
	facts.guild = facts.guild or found.guild or nil
	facts.friends = facts.friends or found.friends or nil
	return facts
end

--- Returns true if assignments made by `editor` are used. Otherwise returns false and the
-- reason: one of those listed at Trust.IgnoresEveryone, or "refused" if this editor isn't one of
-- those the player follows.
function Trust.Follows(editor)
	if editor == Live().me then
		return true
	end
	local reason = Trust.IgnoresEveryone()
	if reason then
		return false, reason
	end
	local option = CurrentOption()
	local facts = Describe(editor)
	for _, value in ipairs(Options.CHECKLISTS[option]) do
		if Options.IsTicked(option, value) and (facts[value] or value == "trusted" and IsTrusted(editor)) then
			return true
		end
	end
	return false, "refused"
end

--- Returns the names of the editors whose assignments aren't used, in order: the leader,
-- assistants, and anyone who has assigned one of this character's totems.
function Trust.Refused()
	local names, isListed = {}, {}
	local group = ns.Group.Live()
	local roster = group.roster
	local function Check(name)
		if not isListed[name] and not Trust.Follows(name) then
			isListed[name] = true
			names[#names + 1] = name
		end
	end
	for name in pairs(roster.members) do
		if Roster.IsLeading(roster, name) then
			Check(name)
		end
	end
	for _, cell in pairs(group.plan.rows[roster.me] or {}) do
		Check(cell.by)
	end
	table.sort(names)
	return names
end

--- Call when the player leaves the group.
function Trust.Forget()
	local group = ns.Settings.character.group
	group.editors, group.guilds = {}, {}
	Trust.ForgetRelations()
end
