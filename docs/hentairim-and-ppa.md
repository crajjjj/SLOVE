# Using SLO VE with Hentairim & Accurate Penetration (PPA)

Two mods people often already run when they find SLO VE. Neither is required, and
both are safe alongside it — this page is the recipe.

---

## Hentairim (IVDT)

SLO VE is a standalone port of **Hentairim's IVDT** voice / expression / SFX /
resistance system. You don't have to uninstall Hentairim to use it — you can keep
Hentairim installed and let SLO VE take over, as long as Hentairim's own modules are
switched **off** so the two aren't driving the same actors at once. That is safe
(see [Why it's safe](#why-its-safe)).

### Why keep Hentairim installed at all

Mostly you don't need to. SLO VE **replaces** Hentairim's voice, expression, SFX and
resistance modules outright, and the animation **tags** SLO VE reads don't require
Hentairim either:

- On **P+**, per-stage/position tags come from SexLab's own **Scene Builder /
  SexlabRegistry**.
- On **classic**, you need **SLATE + a Hentairim-convention tag database** (see
  [SexLab Flavours](sexlab-flavours.md)). That tag database is standalone — it does
  **not** need Hentairim's ESP or engine running. Hentairim's own database is *one*
  such database, so it can fill that role if you don't already have another, but any
  Hentairim-convention SLATE database works.

The real reason to keep Hentairim is its **other features that SLO VE never ported**,
such as its linear scenes, foreplay choreography and out-of-scene commentary, which
are still useful on their own. If you want those, keep Hentairim installed but switch
**off** the four modules SLO VE replaces (below), so the two never drive the same actor.

Hentairim's **armor swap** is no longer one of them: SLO VE has it too
(`[director] enablearmorswap`, see [Armor swap](config/slove.md#armor-swap)) and reads
the same `ArmorSwapping.json` format. Run it in one of the two mods, not both: if you
turn SLO VE's on, set `enablearmorswap = 0` in Hentairim's
`HentairimDirector/Config.json`.

So the coexistence is: **SLO VE owns the voice / face / SFX / willpower layer;
Hentairim stays — those modules off — only for its extra features** (and, if you have
nothing else, its tag database can double as the classic tag source).

### The recipe — disable Hentairim's engines

In Hentairim's MCM (or its `Config.json` files under `SKSE\Plugins\`), turn **off**
every module SLO VE replaces:

| Hentairim module | Set | Config key |
|---|---|---|
| IVDT voice | **off** | `IVDTHentai/Config.json` → `enableivdt = 0` |
| Facial expressions | **off** | expression config → `enableexpressions = 0` |
| Body SFX | **off** | SFX config → `enablesfx = 0` |
| Resistance / willpower | **off** | resistance config → `enableaggressionresistance = 0` |

With those off, Hentairim applies **none** of its scene spells, and SLO VE owns the
whole voice / face / SFX / willpower layer. Enable the matching SLO VE modules in
[`SLOVE.toml`](config/slove.md) (`[director] enablevoice / enableexpressions`,
`[sfx] enable`, `[resistance] enable`) as usual.

> **Load order:** keep **SLO VE last** among the audio/`.toml` mods so it wins the
> `AudioUtil` config merge. Voice packs are loose WAVs and can go anywhere.

### Why it's safe

Hentairim only touches a scene through the four modules above, and each one acts
**only while its own toggle is on**. With them off, Hentairim adds nothing to the
scene — it doesn't grab voices, write faces, play SFX, or drain willpower. It also
never *mutes* SexLab's audio (the one thing it does at load is *un*-mute it, which
only helps), and it only ever touched the **player's** voice, never NPCs — so it
can't collide with SLO VE's NPC voicing either. (Confirmed by reading Hentairim's
own scripts.)

If a scene still sounds doubled, the usual cause is the IVDT toggle not actually
saving — double-check `enableivdt = 0` and reload the save.

---

## Accurate Penetration (PPA)

**PPA** (Accurate Penetration) is an optional soft-dependency. When it's installed,
SLO VE's penetration cues become **measured instead of guessed** — real penetration
and depth from the physics, rather than the animation's stage tag.

### What it changes

- **Expressions & SFX** react to what's actually happening: gape and insertion cues
  fire on real penetration and depth, and the pull-out **gape SFX** reads the measured
  opening. Without PPA, SLO VE falls back to the animation's labels — everything still
  works, just less precise. PPA is an enhancement, never a requirement.
- **The mouth during oral** is PPA's: its own mouth preset opens the jaw while it
  measures a penis there, and SLO VE keeps the rest of the face but leaves the jaw to
  it (`[expressions] ppadrivesmouth`).
- If the gape sounds fire too early or late, tune the `[sfx] gape*` thresholds in
  [`SLOVE.toml`](config/slove.md).

### Thrust sounds

With PPA connected, SLO VE times its thrust sounds off PPA's measured depth: the
clap lands as the depth turns at its deepest point, on every penetration stage
(the stage's clap tags only matter without PPA) and on any SexLab build. SLO VE
follows every frame PPA reports and each partner's own depth, so with two
partners on one actor, each partner's thrusts get their own sounds. This is on by
default (`sfx.useppathrust`, with `sfx.usevelocity` as the master switch); where
PPA reports no depth, the stage keeps the pacing it had before.

PPA also plays thrust sounds **of its own**, so out of the box you hear both sets.
Pick one:

- **PPA's sounds only:** install SLO VE's *Silence contact SFX (for PPA users)*
  option in the installer.
- **SLO VE's sounds only:** set `Enabled = false` under `[SoundEffects]` in PPA's
  `accurate-penetration.toml`. You keep SLO VE's sound set and its rules
  (size-matched variants, the `sfx` volume group) at PPA's timing.

### It's safe to share

SLO VE only **reads** PPA (through its own `SLOVE.dll`, since 0.7.10). It never
drives it, so PPA can feed any number of mods at once. Running it for something else (including Hentairim's own
SFX, if you left that on) doesn't conflict with SLO VE reading it too.

### Enable & verify

1. Install PPA. No patch and no setting needed: `SLOVE.dll` connects to it by itself.
2. In-game, `SKSE\SLOVE.log` shows a **`PPA connected`** line at load, and
   `slovetest dump` prints `Accurate Penetration connected=True`.

AudioUtil's own `[ppa]` section no longer matters to SLO VE (it read PPA through
AudioUtil up to 0.7.9); it is there for other mods that use AudioUtil's bridge.

See [Troubleshooting & Logs](troubleshooting.md) if it doesn't connect.
