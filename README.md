# Totem Moot

A World of Warcraft: Forever addon for agreeing on who drops which totem.

Totem Moot gives a raid one shared board for totem assignments. It shows what's missing for a boss, warns about clashes, and can keep each shaman's macros in step with the plan. It is in beta.

## Using it

Type `/moot` to open the window.

- **Raid Board:** the leader and assistants can change anyone's totems, and each shaman can change their own. Pick an encounter to see which recommended totems are covered.
- **My Macros:** shamans choose which macros, and which Call spell, the addon may manage. Everything is off until you turn it on, and nothing changes in combat.

| Command | What it does |
|---|---|
| `/moot` | Opens or closes the window |
| `/moot test` | Shows or hides an example raid |
| `/moot status` | Shows your version and group status |
| `/moot help` | Lists the commands |

## Reporting a problem

Please open an issue with your version (`/moot status`), what you did and what happened. If there was a Lua error, include its text.

## Working on it

You need Lua 5.1 ([Lua for Windows](https://github.com/rjpcomputing/luaforwindows)).

| To | Run from this folder |
|---|---|
| Run the tests | `& 'C:\Program Files (x86)\Lua\5.1\lua.exe' tests/run_tests.lua` |
| Export to the game | `.\tools\Deploy.ps1` |
| Export with the in-game test addon | `.\tools\Deploy.ps1 -Probe` |
| Remove the test addon | `.\tools\Deploy.ps1 -RemoveProbe` |

If Windows blocks the script, use `powershell -ExecutionPolicy Bypass -File .\tools\Deploy.ps1`.

After exporting, type `/reload` in game. Restart the game instead if a file was added or the TOC changed.

[docs/DESIGN.md](docs/DESIGN.md) explains how the addon works and why.

## License

[MIT](LICENSE)
