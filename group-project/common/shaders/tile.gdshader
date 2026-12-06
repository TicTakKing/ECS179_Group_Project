// Grid tiles: one draw call for the whole floor and wall risers, UVs into a tile atlas.
//
// Uses shaped N.L + LIGHT_COLOR accumulation, subtle Blinn specular, and raymarched
// torch/fog lighting from lighting.gdshaderinc, while keeping iso_clip() intact.
shader_type spatial;
render_mode cull_back, depth_draw_opaque;

#include "res://common/shaders/iso_stretch.gdshaderinc"
#include "res://common/shaders/lighting.gdshaderinc"
#include "res://common/shaders/dungeon_fog.gdshaderinc"

uniform sampler2D atlas : source_color, filter_nearest, repeat_disable;
uniform float specular_strength : hint_range(0.0, 1.0) = 0.10;
uniform float shininess : hint_range(1.0, 128.0) = 24.0;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	vec3 w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_pos = w_pos;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	POSITION = iso_clip(VIEW_MATRIX, PROJECTION_MATRIX, w_pos, IN_SHADOW_PASS);
}

void fragment() {
	vec3 tex_rgb = texture(atlas, UV).rgb;
	ALBEDO = tex_rgb;
	vec3 torch_diff;
	vec3 torch_fog;
	lighting_eval_torches(world_pos, normalize(world_normal), shape, TIME, torch_diff, torch_fog);
	EMISSION = tex_rgb * torch_diff + torch_fog;
	FOG = vec4(dungeon_fog_color.rgb, dungeon_fog_amount(-VERTEX.z));
}

void light() {
	// Engine multiplies accumulated DIFFUSE_LIGHT by ALBEDO on output; omit ALBEDO here to avoid squaring it.
	DIFFUSE_LIGHT = lighting_accumulate_diffuse(
		DIFFUSE_LIGHT, NORMAL, LIGHT, LIGHT_COLOR, ATTENUATION, shape, gain
	);
	SPECULAR_LIGHT += lighting_blinn_specular(
		NORMAL, VIEW, LIGHT, LIGHT_COLOR, ATTENUATION, specular_strength, shininess, gain
	);
}
