shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;

#include "res://common/shaders/iso_stretch.gdshaderinc"

global uniform float dungeon_sky_sun_height;

uniform vec4 day_horizon : source_color = vec4(0.96, 0.70, 0.70, 1.0);
uniform vec4 day_blue : source_color = vec4(0.26, 0.56, 0.84, 1.0);
uniform vec4 twilight_orange : source_color = vec4(0.99, 0.49, 0.28, 1.0);
uniform vec4 twilight_pink : source_color = vec4(0.85, 0.41, 0.62, 1.0);
uniform vec4 twilight_blue : source_color = vec4(0.20, 0.27, 0.58, 1.0);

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

vec3 stars(vec2 point) {
	vec2 p = point * 0.45;
	vec2 cell = floor(p);
	float seed = hash_cell(cell);
	vec2 offset = vec2(hash_cell(cell + vec2(13.0, 7.0)), hash_cell(cell + vec2(5.0, 19.0)));
	vec2 center = mix(vec2(0.2), vec2(0.8), offset);
	float radius = mix(0.026, 0.055, hash_cell(cell + vec2(21.0, 3.0)));
	float edge = min(0.08, length(fwidth(p)) * 0.65);
	float disc = 1.0 - smoothstep(max(0.0, radius - edge), radius + edge, distance(fract(p), center));
	float opacity = step(0.84, seed) * disc * mix(0.32, 0.90, offset.y);
	return mix(vec3(0.70, 0.82, 1.0), vec3(1.0, 0.87, 0.69), offset.x) * opacity;
}

void fragment() {
	// The orthographic camera sees different parts of the gradient through the map.
	// Warm light near the horizon cools higher up and fades as the sun drops below it.
	float altitude = smoothstep(-20.0, 85.0, dot(sky_position, vec2(0.58, 0.82)));
	vec3 daylight = mix(day_horizon.rgb, day_blue.rgb, altitude);
	vec3 twilight = mix(twilight_orange.rgb, twilight_pink.rgb, smoothstep(0.0, 0.58, altitude));
	twilight = mix(twilight, twilight_blue.rgb, smoothstep(0.30, 1.0, altitude));
	float sun_height = dungeon_sky_sun_height;
	float daylight_mix = smoothstep(0.04, 0.82, sun_height);
	float sky_visibility = smoothstep(-0.60, 0.04, sun_height);
	vec3 sky = mix(twilight, daylight, daylight_mix) * sky_visibility;
	if (sun_height < -0.10) {
		sky += stars(sky_position) * (1.0 - smoothstep(-0.72, -0.10, sun_height));
	}
	ALBEDO = sky;
}
