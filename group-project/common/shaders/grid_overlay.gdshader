// Translucent cell highlights drawn over the grid (`GridOverlay`): move range, paths, area
// previews. Colour comes from the mesh's vertex colours, one per highlighted cell.
//
// Goes through `iso_clip()` like every other world material, or the highlights would
// render squashed next to the stretched floor (see iso_stretch.gdshaderinc). Unshaded and
// depth-write free, so they never shadow or hide each other; later quads draw on top.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

#include "res://common/shaders/iso_stretch.gdshaderinc"

void vertex() {
	POSITION = iso_clip(VIEW_MATRIX, PROJECTION_MATRIX, (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a;
}
