# In-game results

Recorded by the test addon on 2026-12-22, WoW: Forever 1.60.1.71542, level 60 shaman, solo in the open world.

## Answers

| Question | Result |
|---|---|
| Can an addon write a Call slot out of combat? | Yes. The write took effect and the original was restored |
| In combat? | No. The client blocks it (`ADDON_ACTION_BLOCKED`) and the slot doesn't change |
| Call slot actions | Bar 12: Elements 133-136, Ancestors 137-140, Spirits 141-144, each in the order Fire, Earth, Water, Air |
| Levels for the Calls | Elements 20, Ancestors 30, Spirits 40, as reported by the client |
| Which ranks does a slot list? | Only the highest known rank of each totem |
| Can an addon create, edit and delete character macros? | Yes, out of combat. The limit is 30 |
| Macro length | A 305-character body came back as 256 characters. The documented limit is 255, so 255 is the limit we use |
| Does open-world combat lock addon messages? | No lock was recorded entering, during or leaving combat |
| Is Windfury Totem a readable buff? | Yes, out of combat: aura 10612 for the rank 3 totem |

## Totem spell IDs

The first rank identifies a totem on any character. The highest rank is what the Call slot listed.

| Element | Totem | First rank | Highest rank |
|---|---|---|---|
| Earth | Stoneskin | 8071 | 10408 |
| Earth | Earthbind | 2484 | 2484 |
| Earth | Stoneclaw | 5730 | 10428 |
| Earth | Strength of Earth | 8075 | 10442 |
| Earth | Tremor | 8143 | 8143 |
| Fire | Searing | 3599 | 10438 |
| Fire | Magma | 8190 | 10587 |
| Fire | Flametongue | 8227 | 16387 |
| Fire | Frost Resistance | 8181 | 10479 |
| Water | Healing Stream | 5394 | 10463 |
| Water | Mana Spring | 5675 | 10497 |
| Water | Fire Resistance | 8184 | 10538 |
| Water | Poison Cleansing | 8166 | 8166 |
| Water | Disease Cleansing | 8170 | 8170 |
| Air | Windfury | 8512 | 10614 |
| Air | Grace of Air | 8835 | 10627 |
| Air | Grounding | 8177 | 8177 |
| Air | Nature Resistance | 10595 | 10601 |
| Air | Windwall | 15107 | 15112 |
| Air | Sentry | 6495 | 6495 |

## Who each totem reaches

From the game's own tooltips, recorded on the same day. All are within 30 yards.

The tooltips of Mana Spring and Healing Stream say "group members", which could mean either. The spell data settles it (build 1.60.1.71619, from wago.tools): both use the group-only area effect (35), like Stoneskin and Windwall, while the raid-wide totems use the raid one (65).

| Reach | Totems |
|---|---|
| Raid ("party or raid members") | Windfury, Grace of Air, Strength of Earth, Flametongue, Fire, Frost and Nature Resistance |
| Group ("party members") | Stoneskin, Windwall, Tremor, Grounding, Poison Cleansing, Disease Cleansing |
| Group ("group members") | Mana Spring, Healing Stream |

## Do two copies of Mana Spring or Healing Stream add up?

The addon says no for both. This wasn't measured in Forever, but the evidence agrees:

- **Healing Stream:** in Classic, [four totems in one group healed for 6 every 2 seconds, not 24](https://us.forums.blizzard.com/en/wow/t/healing-stream-not-stacking/320214).
- **Mana Spring:** in Classic, [a group of four shamans checked and it didn't stack](https://us.forums.blizzard.com/en/wow/t/what-tank-for-dungeon-grind/983548/12). No source with a test says otherwise.
- **Same spells:** Forever builds both the way Classic Era 1.15.9 does, as one group aura.

Some sources say Healing Stream does stack. In Wrath it was rebuilt to send out separate heals and marked to stack per shaman, which Forever's version isn't.

## Still open

- **Mana Spring and Healing Stream**: confirming in Forever that two copies don't add up. Needs a second shaman.
- **Message lock** in dungeons, raids, boss fights and PvP. Records itself while the test addon is on.
