shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;

#include "res://common/shaders/iso_stretch.gdshaderinc"

global uniform float dungeon_sky_sun_height;
global uniform vec3 dungeon_sky_sun_direction;
global uniform vec4 dungeon_sky_sun_light;
global uniform vec3 dungeon_sky_ambient;

uniform vec4 day_horizon : source_color = vec4(0.96, 0.70, 0.70, 1.0);
uniform vec4 day_blue : source_color = vec4(0.26, 0.56, 0.84, 1.0);
uniform vec4 twilight_orange : source_color = vec4(0.99, 0.49, 0.28, 1.0);
uniform vec4 twilight_pink : source_color = vec4(0.85, 0.41, 0.62, 1.0);
uniform vec4 twilight_blue : source_color = vec4(0.20, 0.27, 0.58, 1.0);

const float SKY_ROWS = 120.0;
const float GRADIENT_STEPS = 48.0;
const float ANGULAR_PIXELS_PER_TURN = 1152.0;
const float STAR_CELL_PIXELS = 18.0;

void vertex() {
	vec3 world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	POSITION = iso_clip(VIEW_MATRIX, PROJECTION_MATRIX, world_position, IN_SHADOW_PASS);
}

float hash_cell(vec2 cell) {
	vec3 p = fract(vec3(cell.xyx) * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

vec3 stars(vec3 ray) {
	vec2 angles = vec2(atan(ray.x, ray.z) + PI, asin(ray.y) + 0.5 * PI);
	vec2 pixel = floor(angles * (ANGULAR_PIXELS_PER_TURN / TAU));
	vec2 cell = floor(pixel / STAR_CELL_PIXELS);
	vec2 wrapped_cell = vec2(mod(cell.x, ANGULAR_PIXELS_PER_TURN / STAR_CELL_PIXELS), cell.y);
	float seed = hash_cell(wrapped_cell);
	vec2 offset = vec2(hash_cell(wrapped_cell + vec2(13.0, 7.0)), hash_cell(wrapped_cell + vec2(5.0, 19.0)));
	vec2 center_pixel = floor((cell + mix(vec2(0.2), vec2(0.8), offset)) * STAR_CELL_PIXELS);
	vec2 delta = abs(pixel - center_pixel);
	float center_hit = 1.0 - step(0.5, max(delta.x, delta.y));
	float rays = (1.0 - step(1.5, delta.x + delta.y)) * step(0.78, offset.y);
	float sparkle = max(center_hit, rays * 0.28);
	float opacity = step(0.84, seed) * sparkle * mix(0.32, 0.90, offset.y);
	vec3 color = mix(vec3(0.70, 0.82, 1.0), vec3(1.0, 0.87, 0.69), offset.x);
	return mix(color, color * dungeon_sky_ambient, 0.28) * opacity;
}

vec3 sky_ray(vec2 uv, float aspect, mat4 camera_world) {
	// The plane supplies depth only. A virtual field of view gives the orthographic
	// camera an angular panorama whose horizon is visible under the tilted dungeon.
	vec3 forward = normalize(vec3(-camera_world[2].x, 0.0, -camera_world[2].z));
	vec3 right = normalize(vec3(camera_world[0].x, 0.0, camera_world[0].z));
	float azimuth = atan((uv.x * 2.0 - 1.0) * aspect * 0.93);
	float elevation = mix(1.17, -0.56, uv.y);
	vec3 horizontal = forward * cos(azimuth) + right * sin(azimuth);
	return horizontal * cos(elevation) + vec3(0.0, sin(elevation), 0.0);
}

void fragment() {
	float block = max(1.0, floor(VIEWPORT_SIZE.y / SKY_ROWS + 0.5));
	vec2 pixel = floor(SCREEN_UV * VIEWPORT_SIZE / block);
	vec2 sample_uv = clamp((pixel + vec2(0.5)) * block / VIEWPORT_SIZE, vec2(0.0), vec2(1.0));
	vec3 ray = sky_ray(sample_uv, VIEWPORT_SIZE.x / VIEWPORT_SIZE.y, INV_VIEW_MATRIX);
	float altitude = smoothstep(-0.16, 0.88, ray.y);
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
	vec3 sky = mix(twilight, daylight, daylight_mix);
	sky = mix(sky, sky * dungeon_sky_ambient, 0.22);
	float toward_sun = max(dot(ray, dungeon_sky_sun_direction), 0.0);
	float glow = 0.19 * pow(toward_sun, 7.0) + 0.26 * pow(toward_sun, 30.0);
	float disc = smoothstep(0.9988, 0.9998, toward_sun);
	sky += dungeon_sky_sun_light.rgb * dungeon_sky_sun_light.a * (glow + 0.55 * disc);
	sky *= sky_visibility;
	if (sun_height < -0.10) {
		sky += stars(ray) * (1.0 - smoothstep(-0.72, -0.10, sun_height));
	}
	ALBEDO = sky;
}
