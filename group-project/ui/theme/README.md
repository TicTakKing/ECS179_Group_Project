# UI theme

`game_theme.tres` is the project-wide `Theme`, registered as `gui/theme/custom` in
`project.godot`, so every `Control` in every scene inherits it with no wiring. Nothing in a
scene sets a `theme_override_*` property — `ui/tests/theme_contract.gd` fails the build if
anything does. If a control needs to look different, it gets a theme *variation*
(`theme_type_variation`) added here, not an override added there.

`ui_design.gd` holds the numbers the theme is authored against: palette, design font size,
frame border width, press offset, and the scale factor each UI surface is drawn at. Read
from it rather than retyping a colour.

## Placeholder styleboxes

Every stylebox is a `StyleBoxFlat` standing in for the GUI pixel-art tileset that has not
landed yet. When it does, each one becomes a `StyleBoxTexture` with a `region_rect` per
frame piece, `axis_stretch_horizontal/vertical` set to tile on the edge pieces, and
`content_margin_*` left exactly as they are now — the margins already match the border
width the frame art implies, so the swap moves no layout. Panels stay `Panel` /
`PanelContainer` inheriting the frame from this file; never a hand-placed `NinePatchRect`
behind a control.

The dialogue box's detached corner brackets are the one frame that is not a 9-patch, so it
is not a stylebox here: `DialoguePanel` is only the dark fill, and the four L-shaped corner
pieces are placed by the box's own `Control`.

## Theme types

| Type | Base | What it is |
|---|---|---|
| `Panel`, `PanelContainer` | — | The standard framed panel |
| `Button` | — | `normal` / `hover` / `pressed` / `focus` / `disabled`, all five distinct. `focus` is a centreless accent border drawn over `normal`, because gamepad and keyboard navigation have no hover and must not look unfocused |
| `Figures` | `Label` | The numeric register inside a tooltip. Separated from prose by colour, not by size — there is one font size |
| `SpeakerName` | `Label` | The dialogue box's speaker tab |
| `DialoguePanel` | `PanelContainer` | Dialogue fill only, no border |
| `TooltipPanel`, `TooltipLabel` | — | Themed so even Godot's built-in tooltip is in-world; the custom tooltip scene uses the same entries |

## Font

Still the engine fallback. The selected `.otf` is not in the repo yet. When it arrives,
import it with antialiasing off, hinting off, `subpixel_positioning` disabled and
`multichannel_signed_distance_field` off, then set it as this theme's `default_font` and
set `default_font_size` to its design size. Fractional sizes are what break a pixel font;
whole multiples are fine. Scale text by scaling the control, never by asking for an
in-between size.
