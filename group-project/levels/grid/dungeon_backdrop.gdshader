shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;

#include "res://common/shaders/iso_stretch.gdshaderinc"

global uniform float dungeon_sky_sun_height;

uniform vec4 day_horizon : source_color = vec4(0.96, 0.70, 0.70, 1.0);
uniform vec4 day_blue : source_color = vec4(0.26, 0.56, 0.84, 1.0);
uniform vec4 twilight_orange : source_color = vec4(0.99, 0.49, 0.28, 1.0);
uniform vec4 twilight_pink : source_color = vec4(0.85, 0.41, 0.62, 1.0);
uniform vec4 twilight_blue : source_color = vec4(0.20, 0.27, 0.58, 1.0);

// One sky pixel spans four 32px tile-art pixels.
const float SKY_PIXELS_PER_UNIT = 8.0;
const float GRADIENT_STEPS = 48.0;
const float STAR_CELL_SCALE = 0.45;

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
	vec2 p = point * STAR_CELL_SCALE;
	vec2 cell = floor(p);
	float seed = hash_cell(cell);
	vec2 offset = vec2(hash_cell(cell + vec2(13.0, 7.0)), hash_cell(cell + vec2(5.0, 19.0)));
	vec2 center = cell + mix(vec2(0.2), vec2(0.8), offset);
	float pixel_size = STAR_CELL_SCALE / SKY_PIXELS_PER_UNIT;
	vec2 center_pixel = floor(center / pixel_size);
	vec2 delta = abs(floor(p / pixel_size) - center_pixel);
	float center_hit = 1.0 - step(0.5, max(delta.x, delta.y));
	float rays = (1.0 - step(1.5, delta.x + delta.y)) * step(0.78, offset.y);
	float sparkle = max(center_hit, rays * 0.28);
	float opacity = step(0.84, seed) * sparkle * mix(0.32, 0.90, offset.y);
	return mix(vec3(0.70, 0.82, 1.0), vec3(1.0, 0.87, 0.69), offset.x) * opacity;
}

void fragment() {
	// The orthographic camera sees different parts of the gradient through the map.
	// Warm light near the horizon cools higher up and fades as the sun drops below it.
	vec2 pixel = floor(sky_position * SKY_PIXELS_PER_UNIT);
	vec2 sample_position = (pixel + vec2(0.5)) / SKY_PIXELS_PER_UNIT;
	float altitude = smoothstep(-20.0, 85.0, dot(sample_position, vec2(0.58, 0.82)));
	// A two-by-two threshold softens the boundaries between adjacent color steps.
	vec2 pattern = mod(pixel, 2.0);
	float threshold = (2.0 * pattern.x + 3.0 * pattern.y - 4.0 * pattern.x * pattern.y) * 0.25;
	altitude = floor(altitude * GRADIENT_STEPS + threshold) / GRADIENT_STEPS;
	vec3 daylight = mix(day_horizon.rgb, day_blue.rgb, altitude);
	vec3 twilight = mix(twilight_orange.rgb, twilight_pink.rgb, smoothstep(0.0, 0.58, altitude));
	twilight = mix(twilight, twilight_blue.rgb, smoothstep(0.30, 1.0, altitude));
	float sun_height = dungeon_sky_sun_height;
	float daylight_mix = smoothstep(0.04, 0.82, sun_height);
	float sky_visibility = smoothstep(-0.60, 0.04, sun_height);
	vec3 sky = mix(twilight, daylight, daylight_mix) * sky_visibility;
	if (sun_height < -0.10) {
		sky += stars(sample_position) * (1.0 - smoothstep(-0.72, -0.10, sun_height));
	}
	ALBEDO = sky;
}
