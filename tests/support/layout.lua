--- Works out where the simulated client's frames are, from their anchors and sizes. Scale is ignored. All
-- functions return nil for a frame that has no position yet.

local Layout = {}

local SCREEN_WIDTH, SCREEN_HEIGHT = 1920, 1080

local known = setmetatable({}, { __mode = "k" }) -- [frame] = { left, bottom, width, height }

--- Call this when anything has moved or changed its size.
function Layout.Forget()
	if next(known) then
		known = setmetatable({}, { __mode = "k" })
	end
end

-- Where a point is within a frame, from the left and from the bottom.
local ACROSS = { TOPLEFT = 0, LEFT = 0, BOTTOMLEFT = 0, TOP = 0.5, CENTER = 0.5, BOTTOM = 0.5 }
local UP = { BOTTOMLEFT = 0, BOTTOM = 0, BOTTOMRIGHT = 0, LEFT = 0.5, CENTER = 0.5, RIGHT = 0.5 }

--- Sizes of the templates whose size the addon doesn't set.
Layout.TEMPLATE_SIZES = {
	SteppersDecrementButtonTemplate = { 26, 25 },
	SteppersIncrementButtonTemplate = { 26, 25 },
	UIPanelIconDropdownButtonTemplate = { 15, 16 },
	WowStyle1DropdownTemplate = { 100, 25 },
	PanelTabButtonTemplate = { 90, 32 },
}

--- Returns an anchor as { point, relativeTo, relativePoint, x, y } from the arguments of SetPoint.
function Layout.Anchor(point, relativeTo, relativePoint, x, y)
	if type(relativeTo) ~= "table" then
		return { point, nil, point, relativeTo or 0, relativePoint or 0 }
	elseif type(relativePoint) ~= "string" then
		return { point, relativeTo, point, relativePoint or 0, x or 0 }
	end
	return { point, relativeTo, relativePoint, x or 0, y or 0 }
end

--- Returns the start and size of a frame in one dimension. `points` has the positions of one or two of its
-- points, by their place within the frame.
local function Resolve(points, size)
	local first, last = 2, -1
	for place in pairs(points) do
		first, last = math.min(first, place), math.max(last, place)
	end
	if first < last then
		size = (points[last] - points[first]) / (last - first)
	end
	size = size or 0
	return points[first] - first * size, size
end

local function Find(frame)
	if frame == UIParent then
		return 0, 0, SCREEN_WIDTH, SCREEN_HEIGHT
	elseif frame.scrolledBy then
		local left, bottom, _, height = Layout.Rect(frame.scrolledBy)
		if left then
			local own = frame.height or 0
			return left, bottom + height - own + frame.scrolledBy:GetVerticalScroll(), frame.width or 0, own
		end
		return nil
	end
	local across, up = {}, {}
	for _, anchor in pairs(frame.anchors) do
		local point, relativeTo, relativePoint, x, y = unpack(anchor)
		local other = relativeTo or frame.parent
		local left, bottom, width, height
		if other then
			left, bottom, width, height = Layout.Rect(other)
		end
		if not left then
			return nil
		end
		across[ACROSS[point] or 1] = left + (ACROSS[relativePoint] or 1) * width + x
		up[UP[point] or 1] = bottom + (UP[relativePoint] or 1) * height + y
	end
	if not next(across) then
		return nil
	end
	local left, width = Resolve(across, frame.width or frame.text_ and frame:GetStringWidth())
	local bottom, height = Resolve(up, frame.height or frame.text_ and frame:GetStringHeight())
	return left, bottom, width, height
end

--- Returns the left and bottom edges, the width and the height of a frame.
function Layout.Rect(frame)
	known[frame] = known[frame] or { Find(frame) }
	return unpack(known[frame])
end

function Layout.Center(frame)
	local left, bottom, width, height = Layout.Rect(frame)
	if left then
		return left + width / 2, bottom + height / 2
	end
end

--- Adds the position functions of the game to a frame.
function Layout.AddTo(frame)
	frame.anchors = {}
	function frame:SetPoint(...)
		self.point = { ... }
		self.anchors[(...)] = Layout.Anchor(...)
		Layout.Forget()
	end
	function frame:SetAllPoints(other)
		self.anchors = { Layout.Anchor("TOPLEFT", other), Layout.Anchor("BOTTOMRIGHT", other) }
		Layout.Forget()
	end
	function frame:ClearAllPoints()
		self.anchors = {}
		Layout.Forget()
	end
	function frame:GetPoint()
		return unpack(self.point or {})
	end
	function frame:GetCenter()
		return Layout.Center(self)
	end
	function frame:GetLeft()
		return (Layout.Rect(self))
	end
	function frame:GetBottom()
		return (select(2, Layout.Rect(self)))
	end
	function frame:GetRight()
		local left, _, width = Layout.Rect(self)
		return left and left + width
	end
	function frame:GetTop()
		local left, bottom, _, height = Layout.Rect(self)
		return left and bottom + height
	end
	function frame:GetWidth()
		return select(3, Layout.Rect(self)) or self.width or 0
	end
	function frame:GetHeight()
		return self.height or select(4, Layout.Rect(self)) or 0
	end
	function frame:SetScrollChild(child)
		self.scrollChild, child.scrolledBy = child, self
		Layout.Forget()
	end
	function frame:GetVerticalScrollRange()
		return math.max(0, (self.scrollChild.height or 0) - self:GetHeight())
	end
end

return Layout
