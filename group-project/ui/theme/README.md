# UI theme

`game_theme.tres` is the project-wide `Theme`, registered as `gui/theme/custom` in
`project.godot`, so every `Control` in every scene inherits it with no wiring. Nothing in a
scene sets a `theme_override_*` property — `ui/tests/theme_contract.gd` fails the build if
anything does. If a control needs to look different, it gets a theme *variation*
(`theme_type_variation`) added here, not an override added there.

`ui_design.gd` holds the numbers the theme is authored against: palette, design font size,
frame border width, press offset, and the scale factor each UI surface is drawn at. Read
from it rather than retyping a colour.

## Before anything loads

This theme is `gui/theme/custom`, so it loads on every run, and it pulls a texture and a
font. On a checkout with no `.godot/` yet, both are unimported and the theme fails to load
— you get an unstyled UI and a wall of errors, or a hang. Run
`Godot --headless --path group-project --editor --quit` once first. See `tests/TESTING.md`.

## The frames

Every stylebox is a 9-patch cut out of `common/assets/ui/combat_ui.png`, Macie's GUI sheet.
Panels and buttons inherit theirs from here, so a control never needs a `NinePatchRect`
placed behind it. Regions, measured off the sheet:

| Stylebox | Region | Patch margin |
|---|---|---|
| `panel_frame` (`Panel`, `PanelContainer`) | `32, 48, 48, 48` | 8 |
| `tooltip_panel` (`TooltipPanel`) | `336, 48, 48, 48` | 8 |
| `btn_normal` | `144, 48, 48, 48` | 6 |
| `btn_hover` / `btn_focus` | `208, 48, 48, 48` | 6 |
| `btn_pressed` | `272, 48, 48, 48` | 6 |
| `btn_disabled` | `144, 48, 48, 48`, modulated down | 6 |
| `end_turn_*` (`EndTurnButton`) | `400 / 464 / 528, 48, 48, 32` | 6 |

The patch margins are the art's own corner radius: the panel rounds over about 6px and the
buttons about 3, so stretching a corner past that visibly ovals it. The contract test
holds both the patch margins and the content margins, and fails if a stylebox stops naming
a region.

The panel fill is translucent (alpha 202), which is deliberate — a combat panel shows the
fight through it. Do not "fix" it to opaque.

`focus` reuses the hover art. Hover and focus mean the same thing — this is the one you are
on — and a gamepad or keyboard user never produces a hover, so they must not be told apart.

`btn_disabled` is the normal art with `modulate_color` pulled down, because the sheet has
no disabled state. Ask Macie for one if it reads badly.

Still unused from the sheet: the 16x16 turn-status icons, the three hover-state circles,
and the 32x32 dashed grid selector. They are in SPEC.

The dialogue and pause sheets are not here: those screens are vijit's (PR #33) and draw
themselves from his own copies under `ui/assets/`. His sheet files are byte-identical to
the ones that were here; only the paths differ. When #33 lands on `dev`, this theme should
point at `ui/assets/combat_sheet.png` and `ui/assets/fonts/simplified_gothic.otf` and the
copies under `common/assets/` should go, so the project holds one of each.

The regions above were measured independently of his and came out the same, which is worth
knowing before anyone "fixes" one set to match the other.

## Theme types

| Type | Base | What it is |
|---|---|---|
| `Panel`, `PanelContainer` | — | The standard framed panel |
| `Button` | — | `normal` / `hover` / `pressed` / `focus` / `disabled`, all five distinct. `focus` is a centreless accent border drawn over `normal`, because gamepad and keyboard navigation have no hover and must not look unfocused |
| `Figures` | `Label` | The numeric register inside a tooltip. Separated from prose by colour, not by size — there is one font size |
| `TooltipPanel`, `TooltipLabel` | — | Themed so even Godot's built-in tooltip is in-world; the custom tooltip scene uses the same entries |

## Font

CraftPix Simplified Gothic, `common/assets/fonts/simplified_gothic.otf`, at a design size
of 16. Antialiasing, hinting and subpixel positioning are all off and MSDF is off — each
of them puts a pixel font between pixels — but none of that is set on the file: it comes
from `importer_defaults/font_data_dynamic` in `project.godot`, so every font added later
gets it without anyone remembering. The same applies to textures through
`importer_defaults/texture`.

Fractional sizes are what break a pixel font; whole multiples are fine. Scale text by
scaling the control, never by asking for an in-between size.
