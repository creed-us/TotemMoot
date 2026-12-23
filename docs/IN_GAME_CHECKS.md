# In-game checks

These answer the open questions in [DESIGN.md](DESIGN.md#open-questions). The test addon saves every result, so there's nothing to write down. It records players as `raid7` or `party2`, never by name.

Start the game (or restart it if it was open during the export), then type `/mootprobe` at any time to see what's left.

**Status:** the solo section was completed on 2026-12-22. See [IN_GAME_RESULTS.md](IN_GAME_RESULTS.md).

## On your own (a shaman, about level 20 or higher)

Step 2 needs at least one Call slot holding a totem, and a second totem of that element.

1. Type `/mootprobe spells`.
2. Out of combat, type `/mootprobe call`. It swaps one totem in a Call slot, then puts yours back.
3. Fight something and type `/mootprobe call` during combat. A "blocked action" pop-up is a normal result: choose **Ignore**, not Disable.
4. Out of combat, type `/mootprobe macro`. It creates and deletes a macro called MootProbe, and needs one free character macro slot.
5. Type `/mootprobe messages`.
6. Type `/reload` to save.

If you have shamans at different levels, repeat step 1 on each. The highest level is the most useful.

## In a raid with at least two groups

Leave the test addon on during at least one boss fight. It records when addon messages are locked without you doing anything.

For buff reach, have everyone stand together, out of combat, with no totems down:

1. Type `/mootprobe before`.
2. Drop **one** totem and wait 5 seconds.
3. Type `/mootprobe after` and the totem's name, for example `/mootprobe after mana`.
4. Remove the totem, wait for the buff to fade, and repeat from step 1 for the next one.

It prints how many players in each group gained the buff. Only Mana Spring and Healing Stream still need this; the game's tooltips answered the rest.

## With a second shaman in your group

Type `/mootprobe before` with no totems down, then after each row drop everything listed and type `/mootprobe after` with the label.

| Drop | Label |
|---|---|
| Both shamans: Mana Spring | `double mana` |
| Both shamans: Healing Stream | `double healing` |

## When you're done

Type `/reload` or log out. The results are saved in:

`C:\Program Files (x86)\World of Warcraft\_forever_\WTF\Account\<account>\SavedVariables\TotemMootProbe.lua`

Then remove the test addon with `.\tools\Deploy.ps1 -RemoveProbe`.
