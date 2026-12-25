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

--- The game shows a missing texture as a green square and doesn't raise an error.
function TestToc:testTheLogoExistsAndSuitsTheGame()
	local ns = client.New():Load("TotemMoot", client.TocFiles(TOC))
	lu.assertEquals(ReadAll(TOC):match("## IconTexture: ([^\r\n]+)"), ns.Widgets.LOGO_SMALL)
	for path, size in pairs({ [ns.Widgets.LOGO] = 128, [ns.Widgets.LOGO_SMALL] = 64 }) do
		local data = ReadAll((path:gsub("^Interface\\AddOns\\TotemMoot\\", ""):gsub("\\", "/")))
		local width, height = data:byte(13) + data:byte(14) * 256, data:byte(15) + data:byte(16) * 256
		lu.assertEquals({ data:byte(3), data:byte(17) }, { 2, 32 }, "uncompressed, 32-bit")
		lu.assertEquals({ width, height }, { size, size })
		lu.assertEquals(#data, 18 + width * height * 4)
	end
end

function TestToc:testTargetsForeverOnly()
	local text = ReadAll(TOC)
	lu.assertStrContains(text, "## Interface: 16001")
	lu.assertStrContains(text, "## AllowLoadGameType: forever")
end

--- The packager replaces this with the git tag. A fixed number would go out of date.
function TestToc:testVersionComesFromThePackager()
	lu.assertStrContains(ReadAll(TOC), "## Version: @project-version@")
end

function TestToc:testTheKeyBindingWorksAndHasNoDefaultKey()
	local text = ReadAll("Bindings.xml")
	client.New():Load("TotemMoot", client.TocFiles(TOC))
	local name = text:match('<Binding name="([%u_]+)"')
	lu.assertIsString(_G["BINDING_NAME_" .. name], "the name shown in the game's options")
	lu.assertNotStrContains(text, "default=")
	lu.assertIsFunction(_G[text:match("([%w_]+)%(%)")])
	for _, path in ipairs(client.TocFiles(TOC)) do
		lu.assertNotEquals(path, "Bindings.xml", "the game would load it twice")
	end
end

--- The client calls this function by name. If it is renamed, the menu entry stops working
-- without an error.
function TestToc:testCompartmentFunctionExists()
	local name = ReadAll(TOC):match("## AddonCompartmentFunc: (%S+)")
	client.New():Load("TotemMoot", client.TocFiles(TOC))
	lu.assertIsFunction(_G[name])
end
