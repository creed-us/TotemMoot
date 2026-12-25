--- Runs all specs. From the repository root:
--     lua tests/run_tests.lua
--
-- To run some of them, add a pattern: lua tests/run_tests.lua -p TestGroup
-- Plain Lua can't list a directory, so new spec files have to be added to SPECS.

local SPECS = {
	"toc_spec",
	"events_spec",
	"settings_spec",
	"options_spec",
	"loadout_spec",
	"macros_spec",
	"calls_spec",
	"window_spec",
	"gamepad_spec",
	"plan_spec",
	"group_spec",
	"trust_spec",
	"trustedlist_spec",
	"board_spec",
	"encounters_spec",
	"suggest_spec",
	"history_spec",
	"locks_spec",
	"whispers_spec",
	"covers_spec",
	"readycheck_spec",
	"chime_spec",
	"addon_spec",
	"probe_spec",
}

package.path = "tests/?.lua;tests/lib/?.lua;tests/support/?.lua;" .. package.path

local luaunit = require("luaunit")
for _, spec in ipairs(SPECS) do
	require(spec)
end
os.exit(luaunit.LuaUnit.run())
