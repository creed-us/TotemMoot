--- Several complete copies of the addon in one pretend raid, each with its own globals.
--
-- Messages and roster updates arrive late, in a random but repeatable order, and sending
-- too fast or during a lock is refused, as in the game.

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

--- `members` is an array of { first, surname, class, rank, group, addon = false }.
function M.New(members, seed)
	math.randomseed(seed or 1)
	local raid = setmetatable({ clock = 1000000, events = {}, order = 0, members = {}, players = {}, sent = 0 }, M)
	for _, member in ipairs(members) do
		raid:Join(member)
	end
	return raid
end

function M:After(delay, action)
	self.order = self.order + 1
	table.insert(self.events, { at = self.clock + delay, order = self.order, action = action })
end

--- Runs everything due in the next `seconds`.
function M:Run(seconds)
	local finish = self.clock + seconds
	while true do
		local nextIndex
		for index, event in ipairs(self.events) do
			local best = self.events[nextIndex]
			if event.at <= finish and (not best or event.at < best.at
				or event.at == best.at and event.order < best.order) then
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

--- Gives one client the group as it is now.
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

--- Tells one client about the group straight away, ahead of the others.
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

local function Connect(self, member, savedVariables)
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
		c.class = member.class
		c.now = self.clock
		c.reloading = savedVariables ~= nil
		env.TotemMootCharDB = savedVariables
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
	Connect(self, self:Member(first), Copy(player.env.TotemMootCharDB))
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

--- What one client believes about everyone in the group, as text.
function M:View(first)
	local lines = {}
	local group = self.players[first].ns.Group.Shown()
	for _, shaman in ipairs(group.roster.shamans) do
		for _, element in ipairs({ "earth", "fire", "water", "air" }) do
			local cell = group.plan:Cell(shaman.name, element)
			if cell then
				lines[#lines + 1] = table.concat({ shaman.name, element, cell.totem, cell.by, cell.at }, " ")
			end
		end
	end
	return table.concat(lines, "\n")
end

return M
