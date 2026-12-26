# Troubleshooting & Logs

Two log files and a handful of console commands answer almost everything.

## Where the logs are

They live under `Documents\My Games\Skyrim Special Edition\`:

| Log | Path | What it tells you |
|---|---|---|
| **SLO VE script log** | `Logs\Script\User\SLOVE.0.log` | Script and dependency errors: a missing mod, an unresolvable spell, a sound that didn't play. Written by SLO VE itself — **not** the general Papyrus log, and it needs no INI changes. |
| **AudioUtil log** | `SKSE\AudioUtil.log` | Everything audio: which slot an actor resolved to, which category resolved to which folder, TOML parse errors and overlay warnings. **This is the file for any voice problem.** |
| **SLOVE.dll log** | `SKSE\SLOVE.log` | SLO VE's own SKSE plugin: whether it loaded and bound its natives, whether Accurate Penetration connected (`PPA connected`), and for the [in-game settings menu](config/menu.md) whether SKSE Menu Framework was found and why the menu is off when it is. A different file from the script log above, despite the name. |

!!! note "Mod Organizer 2 users"
    Logs go to the real `Documents\My Games\...` folder, **not** into MO2's virtual file system or the Overwrite folder.

For more detail, raise AudioUtil's verbosity in the base `AudioUtil.toml`:

```toml
[general]
log_level = "debug"     # trace | debug | info | warn | error
```

and turn on the play-by-play with `printdebug = 1` in the relevant [`SLOVE.toml`](config/slove.md) section (`[director]`, `[voice]`, `[expressions]`, `[sfx]`). It is written to `SLOVE.0.log`, not the console. For voice specifically, see [Checking Your Pack](packs/checking.md#watching-it-happen-in-game).

## Enabling Papyrus logging

Papyrus logging is off by default (it adds a little overhead, so it ships disabled). Turn it on only while diagnosing a problem, then turn it back off.

Edit `Skyrim.ini` (in the My Games folder above) and add or update this section:

```ini
[Papyrus]
bEnableLogging=1
bEnableTrace=1
bLoadDebugInformation=1
```

- **`bEnableLogging`** — writes the `Papyrus.0.log` file at all.
- **`bEnableTrace`** — includes `Debug.Trace` lines (what BF and most mods log).
- **`bLoadDebugInformation`** — adds script/line names to errors so they are actually readable.

## Console diagnostics

!!! note "These commands need ConsoleUtil Extended"
    The console commands below are provided by [ConsoleUtil Extended](https://www.nexusmods.com/skyrimspecialedition/mods/133569), an **optional** dependency. SLO VE itself runs fine without it — CUE is only needed to run these diagnostics.

```
SLOVE_Test DumpAnim                        ; dump the current scene: tags, labels, slot, likely voice/SFX
SLOVE_Test DumpState                       ; config flags, the player's slot, esp loaded?
SLOVE_Test AuditVoicePack F1             ; which categories a slot resolves / is MISSING
SLOVE_Test SampleCategory F1 Orgasm    ; play one clip now (handle=0 means nothing resolved)
SLOVE_Test Milk                            ; force one [milk] nipple squirt on the player (add 1 for intense)
SLOVE_Config Reload                        ; re-read SLOVE.toml
au reload                     ; re-read the AudioUtil TOMLs and rescan folders
```

Every `SLOVE_Test` / `SLOVE_Config` command also has a short alias (`slovetest anim`, `slovetest dump`, `slovetest audit F1`, `slovetest sample F1 Orgasm`, `slovetest facefix`, `slovetest milk`, `sloveconfig reload`); lipsync has its own `slovelip enable 0` / `slovelip gain 0.8`.

`DumpAnim` (alias `slovetest anim`) is the fastest way to see *why a given animation sounds the way it does*. For the player's live scene it prints the active SexLab scene tags, the SFX tag, and — per actor, the player marked `*` — their sex, role, resolved AudioUtil slot, all five labels (`stim`/`penis`/`oral`/`pen`/`end`) and the voice branch those labels select. Every line goes to **both the console and `SLOVE.0.log`**, so you can run it mid-scene and read it back afterwards. The voice line is the *label-derived* branch (the live engine also applies gag/orgasm/timing overrides), so pair it with `SampleCategory` to confirm a folder actually resolves.

`AuditVoicePack` picks the female or male category list from the slot id's first letter (`F…` → female, otherwise male). With AudioUtil **0.9.4+** it also attributes every resolving category to the slot that actually supplies it — `<- backfill from F0` lines plus an `(n in-pack, m backfilled)` summary — so a pack that only *appears* healthy because everything backfills from the stock moans is visible at a glance.

## Nothing happens at all

1. **Is `SLOVE.esp` enabled?** `SLOVE_Test DumpState` prints `esp loaded=`. If it's `False`, the plugin isn't active.
2. **Is AudioUtil installed and loading?** If `SKSE\AudioUtil.log` doesn't exist, the DLL never loaded — check `skse64.log` for why (usually a game-version or Address Library mismatch). SLO VE fails *open*: without the DLL every setting falls back to its default and nothing plays.
3. **Are you launching through SKSE?**
4. **Is `SLOVE.dll` loading?** SLO VE's scripts need it on every scene (it classifies the scene labels). `slovetest dump` prints `SLOVE.dll loaded=`, and `SLOVE.0.log` says `SLOVE.dll is not loaded` at every load when it is missing. If `SKSE\SLOVE.log` does not exist, check `skse64.log` for why, the same as for AudioUtil. Reinstalling SLO VE puts the DLL back (it is in the installer's core files).
5. **Did the quest start?** SLO VE's quest is start-game-enabled and ships `Seq\SLOVE.seq`. On an existing save give it a few seconds after load. If the SEQ file is missing from your install, the quest won't auto-start.
6. **Is full Hentairim p+ *driving* at the same time?** SLO VE is a standalone port of Hentairim's voice/face system, so letting both drive at once makes them fight over the same actors. You don't have to uninstall Hentairim, though: keep it for its animation **tag database** with its IVDT / expression / SFX / resistance modules switched **off**, and let SLO VE take over. See [Using with Hentairim & PPA](hentairim-and-ppa.md).
7. **Is it an NPC-only scene that never got adopted?** NPC-only scenes *are* processed since 0.5.x (`enablenpcscenes = 1`, the default). But an NPC scene is still skipped if it's farther than `npcscenedistance` (≈2048 units) from the player, if `maxnpcscenes` concurrent NPC scenes are already running, or if `enablenpcscenes = 0`. See [NPC-only scenes](config/slove.md#npc-only-scenes).

## Doubled voices, or the mouth twitching between two expressions

SLO VE silences SexLab's own **moans** for scene actors automatically (the
`director.suppresssexlabvoice` toggle, on by default), so you should not hear two
voices. If you still do — or the face jitters as both mods write an expression — two
things can cause it:

- **SexLab's facial expressions are still on.** SLO VE drives the face itself, so the
  two stack. In the **SexLab MCM**, disable SexLab's **facial expressions**. See
  [Getting Started](getting-started.md#installation).
- **You turned moan suppression off** (`director.suppresssexlabvoice = 0`), or SLO VE
  isn't adopting the scene (see *Nothing happens at all* above). Leave the toggle at `1`,
  or disable SexLab's **voices/moans** in the SexLab MCM as a fallback.

Suppression is per-scene and self-restoring: SexLab's own moans return automatically in
any scene SLO VE doesn't drive.

## A moan cuts a spoken line short

A line that is still playing is meant to win: the next line from the same speaker
is skipped, not played over it. Two things break that:

- **AudioUtil's own `AudioUtil.toml` is the one in effect.** It ships
  `voice_no_interrupt = false`, so every new line cuts the playing one. SLO VE's copy
  sets it `true`, but only wins when SLO VE is installed **after** AudioUtil (below it
  in MO2's left pane). The rest of SLO VE's AudioUtil globals go with it: lipsync
  block categories, gag and tongue detection, distance attenuation. Since 0.7.7 SLO VE
  says so in the console once per session when it finds the wrong file in effect.
- **The partner's climax** (fixed in 0.7.7). His cry and the player's reaction to it
  ducked the player's moan group to silence, which took her spoken line with it. Only
  her own climax cry does that now; her reaction waits for the line, up to 4 s, then
  is skipped.

What still ends a line early, by design: the scene ending (moan groups stop at
once, climax groups after 6 s), a mute from another mod, and the player's own
climax cry.

## Nobody is talking

Work down the resolution chain:

1. `SLOVE_Test DumpState` — does the player have a slot? An **empty** slot line means the routing config never loaded.
2. **Check the TOML conflict winner.** The most common cause of an empty slot is AudioUtil's SFW-neutral `AudioUtil.toml` winning over SLO VE's. SLO VE must sit **below** AudioUtil in MO2's left pane. `AudioUtil.log` will show zero slots parsed.
3. `au reload` then read `AudioUtil.log` — a parse error names the file and line. A file that fails to parse is skipped entirely.
4. `SLOVE_Test AuditVoicePack F1` — if everything is `MISSING`, the slot resolved but its audio didn't.
5. **Is `voice.enablevoice`/`director.enablevoice` on?** `DumpState` prints them.
6. **Volume:** `voice.pcvolume` / `voice.partnervolume` in `SLOVE.toml`, and `[groups]` startup levels.

## No voices after updating an older install (IVDT → SLOVE folder rename)

!!! warning "Moved your own voice packs by hand? They need to move too."
    In **0.4.0** SLO VE's bundled voice folder was renamed
    `Data\Sound\fx\IVDT\…` → `Data\Sound\fx\SLOVE\…`. The bundled audio and any
    NPC pack installed through its **own** FOMOD/overlay update themselves — but a
    pack **you dropped in by hand** under the old `IVDT` path is now orphaned. The
    usual casualty is the **player pack at `Sound\fx\IVDT\F1`**, which leaves the
    PC on the stock moans (`AudioUtil.log` shows `Slot F1: 0 category folders…`).

    **Fix:** move your hand-placed folders from `Data\Sound\fx\IVDT\…` to the
    matching `Data\Sound\fx\SLOVE\…` — e.g. `…\IVDT\F1` → `…\SLOVE\F1`,
    `…\IVDT\M3` → `…\SLOVE\M3`. Then run `au reload` or restart. The empty
    `Sound\fx\IVDT` can be deleted afterwards.

## A voice pack I installed isn't playing

**First, read `AudioUtil.log`.** Since AudioUtil 0.9.2 it reports the outcome of every pack slot on load — one line usually names the problem faster than the console commands can:

- `Slot F1: 27 category folders scanned under Data\Sound\fx\SLOVE\F1` — the pack **was** picked up. If the count looks low for the pack, some folders are mis-named and fall back to the stock moans one category at a time.
- `Slot F1: 0 category folders under … — folder exists but has no <Category> subfolders` — the pack landed in the wrong place, so the slot silently falls back to the stock `F0` moans (which is why audio still plays but the pack never does). Almost always an **extra nesting level** (`…\F1\F1\…` or `…\F1\<PackName>\…`), **non-standard folder names**, or **BSA-packed audio** a folder scan can't see.
- `Slot F2: has audio but nothing routes to it` — the pack installed fine, but **no actor can reach the slot**. You dropped a follower pack into `F2`/`F3`/`F4` and never routed anyone: pin an NPC in `[npc_overrides]` or map a voicetype in `[voicetype_map]` (see [Give a follower her own voice](packs/female.md#give-a-follower-or-partner-her-own-voice)).

If those lines look healthy and you still hear nothing, work the console commands:

1. Are the WAVs **loose** — not inside a BSA? Folder scans cannot see into archives.
2. Are they at exactly `Data\Sound\fx\SLOVE\F1\<Category>\*.wav`? A pack that installs one level too deep (`…\F1\F1\…`) scans as nothing.
3. `au reload` — a fresh install needs a rescan (or a game restart).
4. `SLOVE_Test AuditVoicePack F1` — a healthy pack reports a high `n/71`, because missing categories backfill from the stock moans. **All** missing means the path is wrong. With AudioUtil **0.9.4+** the summary splits into `(n in-pack, m backfilled)` — **`0 in-pack` is the smoking gun** for "audio plays but it's never the pack": the pack folders aren't being scanned (wrong path / nesting) or the slot lost its pack config (e.g. a Variation-B pack whose `SLOVE_zpack_*.toml` was deleted, so the B folder names never match).
5. `SLOVE_Test SampleCategory F1 Orgasm` — `handle=0` = nothing resolved for that category.
6. Did an update overwrite your `config\SLOVE_*.toml` edits? Move them into [your own overlay](packs/female.md#keeping-your-edits-across-updates).

## The wrong actor has the wrong voice

- `[npc_overrides]` beats voicetype and race — check nothing is pinning them.
- For an **ESL-flagged** plugin the form-id key uses the **last 3 hex digits**, not the 8 digits the console shows.
- `[race_map]` is substring-matched, longest hint first — a broad hint can swallow a narrow one you expected to match.
- `pc_female_slot`/`pc_male_slot` are **reserved**: no NPC can ever resolve to them. If you routed an NPC to `F1`, that's why she isn't using it.
- Set `log_level = "debug"` and read the resolution lines in `AudioUtil.log`.

**A creature partner repeats the male climax cry** every few seconds, a werewolf
growling like a man: two causes, both fixed in SLO VE 0.7.9 with AudioUtil 0.9.32 (update both).
An NPC who transforms keeps the human voice type of his NPC record, and AudioUtil
used to route by voice type before race, so the werewolf landed on a male pack
(0.9.32 tries the race hint first in beast form);
and SLO VE's shared male fallback table sent a missing `Breathing` to `Orgasm`, so
every breath on the creature cadence was a climax cry. With `[director] printdebug = 1` the
route reads `Play 'breathing' actor=... slot=M4 ... -> ...\Orgasm\02.wav` in
`Logs\Script\User\SLOVE.0.log`; after the fix it is `slot=C1` and a `Breathing` file.

## Mouths don't move

- Lipsync needs a **loose PCM wav**. BSA-packed and compressed audio plays without mouth movement — this is expected for creature slots.
- **Mfg Fix NG** is a hard requirement for every face write.
- The category may be in `[lipsync] block_categories` — `Orgasm` and the two blowjob-action categories deliberately don't move the mouth.
- A **gagged** actor has lipsync suppressed by design (the device owns the mouth).
- While the **climax face, an MFEE ahegao or a tongue holds the mouth**, lines play without lipsync so they can't fight the expression. The broken face on its own (eyes and brows) does not: a broken actor's mouth follows her lines.
- SexLab Survival's ahegao takes the mouth over while it's active.
- **Authored `.lip` files look like plain loudness lipsync in a scene** but right with
  `autest lipref` outside one: SLO VE's face writes leave Mfg Fix NG's per-actor slide
  speed on the actor, and the slide filters AudioUtil's mouth writes too. Lower
  `expressions.smoothspeed` (`0.1`). Also make sure `use_lip_files = true` sits in the
  `AudioUtil.toml` that wins the file conflict, which is SLO VE's copy.

## Faces don't move

- **Mfg Fix NG** (MfgConsoleFunc/Ext) must be installed and winning its file conflicts.
- Check `director.enableexpressions` plus the per-class gates (`enablepcexpression`, `enablemalenpcexpression`, `enablefemalenpcexpression`).
- Creatures without facegen are skipped.
- A mask covering the face is detected and respected (`Masks.json`).

## Faces stuck open, deformed, or a tongue through a closed mouth

A face that stays disfigured after a scene — a mouth that won't close, teeth pushing
through the lips, a tongue poking out of a closed chin — is stuck facial **state**, not a
broken mesh.

**Quick repair:** `slovetest facefix` (needs ConsoleUtil Extended). It stops lipsync,
resets MFG/MFEE and removes any leftover tongue armor, for the player and the actor under
the crosshair — aim at the NPC before opening the console. A save + load also clears stuck
phonemes, but **not** a still-worn tongue armor.

Causes, most common first:

1. **Mfg Fix NG missing, outdated, or losing its file conflicts.** Every SLO VE face
   write *and* the scene-end reset go through it. The nastiest case is the **old
   (non-NG) Mfg Fix**: mouths still move (AudioUtil's lipsync is native), but faces are
   never driven or reset, so every scene leaves residue. SLO VE probes this on every
   game load — look for the `Mfg Fix NG` line in `SLOVE.0.log`, and a one-time console
   warning at the first scene.
2. **SexLab's own facial expressions still enabled.** SLO VE drives the face itself;
   both together stack and deform (see
   [Doubled voices](#doubled-voices-or-the-mouth-twitching-between-two-expressions)).
   Disable facial expressions in the SexLab MCM.
3. **A leftover tongue armor.** SLO VE's tongue items have no name, so look in the
   console: click the actor, `showinventory`, and look for ids ending in `813` to `81C`.
   NPC-only scenes used to leak the tongue into NPC inventories, where the outfit AI
   would re-equip it later with a closed mouth. That was fixed in 0.6.12, and on any
   version `slovetest facefix` removes it. A tongue another mod put on stays: see
   [Two tongues at once](#two-tongues-at-once).
4. **Another face/ahegao mod owns the same channels.** SexLab Survival's ahegao is
   *meant* to persist past the scene end (SLS clears it itself, on its own schedule).
   For mods that signal ahegao by a worn item or a StorageUtil key there are yields —
   [`ahegaoitems` / `ahegaostoragekeys`](config/slove.md#expressions) — but two writers
   with no yield between them will fight and deform.

## Two tongues at once

SLO VE's ten tongues all sit on the mouth slot (44), so it can never put two of its
own on one actor. A second tongue has one of three causes:

1. **Another mod's tongue.** Most tongue mods use Fill Her Up's ten tongues or copies
   of them, on slot 55, so theirs hangs beside SLO VE's instead of replacing it. SLO VE
   only recognises its own ten. It steps aside for another mod's tongue only when that
   mod tells it, through one of the yields below. An MFEE tongue another mod paints
   (MFEE's tongue-out, or either of its two ahegao expressions, which have a tongue)
   is different: since 0.7.17 SLO VE sees it, keeps its own tongue off while it is
   painted, and takes its own off if one appears. `printdebug` says
   `leaving ours off` / `retracting ours`.
2. **SLO VE's MFEE ahegao beside another mod's tongue.** With MFEE installed, SLO VE
   paints MFEE's ahegao expression on a vanilla-race actor who is broken or under a
   huge partner, and that expression has a tongue of its own. SLO VE leaves it off
   while its own tongue is worn, but not while another mod's is. Since 0.7.17 it also
   takes it off while it yields the face, so only a tongue SLO VE is not told about
   still gets this second one.
3. **One tongue armor matching the actor's race twice.** Each tongue lists one Armor
   Addon per race group: standard, Khajiit, Argonian, and with the UBE option, UBE.
   A race that ends up in two of them shows two meshes. That looks the same every
   time, and only on that race.

**Which one is it?** While both tongues show, run `slovetest facefix` (for an NPC,
aim at them before opening the console). It removes SLO VE's tongue armor and resets
every MFEE expression on the actor, another mod's included, and nothing else. A
tongue that stays is another mod's armor (cause 1, or cause 2 when an ahegao face
went with the other). If both go, either SLO VE's tongue was beside an MFEE
expression (cause 1 or 2), or SLO VE's tongue showed twice (cause 3), which looks the
same every time and only on that race. In a scene SLO VE may put its tongue back a
moment later, which is fine. With `[expressions] printdebug = 1`, `SLOVE.0.log` says
`AddTongue: Equipping` when SLO VE shows its tongue, `leaving ours off` or
`retracting ours` when another mod's MFEE tongue keeps it off, and
`pausing expressions` when it yields the face to another mod.

### Mods that put tongues on

| Mod | What it does | What to do |
|---|---|---|
| **Hentairim p+** with its expressions on | Equips Fill Her Up's tongues itself, and drives the whole face | Turn its expressions off: [the recipe](hentairim-and-ppa.md#the-recipe-disable-hentairims-engines). |
| **IVDT Hentai Edition** (the old classic IVDT) | Replaces SexLab's own `sslActorAlias` script and equips Fill Her Up's tongues from inside it | Uninstall it. It is the engine SLO VE replaces. |
| **Fill Her Up** (`sr_FillHerUp.esp`, Baka Edition too) | MCM option *TongueWhenExpelCum*: when she expels cum, a 40% roll puts one of its tongues on. SLO VE does not see it. | Turn the option off, or list its tongues in `ahegaoitems` (below). |
| **Ahegao** by Artsick (`AhegaoTongues.esp`) | Through the whole scene it paints its own face on a timer and now and then puts a slot-55 tongue on, setting the `TongueOn` key while the tongue is out | Handled while `ahegaostoragekeys` holds `TongueOn` (the default): SLO VE takes its tongue off and pauses its face. It ships copies of classic SexLab's `sslBaseExpression` and `sslBaseVoice`; on SexLab P+ those two files must not win over P+'s own. |
| **SexLab Survival** | Its ahegao can put an SLS tongue on the player (per face in its `AhegaoFaces.json`), and so does *Stick out tongue* in the all-in-one key menu | Handled: SLO VE yields to SLS's ahegao, and SLS's tongue counts as a gag, which keeps SLO VE's tongue off. The gag part needs SLO VE's `AudioUtil.toml` to win the file conflict (see [A moan cuts a spoken line short](#a-moan-cuts-a-spoken-line-short)). |

To make SLO VE step aside whenever one of Fill Her Up's tongues is worn (whoever put
it on, Hentairim's included), list them in [`SLOVE.toml`](config/slove.md#expressions):

```toml
[expressions]
ahegaoitems = "sr_FillHerUp.esp|0263B2, sr_FillHerUp.esp|0263B3, sr_FillHerUp.esp|0263B4, sr_FillHerUp.esp|0263B5, sr_FillHerUp.esp|0263B6, sr_FillHerUp.esp|0263B7, sr_FillHerUp.esp|0263B8, sr_FillHerUp.esp|0263B9, sr_FillHerUp.esp|0263BA, sr_FillHerUp.esp|0263BB"
```

While one is worn, SLO VE leaves that actor's face to the other mod as well, not just
the mouth.

### SLO VE's MFEE ahegao (cause 2)

SLO VE takes its MFEE ahegao off while it yields the face, so a tongue it is told
about (the `ahegaoitems` line above, the `TongueOn` key, SLS) needs nothing more. If
MFEE is installed and a mod above puts on tongues SLO VE is not told about, set
`[expressions] enableahegao = 0`. That turns off the huge-partner ahegao and the MFEE
ahegao expression, the one that has its own tongue. A broken actor still gets the
broken face, just without that expression on top.

On Erin and Elin that setting does not reach the MFEE ahegao: it is switched by
`enablemfeeahegao` in `SKSE\Plugins\StorageUtilData\SLOVE\ErinMFEEConfig.json`, which
ships off (`0`).

### The same tongue twice on one race (cause 3)

Something added races to SLO VE's tongue Armor Addons. In xEdit, the `SLOVE_TongueAA`
records should be changed by `SLOVE.esp` alone. `SLOVE_UBE_Support.esp` changes the ten
tongue armors, never their addons. Two ways this happens:

- **A `SLOVE_UBE_Support.esp` from 0.6.27 or older** that an install merged over
  instead of replacing. That version changed the addons, and since 0.7.1 it puts
  Khajiit and Argonians on two of them. Reinstall SLO VE with the UBE option, or
  delete the file if you don't use UBE.
- **A patcher's output that adds races to armor addons it didn't create.** The
  *UBE Armor Race Patcher* DLL does this to the standard tongue too, but there the UBE
  addon outranks the standard one, so it is not a cause.

!!! note "Not a second tongue"
    On a Khajiit or an Argonian the tongue shows below the jaw for a moment as the mouth
    opens and closes. That is how the beast tongues are fitted, see
    [Khajiit and Argonians](config/slove.md#expressions).

## SFX are wrong or missing

- `sfx.enable = 1`? `sfx.volume` above zero?
- **On SexLab P+ older than 2.19 there is no contact data at all**: thrust sounds are paced from the scene labels, the insertion / kiss / oral one-shots stay off, and the tongue is timed by the stage tags alone (the pull-out gape and the insertion trauma still work, from the labels). `SLOVE.0.log` says so once per load (`has no contact-detection API`), and `slovetest dump` prints `contact detection (SexLab P+ 2.19+)=false`. Updating SexLab P+ is the fix.
- Thrust-paced sounds need speed data from SLPP interactions (SexLab P+ 2.19+). A penetration stage where SexLab reports no contact plays **no** thrust sounds while `sfx.usevelocity = 1`; set it to `0` to pace them from the scene labels instead. `sfx.printdebug = 1` shows what it's getting.
- **Two sets of thrust sounds at once?** Accurate Penetration plays its own, and SLO VE times its own off PPA's depth. Keep one: see [Hentairim & PPA](hentairim-and-ppa.md#thrust-sounds).
- **Don't** reach for `useadaptivevelocity` first; it's the heaviest path in the mod and needs `timestosearch > 0` as well.
- Gape one-shots need Accurate Penetration (`slovetest dump`: `Accurate Penetration connected=True`). The four `gape*` thresholds are unitless: calibrate them from the `printdebug` pull-out line in your own scenes.

## The in-game settings menu is missing or does not save

The **SLO VE** pages in the Mod Control Panel need SKSE Menu Framework. If the entry is not there, or a change does not stick, `SKSE\SLOVE.log` says why. The menu's own page lists every message and what to do: [In-game settings menu](config/menu.md#if-something-is-wrong). The rest of SLO VE does not depend on the menu (it does depend on `SLOVE.dll` itself, which also carries the menu).

## Reporting a problem

Attach both logs:

- `Documents\My Games\Skyrim Special Edition\Logs\Script\User\SLOVE.0.log`
- `Documents\My Games\Skyrim Special Edition\SKSE\AudioUtil.log`

plus your load order and the output of `SLOVE_Test DumpState`. If it's a voice-resolution problem, set `log_level = "debug"`, reproduce, and send the `AudioUtil.log` from that run.
