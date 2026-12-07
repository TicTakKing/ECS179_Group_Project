// The drop-on material for any MeshInstance3D in the 3D world: an albedo texture times a
// colour, with alpha, lit with the same shaped N.L, subtle specular, and torch lighting as
// tile.gdshader, and stretched via iso_clip().
shader_type spatial;
render_mode cull_back, depth_draw_opaque;

#include "res://common/shaders/iso_stretch.gdshaderinc"
#include "res://common/shaders/lighting.gdshaderinc"
#include "res://common/shaders/dungeon_fog.gdshaderinc"

// Left unassigned the texture reads white, so `albedo_color` alone tints an untextured
// mesh. filter_nearest to match the tile and sprite art.
uniform sampler2D albedo : source_color, hint_default_white, filter_nearest, repeat_disable;
uniform vec4 albedo_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
// Above zero, a texel below this alpha is discarded instead of blended -- what cut-out
// artwork with hard edges wants. At zero nothing is discarded and alpha blends.
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.0;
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
	vec4 tex = texture(albedo, UV) * albedo_color;
	ALBEDO = tex.rgb;
	ALPHA = tex.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
	vec3 torch_diff;
	vec3 torch_fog;
	lighting_eval_torches(world_pos, normalize(world_normal), shape, TIME, torch_diff, torch_fog);
	EMISSION = tex.rgb * torch_diff + torch_fog;
	FOG = vec4(dungeon_fog_color.rgb, dungeon_fog_amount(-VERTEX.z));
}

void light() {
	DIFFUSE_LIGHT = lighting_accumulate_diffuse(
		DIFFUSE_LIGHT, NORMAL, LIGHT, LIGHT_COLOR, ATTENUATION, shape, gain
	);
	SPECULAR_LIGHT += lighting_blinn_specular(
		NORMAL, VIEW, LIGHT, LIGHT_COLOR, ATTENUATION, specular_strength, shininess, gain
	);
}
