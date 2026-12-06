// Translucent cell highlights drawn over the grid (`GridOverlay`): move range, path
// preview, area preview, hovered cell. Colour comes from the mesh's vertex colours,
// one per highlighted cell.
//
// Goes through `iso_clip()` like every other world material, or the highlights would
// render squashed next to the stretched floor (see iso_stretch.gdshaderinc). Unshaded and
// depth-write free, so they never shadow or hide each other; later layers draw on top.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

#include "res://common/shaders/iso_stretch.gdshaderinc"

// Thin inner rim on each cell quad so individual tiles remain legible on dark floors.
uniform float border_width : hint_range(0.0, 0.25) = 0.045;
uniform float border_alpha_scale : hint_range(1.0, 3.0) = 1.65;

void vertex() {
	POSITION = iso_clip(VIEW_MATRIX, PROJECTION_MATRIX, (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz, IN_SHADOW_PASS);
}

void fragment() {
	vec2 edge = min(UV, 1.0 - UV);
	float on_border = step(min(edge.x, edge.y), border_width);
	ALBEDO = COLOR.rgb;
	ALPHA = mix(COLOR.a, min(0.95, COLOR.a * border_alpha_scale), on_border);
}
