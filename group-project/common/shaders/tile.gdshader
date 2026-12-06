// Flat grid tiles: one draw call for the whole floor, UVs into a tile atlas.
//
// Lighting is custom, not Godot's default Lambert: a fully lit texel renders at
// exactly its atlas colour (ATTENUATION == 1) plus the environment's flat ambient
// term, so the existing flat look stays close to the camera contract's
// colour-threshold checks outside of shadow. Only a texel that is actually occluded
// from the light darkens toward ambient-only, for basic cast shadows.
shader_type spatial;
render_mode cull_back, depth_draw_opaque, specular_disabled;

#include "res://common/shaders/iso_stretch.gdshaderinc"

uniform sampler2D atlas : source_color, filter_nearest, repeat_disable;

void vertex() {
	POSITION = iso_clip(VIEW_MATRIX, PROJECTION_MATRIX, (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz, IN_SHADOW_PASS);
}

void fragment() {
	ALBEDO = texture(atlas, UV).rgb;
}

void light() {
	// Engine multiplies accumulated DIFFUSE_LIGHT by ALBEDO on output; omit ALBEDO here to avoid squaring it.
	DIFFUSE_LIGHT += ATTENUATION;
}
