// The ring under the selected unit: a flat quad on the cell, drawn as a square ring that
// breathes. Everything animated is in the shader, so a selected unit costs no per-frame
// script and twenty of them would cost the same as one.
//
// Unshaded on purpose. The marker is a UI mark that happens to live in the world -- it
// says "this one", and a lighting pass that dimmed it in shadow would be saying something
// about the floor instead. It still goes through `iso_clip`: a marker that skipped the
// stretch would sit under the unit as an oval.
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, blend_add;

#include "res://common/shaders/iso_stretch.gdshaderinc"

uniform vec4 color : source_color = vec4(0.878, 0.698, 0.353, 1.0);
// Ring thickness as a fraction of the cell, measured in from the edge.
uniform float thickness : hint_range(0.02, 0.5) = 0.12;
// Fraction of the cell left clear at each corner, so the ring reads as four brackets
// rather than a box -- a closed box at this size looks like a tile, not a selection.
uniform float corner_gap : hint_range(0.0, 0.45) = 0.3;
uniform float pulse_hz = 1.2;
uniform float pulse_depth : hint_range(0.0, 1.0) = 0.35;

void vertex() {
	POSITION = iso_clip(VIEW_MATRIX, PROJECTION_MATRIX, (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz, IN_SHADOW_PASS);
}

void fragment() {
	// Distance from the nearest edge, on each axis independently, in cell fractions.
	vec2 edge = min(UV, 1.0 - UV);
	float on_border = step(min(edge.x, edge.y), thickness);
	// Blank the corners: a fragment near BOTH edges is a corner.
	float in_corner = step(max(edge.x, edge.y), corner_gap);
	float ring = on_border * (1.0 - in_corner);
	float pulse = 1.0 - pulse_depth * (0.5 + 0.5 * sin(TIME * pulse_hz * TAU));
	ALBEDO = color.rgb;
	ALPHA = color.a * ring * pulse;
}
