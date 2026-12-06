shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;

#include "res://common/shaders/iso_stretch.gdshaderinc"

uniform vec4 deep_sky : source_color = vec4(0.125, 0.176, 0.325, 1.0);
uniform vec4 soft_sky : source_color = vec4(0.295, 0.392, 0.576, 1.0);
uniform vec4 cloud_light : source_color = vec4(0.620, 0.690, 0.805, 1.0);

varying vec2 sky_position;

void vertex() {
	vec3 world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	sky_position = world_position.xz;
	POSITION = iso_clip(VIEW_MATRIX, PROJECTION_MATRIX, world_position, IN_SHADOW_PASS);
}

float hash_cell(vec2 cell) {
	vec3 p = fract(vec3(cell.xyx) * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float cloud_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash_cell(cell), hash_cell(cell + vec2(1.0, 0.0)), f.x),
		mix(hash_cell(cell + vec2(0.0, 1.0)), hash_cell(cell + vec2(1.0, 1.0)), f.x),
		f.y);
}

void fragment() {
	// Sampling a plane below the dungeon gives an orthographic camera a view of the
	// clouds through holes in the map. Keep the grain in world space as the view turns.
	vec2 p = floor(sky_position * 8.0) * 0.125;
	vec2 clouds = p * vec2(0.065, 0.105) + vec2(11.0, 7.0);
	float sky = cloud_noise(clouds * 0.38);
	float billows = 0.72 * cloud_noise(clouds)
		+ 0.28 * cloud_noise(clouds * 2.7 + vec2(3.0, 9.0));
	float cover = smoothstep(0.45, 0.78, billows);
	vec3 background = mix(deep_sky.rgb, soft_sky.rgb, sky);
	ALBEDO = mix(background, cloud_light.rgb, cover * 0.64);
}
