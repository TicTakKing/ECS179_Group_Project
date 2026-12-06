// Sprite billboard that stays perfectly vertical: it yaws with the camera about the
// world Y axis and never tilts, so it keeps its upright pixel grid under the
// 45-degree camera. Not a camera-normal billboard.
//
// Derives a gentle procedural normal across the card for shaped N.L, rim lighting, and
// raymarched torch glow while preserving hit_flash overrides.
shader_type spatial;
// `world_vertex_coords` so the billboarded position can be written back into `VERTEX`.
render_mode cull_disabled, depth_draw_opaque, world_vertex_coords;

#include "res://common/shaders/iso_stretch.gdshaderinc"
#include "res://common/shaders/lighting.gdshaderinc"

uniform sampler2D albedo : source_color, filter_nearest, repeat_disable;
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.5;
// Set every frame by `CameraRig`, not read from `INV_VIEW_MATRIX`: that matrix is the
// *light's* view during a shadow pass, which would billboard (and shadow-cast) the
// sprite toward the light instead of the camera.
uniform vec3 camera_right = vec3(1.0, 0.0, 0.0);
// The sheet region to draw, in UV space: origin in `xy`, size in `zw`.
uniform vec4 region = vec4(0.0, 0.0, 1.0, 1.0);
uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float normal_strength : hint_range(0.0, 1.5) = 0.40;
uniform float rim_strength : hint_range(0.0, 1.0) = 0.14;
uniform float rim_power : hint_range(0.5, 8.0) = 3.0;

varying vec3 world_pos;
varying vec3 world_right;
varying vec3 world_normal;

void vertex() {
	vec2 r_xz = vec2(camera_right.x, camera_right.z);
	vec3 right = (dot(r_xz, r_xz) > 0.0001) ? normalize(vec3(r_xz.x, 0.0, r_xz.y)) : vec3(1.0, 0.0, 0.0);
	vec3 up = vec3(0.0, 1.0, 0.0);

	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 offset = VERTEX - origin;

	vec3 world = origin + right * offset.x + up * offset.y;
	VERTEX = world;
	vec3 w_normal = normalize(cross(right, up));
	NORMAL = w_normal;
	world_pos = world;
	world_right = right;
	world_normal = w_normal;
	POSITION = iso_clip(VIEW_MATRIX, PROJECTION_MATRIX, world, IN_SHADOW_PASS);
}

void fragment() {
	vec4 tex = texture(albedo, region.xy + UV * region.zw);
	vec3 base_albedo = mix(tex.rgb, flash_color.rgb, hit_flash);
	ALBEDO = base_albedo;
	ALPHA = tex.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;

	if (tex.a >= alpha_scissor) {
		// Keep feet/bottom edge upright toward the sun and horizontal curvature stronger so
		// bottom corners stay bright while sides catch directional shaping.
		vec2 card_offset = vec2((UV.x - 0.5) * 2.0, max(0.5 - UV.y, 0.0) * 0.6);
		vec3 up = vec3(0.0, 1.0, 0.0);
		vec3 n_world = normalize(world_normal + (world_right * card_offset.x + up * card_offset.y) * normal_strength);
		NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);

		vec3 torch_diff;
		vec3 torch_fog;
		lighting_eval_torches(world_pos, n_world, shape * 0.65, TIME, torch_diff, torch_fog);
		vec3 torch_emission = base_albedo * torch_diff + torch_fog * 0.2;
		EMISSION = mix(torch_emission, flash_color.rgb, hit_flash);
	}
}

void light() {
	DIFFUSE_LIGHT = lighting_accumulate_diffuse(
		DIFFUSE_LIGHT, NORMAL, LIGHT, LIGHT_COLOR, ATTENUATION, shape * 0.75, gain
	);
	SPECULAR_LIGHT += lighting_rim_specular(
		NORMAL, VIEW, LIGHT, LIGHT_COLOR, ATTENUATION, rim_strength, rim_power, gain
	);
}
