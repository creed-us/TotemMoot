local lu = require("luaunit")
local client = require("client")

local TOC = "TotemMoot.toc"

local function ReadAll(path)
	local file = assert(io.open(path, "rb"))
	local text = file:read("*a")
	file:close()
	return text
end

TestToc = {}

function TestToc:testEveryListedFileExists()
	local files = client.TocFiles(TOC)
	lu.assertTrue(#files > 0)
	for _, path in ipairs(files) do
		local file = io.open(path)
		lu.assertNotNil(file, path .. " is in the TOC but not on disk")
		file:close()
	end
end

--- A missing texture shows as a green square in the game, without an error.
function TestToc:testTheLogoExistsAndSuitsTheGame()
	local path = ReadAll(TOC):match("## IconTexture: ([^\r\n]+)")
	local ns = client.New():Load("TotemMoot", client.TocFiles(TOC))
	lu.assertEquals(path, ns.Widgets.LOGO)
	local data = ReadAll((path:gsub("^Interface\\AddOns\\TotemMoot\\", ""):gsub("\\", "/")))
	local width, height = data:byte(13) + data:byte(14) * 256, data:byte(15) + data:byte(16) * 256
	lu.assertEquals({ data:byte(3), data:byte(17) }, { 2, 32 }, "uncompressed, 32-bit")
	lu.assertEquals({ width, height }, { 128, 128 })
	lu.assertEquals(#data, 18 + width * height * 4)
end

function TestToc:testTargetsForeverOnly()
	local text = ReadAll(TOC)
	lu.assertStrContains(text, "## Interface: 16001")
	lu.assertStrContains(text, "## AllowLoadGameType: forever")
end

--- The packager fills this in from the git tag; a typed-in number would go stale.
function TestToc:testVersionComesFromThePackager()
	lu.assertStrContains(ReadAll(TOC), "## Version: @project-version@")
end

--- The client calls this global by name, so a rename would break the menu entry silently.
function TestToc:testCompartmentFunctionExists()
	local name = ReadAll(TOC):match("## AddonCompartmentFunc: (%S+)")
	client.New():Load("TotemMoot", client.TocFiles(TOC))
	lu.assertIsFunction(_G[name])
end
