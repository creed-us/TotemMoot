# Totem Moot

Totem Moot is a totem assignment addon for World of Warcraft: Forever. The group shares one board that shows which totems each shaman is assigned. The addon warns about totems that may clash, lists recommended totems for each raid encounter, and can update each shaman's macros when their assignments change.

## Getting started

1. Type `/moot` to open the window, or `/moot test` to look at an example raid.
2. On the **Moot Board**, choose an encounter and click a slot to assign a totem, or let **Auto Fill** suggest some.
3. Shamans: on **My Macros**, choose your preferred totems and tick the macros you want the addon to manage.

Every class can use the board. Shamans without the addon can be assigned totems too, but they can't see the board.

## Moot Board

- **Who can change it:** The leader and assistants can assign totems to every shaman. Shamans can change their own and choose who else can. **Own Choice** lets the shaman decide.
- **Recommendations:** See which useful totems are assigned or missing for each of the 23 encounters in Hyjal Summit, The Barrow Deeps and Onyxia's Lair. Without an encounter, the board recommends the basic totems: Windfury (or Flametongue), Grace of Air and Strength of Earth.
- **Auto Fill:** Suggests the basic totems first, then the others for the encounter. Nothing changes until you accept, and shamans who don't follow your assignments are left out.
- **Warnings:** Red for Windfury together with Flametongue, or a raid-wide totem assigned twice. Orange for smaller problems, such as a group buff assigned twice or a totem the shaman hasn't learned. The game's color-blind mode is supported.
- **Paladins and Hunters:** If an aura or aspect covers a resistance, the leader and assistants can click that totem above the board and choose the player.
- **Undo and Redo:** Step through your own changes. Right-click **Undo** to restore the totems from a recent encounter or from when you closed the board.
- **Whisper Totems:** Lets the leader and assistants whisper shamans without the addon their totems. Each shaman is only whispered when their totems have changed, and at most once a minute.

## My Macros

This is for shamans. The macros and Call are off until you turn them on, and nothing is changed during combat.

- **Macros:** One for each element, a cast sequence, or both. The addon only updates macros it created, and leaves them alone if you edit them.
- **Call spell:** Fills one of your Calls with your totems. If you use ShamanPower, let only one of the two manage your Calls.
- **Whose assignments to follow:** The leader and assistants by default, plus any players and guilds on your trusted list. You can add guild members and friends, or follow nobody. Raids and smaller groups have separate settings, and battlegrounds are ignored by default.
- **Pause and lock:** Pause assignments to use only your own totems for a while, or tick **Locked** to keep one totem. Nobody else can change a locked slot.

## Options

Settings are under **Options > AddOns > Totem Moot** and on the gear buttons in the window. These are off by default:

- **Ready Check Reminder:** Lists missing totems when a ready check starts.
- **Play a Chime:** Plays a sound of your choice at ready checks, when a new problem comes up, or both. Never in combat.
- **Show Minimap Button:** Its icon changes color when a basic totem is missing or the board has warnings.
- **Select Next Boss After Kill:** Moves the board on to the next boss in the zone.

Controller support is early and untested, so please report any problems.

## Commands

| Command | Action |
|---|---|
| `/moot` | Open or close the window |
| `/moot test` | Show or hide an example raid |
| `/moot status` | Print the version and group status |
| `/moot help` | List the commands |

`/totemmoot` works the same way as `/moot`. You can also set a key under **Options > Keybindings**.

## Reporting a problem

[Open an issue on GitHub](https://github.com/creed-us/TotemMoot/issues) and include:

- the version, as shown by `/moot status`
- what you did and what happened
- the text of the Lua error, if there was one

## License

[MIT](https://github.com/creed-us/TotemMoot/blob/main/LICENSE)
