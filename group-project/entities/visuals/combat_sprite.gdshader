shader_type canvas_item;

#include "res://common/shaders/dungeon_fog.gdshaderinc"
#include "res://common/shaders/lighting.gdshaderinc"
#include "res://common/shaders/wall_occlusion.gdshaderinc"

global uniform float dungeon_sky_sun_height;
global uniform vec3 dungeon_sky_sun_direction;
global uniform vec4 dungeon_sky_sun_light;
global uniform vec3 dungeon_sky_ambient;

uniform float fog_depth;
uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0);
uniform float normal_strength : hint_range(0.0, 1.5) = 0.40;
uniform float rim_strength : hint_range(0.0, 1.0) = 0.14;
uniform float rim_power : hint_range(0.5, 8.0) = 3.0;
uniform vec3 sprite_origin = vec3(0.0);
uniform vec3 world_right = vec3(1.0, 0.0, 0.0);
uniform vec3 view_dir = vec3(0.0, 0.70710678, 0.70710678);
uniform vec2 body_size_px = vec2(32.0, 32.0);
uniform float px_per_unit = 32.0;

varying vec3 world_pos;
varying vec2 local_px;

void vertex() {
	local_px = VERTEX;
	float scale_px = max(px_per_unit, 1.0);
	vec3 right = (dot(world_right, world_right) > 0.0001) ? normalize(world_right) : vec3(1.0, 0.0, 0.0);
	world_pos = sprite_origin
		+ right * (VERTEX.x / scale_px)
		+ vec3(0.0, -VERTEX.y / scale_px, 0.0);
}

void fragment() {
	if (COLOR.a > 0.0 && wall_occluded(world_pos, view_dir)) {
		vec4 hidden = wall_silhouette(COLOR.a);
		// A hit behind a wall still flashes, so the player can see who took it
		hidden.rgb = mix(hidden.rgb, flash_color.rgb, hit_flash);
		COLOR = hidden;
	} else if (COLOR.a > 0.0) {
		vec3 linear_albedo = dungeon_fog_srgb_to_linear(COLOR.rgb);
		vec3 right = (dot(world_right, world_right) > 0.0001) ? normalize(world_right) : vec3(1.0, 0.0, 0.0);
		vec3 up = vec3(0.0, 1.0, 0.0);
		vec3 base_normal = normalize(cross(right, up));

		vec2 half_body = max(body_size_px * 0.5, vec2(1.0));
		vec2 card_offset = vec2(
			clamp(local_px.x / half_body.x, -1.0, 1.0),
			clamp((-local_px.y / max(body_size_px.y, 1.0) - 0.5) * 0.6, 0.0, 0.3)
		);
		vec3 n_world = normalize(base_normal + (right * card_offset.x + up * card_offset.y) * normal_strength);

		float daylight = clamp(0.5 + 0.5 * dungeon_sky_sun_height, 0.0, 1.0);
		vec3 ambient_light = dungeon_sky_ambient * mix(0.16, 0.25, daylight);

		vec3 sun_dir = (dot(dungeon_sky_sun_direction, dungeon_sky_sun_direction) > 0.0001)
			? normalize(dungeon_sky_sun_direction)
			: up;
		vec3 sun_light_color = dungeon_sky_sun_light.rgb * dungeon_sky_sun_light.a * PI;
		vec3 sun_diffuse = lighting_accumulate_diffuse(
			vec3(0.0), n_world, sun_dir, sun_light_color, 1.0, shape * 0.75, gain
		);
		vec3 view_world = (dot(view_dir, view_dir) > 0.0001) ? normalize(view_dir) : base_normal;
		vec3 rim_spec = lighting_rim_specular(
			n_world, view_world, sun_dir, sun_light_color, 1.0, rim_strength, rim_power, gain
		);

		vec3 torch_diff;
		vec3 torch_fog;
		lighting_eval_torches(world_pos, n_world, shape * 0.65, TIME, torch_diff, torch_fog);

		vec3 lit_linear = linear_albedo * (ambient_light + sun_diffuse + torch_diff)
			+ rim_spec + torch_fog * 0.2;
		vec3 lit_srgb = dungeon_fog_linear_to_srgb(clamp(lit_linear, vec3(0.0), vec3(1.0)));
		vec3 fogged = dungeon_fog_canvas(lit_srgb, fog_depth);
		COLOR.rgb = mix(fogged, flash_color.rgb, hit_flash);
	}
}
