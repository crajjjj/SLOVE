# Category Reference

Every category name the voice engines can request. These names are the **contract between SLO VE and your pack**: a pack supplies a folder per category, and the engine asks for them by name.

The authoritative lists live in `SLOVE_VoiceCategories.psc` (`AllFemaleCategories`, `AllMaleCategories`) and are what `SLOVE_Test.AuditVoicePack` checks against.

!!! tip "Names are normalised"
    `NearOrgasmNoises`, `Near Orgasm Noises` and `near orgasm noises` are the same key. The **On-disk folder** column below shows the conventional Hentairim/IVDT spelling; any spacing or casing works.

## How to read the tables

- **On-disk folder** — what a pack should name the folder. Where an [alias](../config/voices.md#category_aliases) redirects the category to a *differently named* folder, that folder is shown in **bold**.
- **If missing →** — the [category fallback](../config/voices.md#category_fallbacks) SLO VE's preset applies when the slot has no folder for this category. Blank means no fallback: if the slot (and its `fallback` slot) can't resolve it, the line doesn't play.

A pack does **not** need to supply every category. Whatever it lacks resolves through the fallback layer, and then through the slot's `fallback` slot — for `F1`/`F2`/`F3` that is SexLab's stock moans, so coverage is always complete.

## Female categories

79 categories. All 79 are requested for the player; a female NPC reaches 18 of them
(see [What NPCs Do and Don't Voice](npc-coverage.md) for which, and why).

### Greetings & affection

| Category | On-disk folder | If missing → |
|---|---|---|
| `GreetFamiliar` | Greet Familiar | |
| `GreetLover` | Greet Lover | Greet Familiar |
| `GreetLoadedFamiliar` | Greet Loaded Familiar | Greet Familiar |
| `MissMaleLover` | Miss Male Lover | Greet Familiar |
| `WantToBeLover` | Want To Be Lover | Greet Familiar |
| `RomanceMaleThane` | Romance Male Thane | Greet Familiar |
| `LoveyDovey` | Lovey Dovey | Satisfied |
| `AppreciatePartner` | Appreciate Partner | Satisfied |
| `Satisfied` | Satisfied | |

### Foreplay & lead-in

| Category | On-disk folder | If missing → |
|---|---|---|
| `SensitivePleasure` | Sensitive Pleasure | |
| `ForeplayIntense` | Foreplay Intense | |
| `ForeplaySoft` | Foreplay Soft | |
| `ReadyToGetGoing` | Ready To Get Going | |
| `ReadyToResume` | Ready To Resume | Ready To Get Going |

### Oral

| Category | On-disk folder | If missing → |
|---|---|---|
| `BlowjobRemarks` | Blowjob Remarks | |
| `BlowjobActionIntense` | Blowjob Action Intense | |
| `BlowjobActionSoft` | Blowjob Action Soft | |
| `AssToMouth` | Ass To Mouth | Blowjob Remarks |
| `Licking` | Licking | Blowjob Action, then Blowjob Action Soft |
| `LickingIntense` | Licking Intense | Licking, then Blowjob Action Intense |
| `LickingComments` | Licking Comments | Blowjob Comments, then Blowjob Remarks |
| `LickingForced` | Licking Forced | Blowjob Forced, then Blowjob Action Soft |
| `Rimjob` | Rimjob | Licking, then Blowjob Action Soft |
| `RimjobIntense` | Rimjob Intense | Rimjob, then Blowjob Action Intense |
| `RimjobComments` | Rimjob Comments | Licking Comments, then Blowjob Remarks |
| `RimjobForced` | Rimjob Forced | Licking Forced, then Blowjob Action Soft |

!!! note
    `BlowjobActionSoft` / `BlowjobActionIntense` / `Licking` / `LickingIntense` / `LickingForced` / `Rimjob` / `RimjobIntense` / `RimjobForced` are **oral SFX**, not vocalisation — they are in `[lipsync] block_categories`, so they never move the mouth. `LickingComments` / `RimjobComments` are spoken lines between licks, so they **do** lipsync.

!!! note "The `Licking*` pools"
    Played while the actor **performs cunnilingus** (the `CUN` oral label), mirroring the blowjob split: `Licking` (soft action), `LickingIntense` (intense stages), `LickingComments` (spoken remarks, same chance knob as blowjob comments), `LickingForced` (forced scene or the licker is the victim). The folder names are the **same in both pack layouts** (A or B). A pack missing a folder degrades in-pack first — an alias tries the closest folder the pack already has (shown first in *If missing →*), then the fallback tries the A/stock analog — so installs without the folders sound exactly as before these categories existed.

!!! note "The `Rimjob*` pools"
    Played while the actor **performs a rimjob**. There is no collision signal for a rim lick (the P+ detector geometry knows crotches, not anuses), so the trigger is authored data: an explicit per-actor `RIM` oral code, or a scene tagged `rimjob` / `rimming` / `anilingus` (Billyy's sets tag `rimjob`) while the licker carries a mouth-busy oral label (`CUN`, or the converted DB's `KIS` stand-in). Same forced/comments/intense/soft split as `Licking*`; missing folders degrade to the pack's `Licking*` pools first, then the A/stock analogs.

### Insertion & penetration

| Category | On-disk folder | If missing → |
|---|---|---|
| `InsertionGeneric` | Insertion Generic | |
| `InsertionAnalSlow` | Insertion Anal Slow | |
| `InsertionAnalExcited` | Insertion Anal Excited | Insertion Anal Slow |
| `PenetrativeGrunts` | Penetrative Grunts | |
| `PenetrativeCommentsIntense` | Penetrative Comments Intense | |
| `PenetrativeCommentsSoft` | Penetrative Comments Soft | |
| `OnTheAttack` | On The Attack | |
| `AssFlattering` | Ass Flattering | On The Attack |
| `IntenseAnal` | Intense Anal | |
| `BeforeGape` | Before Gape | Intense Anal |
| `AfterGape` | After Gape | |
| `AskForPacingBreak` | Ask For Pacing Break | Penetrative Comments Soft |
| `TeaseAnal` | Tease Anal | Tease Aggressive Partner |
| `AskForAnal` | Ask For Anal | Tease Aggressive Partner |

### Her orgasm

| Category | On-disk folder | If missing → |
|---|---|---|
| `NearOrgasmNoises` | Near Orgasm Noises | |
| `NearOrgasmExclamations` | Near Orgasm Exclamations | |
| `CumTogetherTease` | Cum Together Tease | |
| `MyTurnToCum` | My Turn To Cum | |
| `Orgasm` | Orgasm | |
| `AfterOrgasmArouse` | After Orgasm Arouse | |
| `AfterOrgasmExclamations` | After Orgasm Exclamations | |
| `AfterOrgasmRemarks` | After Orgasm Remarks | |
| `MadeMeCumSoMuch` | Made Me Cum So Much | After Orgasm Remarks |

!!! note
    `Orgasm` is in `[lipsync] block_categories`: while she climaxes, the **climax/ahegao face owns the mouth**, so the line plays without lipsync fighting the expression.

### Reacting to his orgasm

| Category | On-disk folder | If missing → |
|---|---|---|
| `MaleHalfwayIntense` | Male Halfway Intense | Male Close Notice |
| `MaleCloseAlready` | Male Close Already | |
| `MaleCloseNotice` | Male Close Notice | |
| `TeaseMaleCloseToOrgasmIntense` | **Male Close Tease Intense** | |
| `TeaseMaleCloseToOrgasmSoft` | **Male Close Tease Soft** | |
| `AskForVaginalCum` | Ask For Vaginal Cum | |
| `AskForAnalCum` | Ask For Anal Cum | |
| `AskForOralCum` | Ask For Oral Cum | |
| `PullOut` | Pull Out | |
| `MaleOrgasmOral` | Male Orgasm Oral | |
| `MaleOrgasmNonOral` | Male Orgasm Non Oral | |
| `SurprisedByMaleOrgasm` | Surprised By Male Orgasm | |
| `MaleOrgasmReactionIntense` | Male Orgasm Reaction Intense | |
| `MaleOrgasmReactionSoft` | Male Orgasm Reaction Soft | |
| `MaleOrgasmReactionLover` | Male Orgasm Reaction Lover | Male Orgasm Reaction Soft |
| `CameInAss` | Came In Ass | |
| `CameInMouth` | Came In Mouth | |
| `CameInPussy` | Came In Pussy | |

### Afterglow, mood & filler

| Category | On-disk folder | If missing → |
|---|---|---|
| `WantMore` | Want More | |
| `RefractoryPeriod` | Refractory Period | Want More |
| `NoticeMaleWantsMore` | Notice Male Wants More | |
| `BreathyIntense` | Breathy Intense | |
| `BreathySoft` | Breathy Soft | Breathy Intense |
| `Amused` | Amused | |
| `Unamused` | Unamused | |
| `UnamusedEnd` | Unamused End | |
| `InAwe` | In Awe | |
| `Oh` | Oh | |
| `TeaseAggressivePartner` | Tease Aggressive Partner | |
| `MCMSampleSounds` | **Orgasm** | |

## Male categories

15 categories, requested for male NPCs (and a male PC). A complete male pack ships the 11 folders that aren't aliases:

| Category | On-disk folder | Notes |
|---|---|---|
| `Aroused` | Aroused | |
| `Aggressive` | Aggressive | |
| `StrugglingEarly` | Struggling Early | |
| `StrugglingSubtle` | Struggling Subtle | |
| `StrugglingOvert` | Struggling Overt | falls back to **Struggling Early** if the pack lacks it |
| `AboutToCum` | About To Cum | |
| `Orgasm` | Orgasm | |
| `PostNutRemark` | Post Nut Remark | |
| `JokeAfterOrgasm` | Joke After Orgasm | |
| `JokeAroused` | **Joke After Orgasm** | alias — shares the same audio |
| `TeaseFemaleOrgasm` | **Tease Aggressive Partner** | alias |
| `AfterFemaleOrgasm` | **Post Nut Remark** | alias |
| `TeaseAggressivePartner` | Tease Aggressive Partner | |
| `LoveyDovey` | Lovey Dovey | |
| `MCMSampleSounds` | **Orgasm** | alias |

Plus one creature-only category:

| Category | Notes |
|---|---|
| `Breathing` | creature ambience, rolled through the scene. No fallback: a creature slot without it is silent between climaxes. |

!!! info "Aliases run *after* an exact folder match"
    A pack that *does* ship a `Struggling Overt` folder uses it; only packs without one hit the alias. Same for the other aliased names.

## Male-only scenes — `[male_only_remap]`

In a male-only scene the female voice engine keeps running, but its categories have to resolve against a **male** pack. Each female category is substituted with the closest male one. This layer applies to male slots only.

| Female category | → male category |
|---|---|
| `PenetrativeCommentsIntense` | Aggressive |
| `PenetrativeCommentsSoft` | Tease Aggressive Partner |
| `PenetrativeGrunts` | Aroused |
| `SensitivePleasure` | Struggling Subtle |
| `ForeplayIntense`, `ForeplaySoft` | Aroused |
| `InsertionGeneric` | Struggling Subtle |
| `InsertionAnalExcited`, `InsertionAnalSlow` | Struggling Subtle |
| `NearOrgasmNoises` | Struggling Subtle |
| `NearOrgasmExclamations` | Struggling Early |
| `BreathyIntense`, `BreathySoft` | Aroused |
| `LoveyDovey` | Lovey Dovey |
| `AfterOrgasmRemarks`, `AfterOrgasmExclamations` | Post Nut Remark |
| `AfterOrgasmArouse` | Joke After Orgasm |
| `MaleOrgasmOral`, `MaleOrgasmNonOral` | Orgasm |

The Papyrus layer (`SLOVE_VoiceCategories.MaleOnlyRemap`) does the same mapping ahead of time; the TOML table is the runtime safety net behind it, and the one you can edit.

## Variation-B packs

Everything above describes the **Variation-A** layout: the collapsed, camelCase-derived folder names the engine requests by default (`ForeplaySoft`, `NearOrgasmExclamations`, `Orgasm`, …). A pack opts into the **Variation-B** taxonomy by setting `variation = "B"` on its `[[slot]]` in the pack's own AudioUtil overlay (`SLOVE_zpack_<name>.toml`); an A pack simply omits that line. A B pack ships a **larger, more finely-partitioned** set of space-separated folders instead, and the engine automatically swaps to the B folder name when the speaking actor's slot is Variation B **and** the pack actually ships that folder (otherwise the line falls through to the A name / fallback chain).

> **Gotcha:** the console `voice` line prints the internal *label*, which is not always the folder. The clearest example is `FemaleOrgasm` — that is an internal label used to drive the orgasm face; the folder it plays from is `Orgasm` (A) or a `Male Orgasmed …` / `Ending …` folder (B). The debug line now also prints the resolved folder in parentheses (`… (folder Orgasm)`) so you can see the real folder.

The B folder names below are the exact on-disk folder names. The authoritative list is `SLOVE_VoiceCategories.AllFemaleVariationBCategories()` (70 names); the one exception is the optional `Ending Comments`, which it leaves out on purpose so an audit never reports it missing. A clean B pack drops any A names it doesn't use to the fallback chain, so audit a B slot with the slot id (below) — the B pass is automatic.

| Group | B folders |
|---|---|
| Ambient / filler | `Breathing`, `Breathing Intense`, `Panting`, `Panting Heavy`, `KneeJerk`, `KneeJerk Intense`, `Kissing` |
| Foreplay | `Foreplay BoobJob Comments`, `Foreplay Femdom Comments`, `Foreplay FootJob Comments`, `Foreplay Handjob Comments`, `Foreplay Tease Orgasm` |
| Oral / blowjob | `Blowjob Action`, `Blowjob Comments`, `Blowjob Comments Intense`, `Blowjob Forced`, `Blowjob Forced Comments`, `Licking`, `Licking Intense`, `Licking Comments`, `Licking Forced`, `Rimjob`, `Rimjob Intense`, `Rimjob Comments`, `Rimjob Forced` |
| Penetration — comments & grunts | `Stimulated Comments`, `Stimulated Victim Comments`, `Insertion Over The Top`, `Insertion Vaginal Comments`, `Insertion Anal Comments`, `Intense Transition Comments`, `Penetrating Comments`, `Penetrated Comments`, `Penetrated Comments Intense`, `Penetrated Comments Over The Top`, `Penetrated Comments Victim`, `Penetrated Comments Femdom`, `Penetrated Comments Femdom Intense`, `Penetrated Anal Comments Intense`, `Penetrated Double Comments`, `Penetrated Broken Comments`, `Penetrated Broken Comments Intense`, `Penetrated Grunt`, `Penetrated Grunt Intense`, `Penetrated Grunt Over The Top`, `Penetrated Grunt Victim`, `Penetrated Grunt Victim Intense`, `Penetrated Tell Male to Pull Out` |
| Her orgasm approaching | `Orgasm Soon Comments`, `Orgasm Soon Comments Intense`, `Broken Begging` |
| His orgasm approaching | `Male Orgasm Soon Ask For Anal Cum`, `Male Orgasm Soon Ask For Anal Cum Intense`, `Male Orgasm Soon Ask For Oral Cum`, `Male Orgasm Soon Ask For Vaginal Cum`, `Male Orgasm Soon Ask For Vaginal Cum Intense`, `Male Orgasm Soon Femdom` |
| He came inside | `Male Orgasmed Inside`, `Male Orgasmed Inside Femdom`, `Male Orgasmed Inside Intense`, `Male Orgasmed Inside Mouth`, `Male Orgasmed Inside Victim` |
| Scene endings | `Ending Broken`, `Ending Comments` (optional, no fallback), `Ending Orgasmed Inside Ass`, `Ending Orgasmed Inside Mouth`, `Ending Orgasmed Inside Pussy`, `Ending Victim Comments` |
| After orgasm | `After Orgasm Comments`, `After Orgasm Comments Intense` |

When some of these are asked for (0.7.11):

- **`KneeJerk` / `KneeJerk Intense`** also voice the moment penetration starts on a new stage (`Intense` with a huge partner or a double penetration), not only the reaction to his climax.
- **`Breathing`, `Panting`, `Penetrated Grunt`** are also her moan behind the partner's dirty talk. With her mouth on him it is `Blowjob Action`.
- **`Orgasm Soon Comments`** plays once per climax, and never while she sucks him.
- **`Male Orgasmed Inside ...`** and the **`Male Orgasm Soon ...`** folders play only for a partner with a penis (a male, a male creature, a schlonged futa), and the first group only when it landed in her.
- **`Insertion Anal Comments`** follows the measured hole when Accurate Penetration reports one, like the `place` fact on the same line.
- **`Penetrated Comments Victim`** and **`Penetrated Comments Victim Intense`** are also her remark as a victim when penetration starts or turns intense.

### Climax facts (`mine` / `theirs`)

A tagged (Variation-D) pack can split a folder by **whose** climax a line is about: a pool tagged `mine` or `theirs` plays only when the request carries that fact. Facts are the speaker's side, so on the partner's own line (his post-nut remark, his joke after his climax) `mine` is his climax. Every other line carries no climax fact, so a `mine` / `theirs` pool in another folder never plays.

| When | Folders it reaches (B layout) | Climax fact |
|---|---|---|
| Her climax cry, and the oral pool she comes into with her mouth busy | `Orgasm`, `Male Orgasmed Inside Mouth`, `Blowjob Action Intense`, `Licking Intense`, `Rimjob Intense` | `mine` (she is coming now) |
| Her climax is close | `Orgasm Soon Comments`, `Orgasm Soon Comments Intense` | `mine` |
| Her reaction after her climax | `After Orgasm Comments`, `After Orgasm Comments Intense` | `mine` |
| His climax is close | `Male Orgasm Soon ...`, `Foreplay Tease Orgasm`, `Penetrated Tell Male to Pull Out`, `Ready To Get Going` | `theirs` |
| His climax: her reaction | `KneeJerk`, `Insertion Over The Top`, `Male Orgasmed Inside ...`, `Penetrated Comments Victim`, `Amused` | `theirs` |
| His climax: his own cry and his joke after it | his own pack's `Orgasm`, `JokeAfterOrgasm` | `mine` |
| Scene end, her send-off after he came in her | `Ending Orgasmed Inside ...` (fall to `After Orgasm Comments`) | `theirs` |
| Scene end, her send-off when somebody came but he did not finish in her (outside, a woman partner) | `Ending Comments`, only if the speaker's slot (or a pack on its fallback chain) ships it; any other pack says nothing here (no category fallback) | the climax that started later: `mine` or `theirs` |
| Scene end, broken or victim | `Ending Broken`, `Ending Victim Comments` (both fall to `After Orgasm Comments`) | the climax of the scene that started later: `mine` if hers, `theirs` if a partner's (a tie is hers), none if nobody came |
| Scene end, his post-nut remark | his own pack's `PostNutRemark`, `TeaseAggressivePartner` | `mine` if he came, else `theirs` if she came |

A request carries ONE climax fact: AudioUtil keeps the first token of an axis and drops the rest, so there is no "both came" request and no `[mine theirs]` pool. When both came, the scene end sends the climax that started later (a partner who comes during her cry came later), except `Ending Orgasmed Inside ...`, which is always `theirs`.

Which scene-end line she says (layout B, after the chance roll below):

1. Broken or victim: `Ending Broken` / `Ending Victim Comments`, fact = the climax that started later; untagged lines if nobody came.
2. Otherwise his last climax landed in her: `Ending Orgasmed Inside ...`, `theirs`.
3. Otherwise somebody came: `Ending Comments` if the pack ships it (else nothing), fact = the climax that started later, a tie is hers.
4. Otherwise (nobody came): nothing.

The scene-end rows are one send-off per scene, and a chance roll (`voice.chancetocommentonnonintensestage`) decides whether she says it at all; broken and victim scenes take their own row before the cum-location one. The send-off waits while another line of hers is playing (her cry, her reaction to his climax) and is tried again on the next update of the ending stage; a scene that ends first ends without it. The layout-A endings (`AfterOrgasmExclamations`, `UnamusedEnd`, `MadeMeCumSoMuch`, `Amused`) send the same scene-end fact, so an A ending's `Amused` can carry `mine`; `Ending Comments` is layout B only.

`mine` therefore means four things: her climax close (`Orgasm Soon Comments`), happening (her cry, and the oral folders she comes into with her mouth busy), right after it (`After Orgasm Comments`), and at the scene end that hers was the climax that started last. The first two never share a folder. `Male Orgasmed Inside Mouth` sits in two rows because two different moments reach it: her own climax while her mouth is busy (`mine`), and his climax in her mouth (`theirs`). `Broken Begging` carries no climax fact even though it falls back to `Orgasm Soon Comments`: it is begging while broken, not a climax coming.

Writing lines for these pools:

- **At the scene end the facts mean "during this scene", not "just now".** She may have come on the first stage. Write scene-end `mine` / `theirs` lines so they are true at any point after the climax.
- **This includes the `mine` pool of `After Orgasm Comments`** unless the pack ships the `Ending ...` folders. `Ending Broken`, `Ending Victim Comments` and `Ending Orgasmed Inside ...` fall back to it, so in a pack without them its `mine` lines are heard right after her climax and at the scene end: no "just now" wording there. A pack that ships all of them keeps `After Orgasm Comments` strictly "just now".
- **Untagged `Ending Comments` lines must be true whoever came.** It plays when she came, when only a partner did (outside her, a woman partner), or both.
- **On her scene-end lines, `theirs` means a partner came: any partner.** A creature, a woman, another man in a group scene. Such a line must not mention cum or filling, and must not single out one man ("you came so fast"); only the `Ending Orgasmed Inside ...` folders know where it landed. The partner tag sent with it (`man`, `creature canine`, ...) names the main partner, not necessarily the one who came. Mid-scene, her `theirs` lines answer the climax that just happened, and on his lines `theirs` means she came.
- **No climax fact means SLO VE heard no orgasm, not that nobody came.** The facts come only from SexLab's per-actor orgasm event: classic SexLab with *Separate Orgasms* off sends none, and SexLab P+ with the Legacy climax type sends it only after the scene ended. There, scene-end requests carry neither fact and play the untagged lines.
- **Keep the untagged lines of `After Orgasm Comments` neutral.** Broken / victim endings and `Ending Orgasmed Inside ...` fall back to that folder, broken / victim even when nobody came, and an untagged line is always a candidate. A line about her own climax belongs in the `mine` pool.
- **Male packs: keep the untagged lines of `PostNutRemark` and `TeaseAggressivePartner` neutral.** When no voiced man came, the main partner still says them. A line about his own climax belongs in the `mine` pool.

The `_TEMPLATE Voicepack` (Variation-B by default) in the *SLOVE Packs* set ships this full folder tree empty, ready to fill; add the optional `Ending Comments` yourself if the pack wants that send-off.

## Auditing a pack

```
SLOVE_Test AuditVoicePack F1
```

Pass the **slot id** (`F1`, `M1`, `C1` …) — **not** the voice-pack folder name. Auditing a pack name (e.g. `Aika`) is the #1 confusion: the audit keys the female/male list off the slot id's first letter (`F…` → female, `M…`/`C…` → male/creature), so a pack name silently checked the 15 male names against a female pack and always reported `0/15`. That argument is now rejected with a hint instead.

It prints every category that does **not** resolve, then a summary like `SLOVE audit F1: 79/79 categories resolve`. A Variation-B slot gets a **second** pass over the B folders above. Resolution is checked **after** aliases, fallbacks and the slot's `fallback` chain — so `79/79` on a small pack means the backfill is working, not that the pack has 79 folders (the `in-pack` vs `backfilled` counts in the summary tell them apart).
