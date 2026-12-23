local ADDON_NAME, ns = ...

--- Compares version numbers such as 1.0.0 and 1.0.0-rc1.

local Version = {}
ns.Version = Version

-- Later stages have higher numbers. A version without a stage is a full release.
local STAGE = { alpha = 1, beta = 2, rc = 3, [""] = 4 }

--- Sent by copies exported from the repository, which have a date and not a version number. They
-- are never reported as older or newer.
Version.DEVELOPMENT = "dev"

local newest -- the highest version seen in a group, if it is newer than this one

local function Parse(text)
	local major, minor, patch, stage, number = text:match("^(%d+)%.(%d+)%.(%d+)%-?(%a*)(%d*)$")
	if not major or not STAGE[stage] or #text > 20 then
		return nil
	end
	return { tonumber(major), tonumber(minor), tonumber(patch), STAGE[stage], tonumber(number) or 0 }
end

--- Returns the version without the "v" of its git tag, or Version.DEVELOPMENT if it isn't a
-- version number.
function Version.Clean(text)
	text = (text or ""):gsub("^v", "")
	return Parse(text) and text or Version.DEVELOPMENT
end

Version.MINE = Version.Clean(C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version"))

--- True if version `a` is newer than `b`. False if they can't be compared.
function Version.IsNewer(a, b)
	local first, second = Parse(a), Parse(b)
	if not first or not second then
		return false
	end
	for index = 1, #first do
		if first[index] ~= second[index] then
			return first[index] > second[index]
		end
	end
	return false
end

--- Records the version of another player. Returns true if it is the newest one so far.
function Version.Saw(version)
	if Version.IsNewer(version, newest or Version.MINE) then
		newest = version
		return true
	end
	return false
end

--- Returns the newest version seen in a group, or nil if none was newer than this one.
function Version.Newest()
	return newest
end
