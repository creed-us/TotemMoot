# Changelog

## 1.0.1

- Fixed groups without a shaman disappearing from the Moot Board when no encounter was selected.
- In a raid without shamans, the basic totems are now shown above the board when no encounter is selected.
- With a controller:
  - The D-pad now follows the rows and columns. It no longer jumps from the board to the buttons around it, or skips rows.
  - The board scrolls along with the D-pad.
  - The window starts on the encounter button or the first totem, instead of the close button.
- The Moot Board's gear menu has a slider for the window's size. With a controller, use the arrows on either side of it.
- The gear menu is divided into groups, and the names of the window and minimap button options are shorter.
- New Startup Message option, which shows a line in your chat window when the addon has loaded. It is off by default.

## 1.0.0

- New logo: the four totems, circled by spirits.
- New Whisper Totems button on the Moot Board for the leader and assistants. It appears when a shaman in the group doesn't have the addon, and whispers those shamans their assigned totems. Each of them gets a whisper only when their totems have changed, and at most one a minute.
- The leader and assistants can mark a Paladin or Hunter as covering a resistance on a boss. Click Fire, Frost or Nature Resistance above the Moot Board and choose the player. The totem then no longer counts as missing, Auto Fill leaves it out, and assigning it as well gives a red warning. The mark is shared, and counts only while the player is in the group and online.
- If the game's color-blind mode is on, warnings are orange and blue instead of red and orange.
- New option to change the window's size, from 70% to 140%.
- Fill Gaps is now called Auto Fill.
- Early controller support. It is still untested, so please report any problems:
  - The D-pad, A and B should now work in the window, its menus and its panels. In combat, the controller goes back to the game. After combat, type `/moot` or use its macro to continue in the window.
  - New Create Window Macro option, which makes a macro that opens and closes the window. Put it on your action bar from the game's Macros window.
  - Saved totem sets are in the board's gear menu, because Undo can't be right-clicked.
- The columns on the Moot Board are wider and fill the empty space on the right.
- The example raid now has five groups. One has no shaman, one has all its recommended totems, and the list is long enough to scroll.

## 1.0.0-rc4

- Reviewed the recommended totems for every boss against boss guides, combat logs and the game's data:
  - Time-Lost Battalion: removed Poison Cleansing and Fire Resistance.
  - Council of Thorns: removed Nature Resistance and Fire Resistance.
  - The Restoration of Ala'ro: removed Nature Resistance.
  - Elder Tangleclaw: removed Nature Resistance and Fire Resistance.
- New information icon beside the recommended totems on The Wild King, Sonya Darkhallow, Council of Thorns, and Khalith and Broodweaver Arrax. Point at it to see when Grounding or Earthbind Totem helps. These totems run out quickly and have a cooldown, so they never count as missing and Fill Gaps doesn't suggest them.
- Corrected the spells named in the tooltips for Bandalar, Gharalis and Tracker Stillwind.

## 1.0.0-rc3

- Shamans can lock an element on My Macros. Their macros then always use their totem preference for it, and nobody else can change that slot. The Moot Board shows the locked totem with a lock, which takes the place of the warning sign. Fill Gaps, Undo and everything else that assigns totems leave locked slots alone.
- Tidied the layout of My Macros. The columns are now In Sequence, Locked and Own Macro, evenly spaced, and the dropdowns below them are wider. The "Up to date" labels are gone. A line of text now only appears when there is something to tell you.
- New option to lock the window's position, so that it can't be dragged. Off by default. A locked window also opens in the same place next time.
- Without Remember Window Position, the window now opens in the center of the screen every time. Before, it only did so after a reload.
- Fixed six chime sounds that all played the default chime, because the game doesn't have them. They are replaced by Bell, Choir, Event Reminder, Magic Shimmer, Pitch Pipe and Ringout. If you had chosen one of the six, the sound is set back to Chime.
- Removed the Select Boss on Mouseover option, and selecting your target when the board opens. The game hides from addons which boss you target or point at in raids, so they never worked there. Use the arrows beside the encounter's name instead.

## 1.0.0-rc2

- The Raid Board is now called the Moot Board.
- For shamans, the minimap button's tooltip lists the totems in use and who assigned them. It also shows totems that someone you don't follow has asked for.
- Fixed macros going back to your own preference when someone you don't follow changed a slot. They now keep the last totem set by you or someone you follow.
- You can accept a totem that someone you don't follow has asked for by choosing it on the board. Before, this did nothing.
- Clearer wording where a totem is missing in several groups, such as "Mana Spring: groups 2, 3".
- Warnings on the board now have three levels. Red: Windfury with Flametongue, or two of the same raid-wide totem. Orange: two of the same group buff, a totem to avoid on the selected boss, or one the shaman hasn't learned.
- Added a plain warning sign, without a color, for two Tremor, Poison Cleansing, Disease Cleansing or Grounding Totems in one group. It doesn't turn the minimap icon red by itself.
- Recommended totems use the same colors: a missing basic totem (Windfury or Flametongue, Grace of Air, Strength of Earth) is red, and a missing totem that counters the selected boss is orange.
- Fill Gaps now places the basic totems first, then the totems that counter the boss, then Mana Spring. To make room for a basic totem, it can suggest replacing any other totem, but never one set to Own Choice.
- Fill Gaps now suggests Windfury over Flametongue, also if Flametongue is already assigned. It uses Flametongue only if Windfury can't be placed, or if nobody has Windfury and a shaman it can't change already has Flametongue.
- Fill Gaps no longer changes the totems of shamans who don't follow your assignments. If totems are still missing, it lists who was left out. You can still assign totems to them on the board.
- Added a Fill Recommended checkbox to the Fill Gaps panel, on by default. If it isn't ticked, only the basic totems are suggested. Your last choice is remembered.
- The My Assignments options moved from the gear menu on the Moot Board to a new one on My Macros, because they only matter to shamans. They are still in the game's options too.
- New option to play a chime when totems need attention, for the same problems that turn the minimap icon red. Off by default. Choose whether it plays for ready checks, new problems or both, and pick the sound, volume and channel in the game's options. You can also enter the ID or name of any sound in the game.
- The minimap button's right-click menu and both gear menus have a Moot Options entry, which opens the addon's page in the game's options.
- Pause Assignments is also in the game's options.
- The board shows the basic totems before you select an encounter, and Fill Gaps can fill them.
- Added an Undo button for your own changes. Right-click it to restore the totems from one of the last three encounters, or from when you closed the board, for example after someone has cleared them. Unset All no longer asks first, because you can undo it.
- Added a Redo button beside it, in case you undo too much.
- Totems recommended for a single group are lined up with the columns of the board.
- Only problems have a color. A recommended totem flashes green when it is assigned instead of staying green, and red when it is unassigned.
- Shamans you can't edit have a lock beside their name, and their slots no longer react to the mouse.
- Bosses you've killed this reset are crossed out in the encounter list.
- Buttons and menu entries are capitalized the same way everywhere.
- Added arrows beside the encounter's name to go through the encounters one by one, in the same order as the list.
- Selecting an encounter in the example raid no longer changes the one selected for your own raid.
- Khalith the Dreadspinner is now listed as Khalith and Broodweaver Arrax, and can be found by either name.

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
