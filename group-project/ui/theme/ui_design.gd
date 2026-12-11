class_name UiDesign
extends RefCounted
## The written-down half of the UI contract: the palette, the design font size, the frame
## border width, and the scale factor each UI surface is drawn at.
##
## There is no global pixel grid. Pixel art is overlaid at a factor chosen per surface, so
## two surfaces sitting next to each other may legitimately be at different factors --
## but it has to be a decision, which is what SURFACE_SCALE records. Anything drawing UI
## art reads its factor from here instead of hardcoding one.
##
## `game_theme.tres` is authored against these numbers; `ui/tests/theme_contract.gd`
## checks that it still agrees with them.

## Viewport the layout is designed against. Project stretch is canvas_items + keep +
## integer, so a wider window pillarboxes rather than revealing more of the 4:3 framing
## the camera contract (#17) fixed.
const DESIGN_SIZE := Vector2i(640, 480)

## Theme default font size: 1.5x the 8px GLYPH:STATE Micro was drawn at. The window scales in
## whole steps, and glyphs are drawn at the final screen size, so 12 lands on whole pixels
## when that step is even (the default 1280x960 is 2x: 24 screen px, 3 per glyph pixel) and
## uneven at 1x or 3x. The same goes for the title, at 18. Every control uses this one size.
const FONT_SIZE := 12

## Border width the frame art draws, in design pixels.
const FRAME_BORDER := 2

## Gap between the frame border and its contents, and between sibling controls.
const PAD := 4

## Content margin inside a panel. Larger than a button's, because the panel art's corners
## round over about 6px and text tucked into that curve reads as misaligned.
const PANEL_MARGIN := 8

## Content margin inside a button. Its corners round over about 3px.
const BUTTON_MARGIN := FRAME_BORDER + PAD

## 9-patch margins: how far in from each edge of the source rect the stretchable middle
## begins. Measured off the art's own corner radius.
const PANEL_PATCH := 8
const BUTTON_PATCH := 6

## Source size every NPC portrait is drawn at, in pixels. Square, and shared by all of
## them so the dialogue box's portrait frame is a fixed rect rather than one that resizes
## per speaker. It is deliberately unrelated to the 32px world tile: the dialogue box has
## its own scale factor, so the portrait only has to agree with the other portraits.
const PORTRAIT_SIZE := 64

## How far a pressed button's label drops, in design pixels, so it reads as depressed
## rather than merely recolored.
const PRESS_OFFSET := 1

## A surface that works its own factor out at runtime rather than taking one from here.
## Not a factor: multiplying by it would collapse the surface to nothing, so `scale_for()`
## refuses to hand it back as one.
const COMPUTED := -1

## Scale factor per UI surface. 1 means the surface is drawn at design pixels and the
## project's integer stretch does the upscaling.
const SURFACE_SCALE := {
	&"dialogue_box": 1,
	&"ability_bar": 1,
	&"unit_info": 1,
	&"turn_order": 1,
	&"tooltip": 1,
	&"menus": 1,
	## Dominic's dice overlay renders a 272x150 art target into a SubViewport and upscales
	## by the largest whole factor that fits, so its factor is computed, not fixed. Listed
	## here as the sanctioned exception rather than forced onto the others.
	&"dice_overlay": COMPUTED,
}

# -- Palette -------------------------------------------------------------------
# Tuned against the Epic RPG World old-prison art, which averages a dark navy.

## Behind everything; also the dialogue box's fill.
const INK := Color(0.0784, 0.0941, 0.1294)
## Panel interior.
const PANEL := Color(0.1137, 0.1412, 0.1882)
## Frame border, and the rule between a dialogue line and its choices.
const BORDER := Color(0.2902, 0.3373, 0.4078)
## Body text.
const TEXT := Color(0.8039, 0.8392, 0.8941)
## Secondary register inside a tooltip: labels, units, parenthetical figures.
const TEXT_DIM := Color(0.4902, 0.5412, 0.6196)
## Selection, focus, the current actor in the turn order, the choice-list cursor.
const ACCENT := Color(0.8784, 0.6980, 0.3529)
## Damage, low HP, an ability the command layer would refuse.
const DANGER := Color(0.7686, 0.3333, 0.2471)
## Healing, HP restored.
const GOOD := Color(0.3725, 0.6588, 0.4157)
## A greyed-out control's label.
const DISABLED := Color(0.3373, 0.3765, 0.4471)


## A `TextureRect` showing one region of a sheet at its own size. Three places were
## hand-rolling the same AtlasTexture-plus-TextureRect pair; this is that pair.
static func sprite(sheet: Texture2D, region: Rect2) -> TextureRect:
	var atlas := AtlasTexture.new()
	atlas.atlas = sheet
	atlas.region = region
	var rect := TextureRect.new()
	rect.texture = atlas
	rect.custom_minimum_size = region.size
	rect.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	return rect


## Scale factor for `surface`. A surface that is not in SURFACE_SCALE, or one that works
## its own factor out, is a caller mistake rather than a default: both complain and hand
## back 1, because a silent 0 scales the surface to nothing and a silent 1 for a misspelled
## key hides the fact that the factor was never decided.
static func scale_for(surface: StringName) -> int:
	var factor := int(SURFACE_SCALE.get(surface, COMPUTED))
	if not SURFACE_SCALE.has(surface):
		push_error("UiDesign: no scale recorded for surface '%s'" % surface)
		return 1
	if factor == COMPUTED:
		push_error("UiDesign: surface '%s' computes its own scale; do not read it here" % surface)
		return 1
	return factor
