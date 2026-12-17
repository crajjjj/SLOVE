# SLO VE SLATE Tags (optional FOMOD option)

This folder is the **staging source** for the FOMOD's *Animation Tags -> SLO VE
SLATE Tags* option. `scripts\build.ps1` copies the `SKSE\` tree into
`Release\FOMOD\SLATETags\` (this README stays out of the install).

## What it is

`SKSE\Plugins\SLATE\SLATE_ActionLog - SLOVE merged.json` is the one action log
of **SLO VE SLATE Tags 1.2.1**, the Hentairim-convention stage and position
labels (`1ASVP`, `5AENO`), stage sound codes and scene tags SLO VE reads, for
about 3,900 animations. The same file ships on its own as
`SLOVE_SLATE_Tags_v<version>.zip` on SLO VE's LoversLab page.

- **Classic SexLab:** SLATE imports it from `SKSE\Plugins\SLATE` (its MCM).
- **SexLab P+:** slsbPatcher reads it from the same folder and patches the
  scene registries.

Credit: tag data by ShimizuModding (the Hentairim tag database) and Bigglsby
(Updated Hentairim Tags); the merge into one log by BabyImpala.

## Where it comes from

A byte-exact copy of the tags staging folder, `SLOVE Packs\SLOVE SLATE Tags\`
beside this repository (the source of truth; override with `SLOVE_SLATE_TAGS`).
`.gitattributes` keeps the bytes exact. When that folder exists, `build.ps1`
warns if its log differs from this one.

To refresh after a new tags release: copy the json over this one, update the
version above, and rebuild.
