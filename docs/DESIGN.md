# How Totem Moot works

## Goals

- **Small.** No libraries, and no timers, range tracking, cooldowns or custom totem bars. The addon plans totems; it doesn't track them.
- **Respectful.** Every macro and the Call spell is opted into separately. Text the player wrote is never replaced without asking.
- **Shared.** Anyone allowed to can change the plan, and everyone sees who did.

## Code layout

| Folder | What's in it |
|---|---|
| `Core/` | Events, saved settings, options, the roster, and what the game knows about our totems |
| `Data/` | Totems and raid encounters |
| `Model/` | The plan, warnings, coverage and suggestions. All but `Loadout.lua` make no game calls and use no saved settings |
| `Sync/` | The message format, sending, and keeping clients in step |
| `Output/` | Writing macros and Call spells |
| `UI/` | The window, created when it's first opened, and the minimap button |
| `tests/` | Specs, with stand-ins for the game client and for a whole raid |
| `tools/` | The export script and an in-game test addon |

## Assignments

Each slot, one element of one shaman, stores the totem, who chose it and when.

- The later change wins, by the game's server clock. Ties are settled the same way on every client.
- Receivers check that the sender may edit that row. The game supplies the sender's name. The author's name is part of the row, because the leader also passes on other people's changes.
- Someone who joins asks for the plan. The leader answers, then assistants, then each shaman for their own row.
- The plan survives `/reload`, including edits not yet sent, and is cleared on leaving the group.
- Two states mean "no totem": **Own choice** was decided on purpose, and **Not set** means nobody has decided. Both use the shaman's own pick, if there is one.

The rules for rank changes and lost messages are at the top of `Sync/Group.lua`.

## Warnings

| Warning | When |
|---|---|
| Duplicate | Two copies of a buff that adds nothing the second time, within reach of the same players |
| Exclusive | Windfury and Flametongue, which replace each other |
| Avoid | The totem does harm on the chosen encounter |
| Not learned | The shaman doesn't have it |

## Encounters

- **Counters** remove or reduce one of the boss's spells. They come from the spell's type, school and mechanic in the game's data.
- **Always useful** totems are Windfury or Flametongue, Grace of Air, Strength of Earth and Mana Spring.
- **Mana Tide** can't be assigned: it's a talent with a long cooldown, so not every shaman has it and nobody can keep it up.
- **Avoid** is player knowledge: totems that do harm on that boss.
- A raid-wide totem needs one shaman. A group-only totem needs one in each raid group.

**Fill gaps** treats these as a matching problem; see `Model/Suggest.lua`. It keeps what is already right, replaces someone's pick only to counter the boss, and never touches Own choice.

## Macros and Calls

- A macro the player edited, or already had under the same name, is left alone until they confirm replacing it.
- A macro the player deleted isn't made again unless they ask. The addon never deletes one.
- Turning off the Call, or choosing another, puts back the totems that were there before.
- Nothing is written in combat. Macros also wait while the game's macro window has unsaved text.

## What the game allows

| Fact | Effect |
|---|---|
| Macros and Call slots can't be changed in combat | Changes wait for combat to end |
| A macro holds 255 characters | Text is measured with the names in the player's language |
| A Call drops all four totems at once | Cast order only matters for the sequence macro |
| A totem on cooldown stalls a cast sequence | The window says so |
| Addon messages hold 255 bytes, about one a second after a burst | Rows are sent as they are now, once each |
| Addon messages can be locked, such as during a boss fight | The latest rows are sent when the lock ends |

[IN_GAME_RESULTS.md](IN_GAME_RESULTS.md) has the measurements behind this.

## Open questions

1. Does a second Healing Stream or Mana Spring Totem really add nothing? Classic and the spell data say so, but it hasn't been measured in Forever.
2. When exactly are addon messages locked in dungeons, raids and PvP?

[IN_GAME_CHECKS.md](IN_GAME_CHECKS.md) says how to answer them.

## Releasing

1. Give the version a heading in `CHANGELOG.md`.
2. Push a tag such as `v1.0.0-beta1`. The release workflow runs the tests, then packages the addon.

The package holds only what the game loads: the TOC, its Lua files and the logo. Anything else must be listed under `ignore` in `.pkgmeta`.

A tag containing "beta" is published as a beta. Uploading to CurseForge needs the project's ID in the TOC (`X-Curse-Project-ID`) and an API token in the repository secret `CF_API_KEY`.
