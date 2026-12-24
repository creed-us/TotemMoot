# Totem Moot

Totem Moot is a totem assignment addon for World of Warcraft: Forever. The group shares one board that shows which totems each shaman is assigned. The addon warns about totems that clash, lists the totems recommended for each raid encounter, and can update each shaman's macros when their assignments change.

The current version is a release candidate for 1.0.0.

## Usage

Type `/moot` to open the window. It has two tabs:

- **Moot Board** shows the assignments. The leader and assistants can change them for every shaman. Shamans can change their own and can let guild members, friends and trusted players change them too. Select an encounter to see which recommended totems are assigned.
- **My Macros** is for shamans. Choose your preferred totems, then turn on the macros and the Call spell you want the addon to manage. They are all off by default, and nothing is changed during combat. You can also choose whose assignments to follow, pause them, or lock an element so that only you can change it.

| Command | Action |
|---|---|
| `/moot` | Open or close the window |
| `/moot test` | Show or hide an example raid |
| `/moot status` | Print the version and group status |
| `/moot help` | List the commands |

`/totemmoot` works the same way as `/moot`. You can also set a key under **Options > Keybindings**. The addon's settings are under **Options > AddOns > Totem Moot** and on the gear buttons of the Moot Board and My Macros.

## Reporting a problem

Open an issue and include:

- the version, as shown by `/moot status`
- what you did and what happened
- the text of the Lua error, if there was one

## License

[MIT](LICENSE)
