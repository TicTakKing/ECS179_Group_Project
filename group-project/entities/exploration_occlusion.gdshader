shader_type canvas_item;
render_mode unshaded;

#include "res://common/shaders/dungeon_fog.gdshaderinc"

uniform float fog_depth;
uniform int wall_count;
uniform vec3 wall_cells[25];
uniform float half_cell = 0.5;
uniform vec3 anchor;
uniform vec3 pixel_right;
uniform vec3 pixel_down;
uniform vec3 toward_camera;

varying vec3 ray_start;

void vertex() {
	// The artwork quad remains on the canvas. This point has the same screen
	// projection and the same camera depth as the character's feet.
	ray_start = anchor + pixel_right * VERTEX.x + pixel_down * VERTEX.y;
}

void fragment() {
	if (COLOR.a <= 0.0) {
		discard;
	}
	// A ray through a wall above ground meets the box before it reaches the camera.
	// A small divisor for parallel axes keeps the slab test finite at cardinal yaws.
	vec3 axis_sign = mix(vec3(-1.0), vec3(1.0), step(vec3(0.0), toward_camera));
	vec3 inverse_ray = axis_sign / max(abs(toward_camera), vec3(0.000001));
	for (int i = 0; i < wall_count; i++) {
		vec3 wall = wall_cells[i];
		vec3 lower = vec3(wall.x - half_cell, 0.0, wall.z - half_cell);
		vec3 upper = vec3(wall.x + half_cell, wall.y, wall.z + half_cell);
		vec3 a = (lower - ray_start) * inverse_ray;
		vec3 b = (upper - ray_start) * inverse_ray;
		vec3 near_hit = min(a, b);
		vec3 far_hit = max(a, b);
		float entry = max(max(near_hit.x, near_hit.y), near_hit.z);
		float exit_hit = min(min(far_hit.x, far_hit.y), far_hit.z);
		if (exit_hit > 0.0001 && exit_hit >= entry) {
			discard;
		}
	}
	COLOR.rgb = dungeon_fog_canvas(COLOR.rgb, fog_depth);
}
