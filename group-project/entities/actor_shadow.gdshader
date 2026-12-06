shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled;

#include "res://common/shaders/iso_stretch.gdshaderinc"

void vertex() {
	POSITION = iso_clip(VIEW_MATRIX, PROJECTION_MATRIX, (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz, IN_SHADOW_PASS);
}

void fragment() {
	float radius = length(UV * 2.0 - 1.0);
	ALBEDO = vec3(0.0);
	ALPHA = 0.52 * (1.0 - smoothstep(0.24, 1.0, radius));
}
