# Old prison tileset and props

The CraftPix old-prison pack, mirrored out of the team Drive folder
`1BEd5fuJCwu7sNA51jTnBqrlJIQBT10_-`. 150 PNGs, one reference GIF and the artist's two
notes files, kept as `PACK_NOTES.txt`.

Cells are 32px, which is `IsoMetrics.TILE_PX`: `tile_guide.png` is 160x160, five cells
square, and each of the fifty cut-out barrels in `props/barrels/` is 32x64 -- one cell
wide and two tall. Anything built from this pack can take the grid for granted. The
sheets themselves are not all multiples of 32 (15 of the 150 are not), so cut frames
against each sheet rather than against the grid.

## Names

Drive names carried spaces, capitals and sentence-long notes, none of which survive
contact with a `res://` path, so every file was slugified: lowercase, underscores, and
the barrels zero-padded so they sort the way they are numbered. `MANIFEST.tsv` maps every
repo path back to its Drive path, so a filename in a chat message or a Drive comment can
still be found here.

Four names were shortened by hand rather than slugified, because the slug would have been
a sentence. Their notes live here instead:

- `props/magic_flame_flickering_light.png` -- composite with the Overlay blend mode.
- `props/magic_flame_particles.png` and `props/magic_flame_particles_96x96_8_frames.png`
  -- draw above the flame's light, not under it.
- `props/rolling_trunk_trap/rolling_trunk_style{1,2}_leaving_open_hatch.png` -- the trunk
  emerging from a hatch that is already open.

## Licence

CraftPix, under https://craftpix.net/file-licenses/ -- the same licence as the archer
sprites. Redistribution of the raw files is restricted, so this stays inside the repo.
