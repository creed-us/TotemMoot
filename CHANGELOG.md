# Changelog

## 1.0.0-beta2

- Right-click the minimap button to choose which tab it opens: the last one used, Raid Board or My Macros. This is also in the options.
- Two Mana Spring or two Healing Stream Totems in one group now give a warning, because they don't stack. One of each is fine.
- Fill gaps replaces a doubled Mana Spring before it touches a totem someone picked.

## 1.0.0-beta1

First public beta.

- **Raid Board** (`/moot`): every shaman's totems, who last changed them and when. The leader and assistants can change anyone's; each shaman can change their own. Any slot can be left to the shaman as Own choice.
- **Encounters:** pick a raid boss to see which recommended totems are covered or missing, and click one to assign it.
- **Fill gaps:** suggests assignments that cover the boss, to accept or cancel.
- **Warnings** when totems clash, do harm on a boss, or haven't been learned.
- **My Macros:** optional macros for each element, a cast sequence and one Call spell. They follow your group's assignments, or your own picks. Everything is off until you turn it on, and nothing changes in combat.
- **Example raid** (`/moot test`) for trying the board without a group.
- **Options** on the board and under Options > AddOns, including a minimap button that is off by default.

Known limits:

- Encounter names are English only.
- Dungeons have no recommendations.
- Two Healing Stream or Mana Spring Totems in one group give no warning, because it isn't confirmed whether they stack.
