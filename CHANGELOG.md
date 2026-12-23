# Changelog

## 1.0.0-rc1

Added:

- The encounter list marks bosses you've killed this reset, and starts at the first one still alive.
- The slots of shamans who don't follow group assignments are grayed out on the raid board. You can still assign totems to them. This is only visible for shamans who also have this version.
- My Macros shows an info icon beside a totem when the group assigned you a different one.
- Fill gaps chooses shamans who follow group assignments first when there is a choice.
- Ravus and Darlissa can also be found as "Torment of the Sayaad".
- Assignments made in battlegrounds are ignored. You can turn this off in the options.
- Choose whose assignments your macros use: the leader, assistants, guild members, friends, your trusted list or all of them. Each character has separate settings for raids and for other groups, in the options and on My Macros. They replace the "Follow group assignments" checkbox. If you had turned that off, nobody is ticked.
- Guild members and friends you tick can change your totems without being the leader or an assistant. They are not ticked by default.
- A list of trusted players and guilds, who can do the same. For example, guilds that raid together can assign each other's shamans. The list is empty by default. Open it from the gear menu on the raid board or from the options.
- A button on My Macros and in the minimap button's right-click menu pauses and resumes assignments. While they are paused, your macros use your own totems.
- Option for a ready check reminder. It appears above the ready check window and lists missing totems: Basic (Windfury or Flametongue, Grace of Air, Strength of Earth) or All Recommended for the selected encounter. Off by default.
- The minimap icon turns red when a basic totem is missing or the raid board has warnings. Point at it to see why. Shamans who aren't leading only see it for warnings on their own totems.
- Option to select a boss by pointing at it out of combat, as leader or assistant. Off by default.
- Option to select the next boss after a kill. Off by default.
- Option to remember the window's position. Off by default.
- A key binding to open and close the window, under Options > Keybindings. No key is set by default.
- The window says when someone in your group has a newer version, and the raid board marks shamans with an older one.

Changed:

- Addon messages are spaced at least half a second apart, to leave more bandwidth for other addons.
- Changes held back by a messaging restriction are sent as soon as it ends. Before, they could wait up to 10 seconds longer.
- The options have shorter names and tooltips, and are grouped under headings.
- The window is slightly taller.
- Reworded some in-game text and the documentation.

Fixed:

- Offline shamans and unlearned totems no longer cause warnings on other shamans' totems.
- Raid groups with nobody online are no longer counted as missing a totem.
- The board updates as soon as a shaman disconnects or comes back.

## 1.0.0-beta2

- Right-click the minimap button to choose which tab it opens: the last one used, Raid Board or My Macros. This is also in the options.
- Added a warning for two Mana Spring or two Healing Stream Totems in one group, because they don't stack. One of each is fine.
- Fill gaps replaces a duplicate Mana Spring before it replaces a totem someone chose.

## 1.0.0-beta1

First public beta.

- **Raid Board** (`/moot`): shows every shaman's totems, who last changed them and when. The leader and assistants can change them for every shaman. Other shamans can change their own. A slot can be set to Own choice to let the shaman decide.
- **Encounters:** select a raid boss to see which recommended totems are assigned, and click one to assign it.
- **Fill gaps:** suggests assignments for the selected boss, which you can accept or cancel.
- **Warnings** for totems that clash, make an encounter harder, or haven't been learned.
- **My Macros:** optional macros for each element, a cast sequence and one Call spell. They use your group's assignments or your own preferences. They are off by default, and nothing is changed during combat.
- **Example raid** (`/moot test`), to try the board without a group.
- **Options** on the board and under Options > AddOns, including a minimap button that is off by default.

Known limits:

- Encounter names are English only.
- Dungeons have no recommendations.
- Two Healing Stream or Mana Spring Totems in one group give no warning, because it wasn't confirmed whether they stack.
