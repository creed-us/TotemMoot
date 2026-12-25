--- A simulated raid with several complete copies of the addon, each with its own globals.
--
-- Messages and roster updates are delayed and arrive in an order that is random but repeatable.
-- As in the game, sending too fast or during a restriction is refused.

local M = {}
M.__index = M

local function Copy(value)
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, item in pairs(value) do
		copy[key] = Copy(item)
	end
	return copy
end

--- `members` is an array of { first, surname, class, rank, group, version, addon = false }.
function M.New(members, seed)
	math.randomseed(seed or 1)
	local raid = setmetatable({
		clock = 1000000,
		events = {},
		order = 0,
		members = {},
		players = {},
		saved = {},
		sent = 0,
	}, M)
	for _, member in ipairs(members) do
		raid:Join(member)
	end
	return raid
end

function M:After(delay, action)
	self.order = self.order + 1
	table.insert(self.events, { at = self.clock + delay, order = self.order, action = action })
end

--- Runs everything that is due within the next `seconds`.
function M:Run(seconds)
	local finish = self.clock + seconds
	while true do
		local nextIndex
		for index, event in ipairs(self.events) do
			local best = self.events[nextIndex]
			if
				event.at <= finish
				and (not best or event.at < best.at or event.at == best.at and event.order < best.order)
			then
				nextIndex = index
			end
		end
		if not nextIndex then
			break
		end
		local event = table.remove(self.events, nextIndex)
		self:SetClock(math.max(self.clock, event.at))
		event.action()
	end
	self:SetClock(finish)
end

function M:SetClock(now)
	self.clock = now
	for _, player in pairs(self.players) do
		player.client.now = now
	end
end

--- Updates one client's view of the group.
local function UpdateRoster(self, player)
	local c = player.client
	c.group = Copy(self.members)
	c.inGroup, c.inRaid = false, false
	for _, member in ipairs(c.group) do
		if member.first == player.first then
			c.me = member
			c.inGroup, c.inRaid = true, true
		end
	end
	if not c.inGroup then
		c.group = {}
	end
end

--- Updates one client's view of the group immediately, before the others.
function M:TellRoster(first)
	UpdateRoster(self, self.players[first])
	self.players[first].client:Fire("GROUP_ROSTER_UPDATE")
end

function M:RosterChanged()
	for first, player in pairs(self.players) do
		self:After(math.random() * 0.4, function()
			if self.players[first] == player then
				UpdateRoster(self, player)
				player.client:Fire("GROUP_ROSTER_UPDATE")
			end
		end)
	end
end

--- `isReload` is true for /reload and false for a login.
local function Connect(self, member, savedVariables, isReload)
	local env = setmetatable({}, { __index = _G })
	env._G = env
	local modules = {}
	env.require = function(name)
		if not modules[name] then
			modules[name] = setfenv(assert(loadfile("tests/support/" .. name .. ".lua")), env)()
		end
		return modules[name]
	end

	local player = { first = member.first, env = env, tokens = 10, tokensAt = self.clock }
	player.client, player.ns = env.require("shaman").Start(function(c)
		player.client = c
		self.players[member.first] = player
		c.class, c.version = member.class, member.version
		c.now = self.clock
		c.reloading = isReload or false
		-- Not nil, because `env` would then return the saved data of an earlier test.
		env.TotemMootDB, env.TotemMootCharDB = false, savedVariables or false
		UpdateRoster(self, player)

		env.C_Timer.After = function(delay, action)
			self:After(delay, function()
				if self.players[member.first] == player then
					action()
				end
			end)
		end
		env.C_ChatInfo.SendAddonMessage = function(prefix, text, channel)
			assert(#text <= 255)
			if c.locked then
				return 11
			end
			player.tokens = math.min(10, player.tokens + self.clock - player.tokensAt)
			player.tokensAt = self.clock
			if player.tokens < 1 then
				return 3
			end
			player.tokens = player.tokens - 1
			self.sent = self.sent + 1
			local sender = member.first .. (math.random() < 0.5 and " " or "-") .. member.surname
			for first, other in pairs(self.players) do
				self:After(0.05 + math.random() * 0.5, function()
					if self.players[first] == other then
						other.client:Fire("CHAT_MSG_ADDON", prefix, text, channel, sender)
					end
				end)
			end
			return 0
		end
	end)
	return player
end

function M:Join(member)
	member.class = member.class or "SHAMAN"
	member.rank, member.group = member.rank or 0, member.group or 1
	table.insert(self.members, member)
	if member.addon ~= false then
		Connect(self, member)
	end
	self:RosterChanged()
end

function M:Leave(first)
	for index, member in ipairs(self.members) do
		if member.first == first then
			table.remove(self.members, index)
			break
		end
	end
	self:RosterChanged()
end

function M:Reload(first)
	local player = self.players[first]
	player.client:Fire("PLAYER_LOGOUT")
	Connect(self, self:Member(first), Copy(player.env.TotemMootCharDB), true)
end

--- Tells every client that a member's connection changed. Only UNIT_CONNECTION fires, because the
-- game doesn't promise a GROUP_ROSTER_UPDATE.
local function ConnectionChanged(self, first)
	for index, member in ipairs(self.members) do
		if member.first == first then
			for _, player in pairs(self.players) do
				UpdateRoster(self, player)
				player.client:Fire("UNIT_CONNECTION", "raid" .. index, member.online ~= false)
			end
		end
	end
end

--- Disconnects a player, who stays in the raid.
function M:Disconnect(first)
	local player = self.players[first]
	player.client:Fire("PLAYER_LOGOUT")
	self.saved[first] = Copy(player.env.TotemMootCharDB)
	self.players[first] = nil
	self:Member(first).online = false
	ConnectionChanged(self, first)
end

--- Logs a disconnected player back in.
function M:Reconnect(first)
	self:Member(first).online = true
	Connect(self, self:Member(first), self.saved[first], false)
	ConnectionChanged(self, first)
end

function M:Member(first)
	for _, member in ipairs(self.members) do
		if member.first == first then
			return member
		end
	end
end

function M:SetRank(first, rank)
	self:Member(first).rank = rank
	self:RosterChanged()
end

function M:SetLocked(first, locked)
	local c = self.players[first].client
	c.locked = locked
	c:Fire("ADDON_RESTRICTION_STATE_CHANGED", 5, locked and 2 or 0)
end

function M:Edit(editor, shaman, element, key)
	local member = self:Member(shaman)
	return self.players[editor].ns.Group.Edit(shaman .. " " .. member.surname, element, key)
end

--- Returns the plan and the locked slots as one client has them, as text.
function M:View(first, isIncluded)
	local lines = {}
	local group = self.players[first].ns.Group.Shown()
	for _, shaman in ipairs(group.roster.shamans) do
		local included = not isIncluded or isIncluded(shaman.name)
		for _, element in ipairs(included and { "earth", "fire", "water", "air" } or {}) do
			local cell = group.plan:Cell(shaman.name, element)
			if cell then
				lines[#lines + 1] = table.concat({ shaman.name, element, cell.totem, cell.by, cell.at }, " ")
			end
			if group.plan:IsLocked(shaman.name, element) then
				lines[#lines + 1] =
					table.concat({ shaman.name, element, "locked", group.plan:Choice(shaman.name, element) }, " ")
			end
		end
	end
	return table.concat(lines, "\n")
end

--- Returns the marks from Sync/Covers.lua as one client has them, as text.
function M:Covers(first)
	local lines = {}
	for id, marks in pairs(self.players[first].ns.Group.Live().covers.rows) do
		for key, cell in pairs(marks) do
			lines[#lines + 1] = table.concat({ id, key, cell.totem, cell.by, cell.at }, " ")
		end
	end
	table.sort(lines)
	return table.concat(lines, "\n")
end

return M
