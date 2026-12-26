# Willpower / Resistance

The **one gameplay system** SLO VE carries over from Hentairim. Everything else in the mod is presentation; this one changes behaviour. It is fully tunable and can be switched off entirely with `resistance.enable = 0`.

## The mechanic

Every scene participant holds a **willpower** value from `0` to `100`.

- While an actor is **being penetrated**, willpower drains by the **rise in their SexLab enjoyment**, multiplied by situational modifiers.
- At `0` the actor **breaks**: their voice switches to broken/begging lines and their face to the broken/ahegao look for the rest of the break.
- Breaking sets **broken points** — the number of game-hours without sex needed to recover.
- Between scenes, willpower regenerates lazily over game time.

Penetration is measured by the **Accurate Penetration bridge** when it is tracking the actor (context bit set *and* depth > 0), and falls back to SexLab position labels otherwise (Scene Builder on P+, SLATE tags on classic).

## The drain formula

Each tick (3–5 s while penetrated):

```
drain = (rise in enjoyment)
      ÷ denominator            (pcmaxresistance for the PC, the race table for NPCs)
      × victim/willing multiplier
      × huge-partner multiplier (PC only)
      × race modifiers
```

| Situation | Key | Ships |
|---|---|---|
| PC, willing | `pcnonvictimmult` | `60` |
| NPC, willing | `npcnonvictimmult` | `30` |
| PC, victim/submissive | `pcvictimmult` | `120` |
| NPC, victim/submissive | `npcvictimmult` | `130` |
| PC's partner is huge (SOS/TNG ≥ `director.soshugeppsize`) | `hugeppmult` | `200` |

`pcmaxresistance` (`600`) is the PC's denominator: **higher means slower drain**. It is the single knob to turn if the whole system feels too fast or too slow for the player.

**How much is that?** SexLab enjoyment runs from `0` to `100` and an orgasm puts it back to `0`, so one full climb is a rise of `100`. With the shipped numbers that costs the player `100 ÷ 600 × 120% = 20` willpower as a victim and `100 ÷ 600 × 60% = 10` when willing, per climb. A short scene is about one and a half climbs, so it takes about 30 of her willpower as a victim and 15 when willing; a long one with several orgasms takes more. Every climb of a scene counts (since 0.7.2; before that only the first one did, and the numbers were 1000 / 110% / 20%), and enjoyment below `0` (pain) does not. Halving `pcmaxresistance` doubles both numbers.

**On classic** the number is SLSO's enjoyment meter: the bar SLSO draws, the one that sets off the orgasm, counted up to `100`. One climb is one SLSO orgasm. Before 0.7.5 the classic build read SexLab's own figure instead, which stays at `0` for the whole scene with the SLSO minigame on, so willpower never drained whatever `pcmaxresistance` was. If you lowered `pcmaxresistance` to get a break out of an older version, put it back near `600`: at a low value the first climb of a scene breaks her. The orgasms need **Separate Orgasms** switched on in SexLab's MCM ([SexLab Flavours](sexlab-flavours.md#sexlab-separate-orgasm-slso)); with it off SexLab keeps the one orgasm for the end of the scene, and a scene is one climb however long it runs.

**Forced insertion trauma:** when a submissive receiver is forcibly entered, the SFX engine deposits an extra hit of `victiminsertiontrauma` (`5`) willpower, drained on the actor's next ticks. Set it to `0` to disable.

## Breaking and recovery

| Key | Ships | Meaning |
|---|---|---|
| `pcbrokenpoints` | `60` | Game-hours of no sex needed for the PC to recover from a break |
| `npcbrokenpoints` | `40` | …for an NPC |
| `pcrecoverperhour` | `10` | % of willpower regained per game-hour without sex (PC) |
| `npcrecoverperhour` | `5` | …NPC |

While broken, willpower is **frozen at 0**: it can't creep back up mid-break. A break ends **on time** (since 0.7.3): once its hours have passed since the actor's last scene, willpower goes back to `100`, in a scene or not, and other mods are told ([`SLOVE_Break` / `SLOVE_Recover`](authors/integration.md#break-and-recover)). A scene before then pushes the end back. Ordinary recovery is still computed lazily on scene entry from the actor's last-sex timestamp, and the timestamp is re-stamped at scene start so a **mid-scene reload doesn't re-recover or wipe the drain**.

## Threshold notifications

For the **player only**, `pcnotifyinterval` (`25`) prints *"Your resolve weakens… (50%)"* each time her willpower **drains down** through a multiple of that percent — so at the default `25` she is warned at `75`, `50`, and `25`. Each band fires at most once per scene, and the seed is taken from the willpower the scene actually starts draining from, so a band she began below is never re-announced. This is **draining only** — there is no live "recovering" notification, because willpower only regenerates between scenes (in one lazy jump at the next scene's start). Set it to `0` to silence the drain warnings.

**Break status** is announced separately by `scenestartnotification` (`1`), also player-only:

- *"You are still broken (N hours to recover)"*, at scene start: a break is active; `N` is the remaining broken points.
- *"You have recovered your composure"*, when the break ends: willpower is back to `100`. Since 0.7.3 that is the moment the hours have passed, not the start of the next scene.

The **break** message itself (*"Your will breaks…"*, when willpower first hits `0` mid-scene) is always shown. Set `scenestartnotification = 0` to silence the two status lines.

## On-screen bar

SLO VE draws no bar of its own. [SL Widgets](https://github.com/crajjjj/slwidgets) 2.2.6 and newer shows the player's willpower as a bar with a brain icon beside it: during a scene it appears with the first loss and follows the drain, and it goes away when the scene ends (or at `100`). Position and the on/off switch are in the SL Widgets MCM. It needs SLO VE 0.7.2 or newer.

To move it without waiting for a drain: `slovetest willpower 40` in the console during a scene. That **sets** the player's (or the crosshair actor's) real willpower; `slovetest willpower 0` breaks them, `slovetest willpower 100` puts it back.

Any other mod can show the same number: [willpower between scenes](authors/integration.md#willpower-between-scenes).

## What breaking changes

| Effect | Gate |
|---|---|
| **Voice** switches to broken/begging line selection | `enablebrokenstatus = 1` |
| **Face** shifts toward the broken/ahegao look | always (while `resistance.enable = 1`) |
| **The PC loses the enjoyment keys** — SexLab P+'s enjoyment-game hotkeys (raise / hold back) stop working while the player is broken. No willpower, no agency. | `brokenblockenjkeys = 1` |
| **Partners enjoy it more** — while a broken actor is in the scene, every scene partner's enjoyment grows `brokenpartnerenjmult`% faster (any broken actor grants it, player or NPC). | `brokenpartnerenjmult > 0` (ships `10`) |

Set `enablebrokenstatus = 0` to keep the broken *face* but not the broken *voice*.

The broken face is eyes and brows only, so a broken actor's mouth still follows her lines. It stops following them while a tongue is out, or while MFEE's ahegao (`expressions.enableahegao`) is painted over the face.

The two gameplay effects are **P+ variant only** (the classic/SLSO build keeps voice and face effects only) and engage both when the break happens mid-scene and when an actor enters a scene already broken. Details of the key block:

- It flips the SexLab P+ MCM settings *"Enable Enjoyment Game"* and *"game required on high enjoyment"* off for the duration — the second one must fall with the keys, or a broken player would stall at 80 enjoyment with no working key to climb further; broken, she cruises past 80 to orgasm on passive growth alone.
- Your original MCM values are remembered and **restored at scene end**. If the game crashes or quits while the block is live, they are restored on the next game load instead (as soon as no scene is running). If the P+ minigame was already off in your MCM, nothing is touched.

## Who participates

| Key | Ships |
|---|---|
| `enablepc` | `1` |
| `enablemalenpc` | `1` |
| `enablefemalenpc` | `1` |
| `enablecreaturenpc` | `1` |

Each toggles whether that class of actor gets the resistance effect at all.

## The race tables

Two PapyrusUtil JSON files under `Data\SKSE\Plugins\StorageUtilData\SLOVE\`:

| File | Role |
|---|---|
| `ResistanceRaceBase.json` | Per-race **denominator** for NPCs — the equivalent of `pcmaxresistance`. A higher number means that race resists longer. |
| `ResistanceRacePCModifier.json` | Per-race modifier applied to the **PC's** drain based on her *partner's* race. |

Edit them to make, say, Nords stubborn and Bosmer fragile, or to make a particular creature partner especially damaging to the player.

## State storage

Per-actor state lives in StorageUtil, so it survives saves and is readable by other mods:

| Key | Type | Meaning |
|---|---|---|
| `SLOVE_Resistance` | int | Current willpower, `0–100` (defaults to `100`) |
| `SLOVE_BrokenPoints` | int | Game-hours-to-recover remaining, `0–127`. `> 0` = broken |
| `SLOVE_ResDebt` | float | Pending forced-insertion trauma, drained on the next ticks |
| `SLOVE_LastSexTime` | float | Game time of the last scene, used for lazy recovery. Kept current while a scene runs |
| `SLOVE_RecoverPerHour` | int | The % per game-hour this actor recovers at (since 0.7.2), so a reader can work out willpower between scenes |

Reading them from another mod: [For Mod Authors](authors/integration.md#storageutil-state).

## Turning it off

```toml
[resistance]
enable = 0
```

That's it — no spell is applied, nothing ticks, and voices/faces behave as if the actor were never broken.

Every key with its default: [`SLOVE.toml [resistance]`](config/slove.md#resistance).
