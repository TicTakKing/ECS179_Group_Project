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
uniform sampler2D surface_atlas : hint_normal, filter_nearest, repeat_disable;
uniform float specular_strength : hint_range(0.0, 1.0) = 0.10;
uniform float shininess : hint_range(1.0, 128.0) = 24.0;

varying vec3 world_pos;
varying vec3 tile_light_normal;

void vertex() {
	vec3 w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_pos = w_pos;
	POSITION = iso_clip(VIEW_MATRIX, PROJECTION_MATRIX, w_pos, IN_SHADOW_PASS);
}

vec2 tile_specular(float roughness) {
	return vec2(specular_strength * (1.0 - roughness), mix(shininess * 2.0, shininess * 0.35, roughness));
}

void fragment() {
	vec3 tex_rgb = texture(atlas, UV).rgb;
	ALBEDO = tex_rgb;
	vec4 surface_data = texture(surface_atlas, UV);
	vec3 tangent_normal = surface_data.rgb * 2.0 - 1.0;
	vec3 geometry_normal = normalize(NORMAL);
	vec3 tangent = normalize(TANGENT);
	vec3 along_v = cross(tangent, geometry_normal);
	// Texture relief affects illumination only. Leave the engine NORMAL geometric.
	tile_light_normal = normalize(mat3(tangent, along_v, geometry_normal) * tangent_normal);
	ROUGHNESS = surface_data.a;
	mat3 view_to_world = mat3(INV_VIEW_MATRIX);
	vec3 torch_diff;
	vec3 torch_fog;
	vec3 torch_specular;
	lighting_eval_torch_surface(world_pos, view_to_world * geometry_normal, view_to_world * tile_light_normal,
		shape, TIME, view_to_world * VIEW, tile_specular(ROUGHNESS), torch_diff, torch_fog, torch_specular);
	EMISSION = tex_rgb * torch_diff + torch_fog + torch_specular;
	FOG = vec4(dungeon_fog_color.rgb, dungeon_fog_amount(-VERTEX.z));
}

void light() {
	// Engine multiplies accumulated DIFFUSE_LIGHT by ALBEDO on output; omit ALBEDO here to avoid squaring it.
	DIFFUSE_LIGHT = lighting_accumulate_diffuse(
		DIFFUSE_LIGHT, tile_light_normal, LIGHT, LIGHT_COLOR, ATTENUATION, shape, gain
	);
	vec2 specular = tile_specular(ROUGHNESS);
	SPECULAR_LIGHT += lighting_blinn_specular(
		tile_light_normal, VIEW, LIGHT, LIGHT_COLOR, ATTENUATION, specular.x, specular.y, gain
	);
}
