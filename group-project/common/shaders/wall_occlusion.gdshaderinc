// Wall test shared by the sprite shaders (exploration_occlusion, combat_sprite).
// Character art is drawn on the canvas over the 3D world, so walls can't hide it by depth.
// Instead each pixel traces a ray from where it stands in the world toward the camera,
// through the nearby walls WallOcclusion.apply() lists. A hit means a wall covers that pixel.

const int MAX_WALLS = 25;

uniform int wall_count = 0;
// Top-centre of each nearby wall (x, height, z), filled by WallOcclusion.apply()
uniform vec3 wall_cells[25];
uniform float half_cell = 0.5;
// What a hidden pixel is drawn as: a flat tint at this alpha, keeping only the outline
uniform vec4 silhouette_color : source_color = vec4(0.75, 0.85, 1.0, 0.45);

bool wall_occluded(vec3 ray_start, vec3 toward_camera) {
	// A small divisor for parallel axes keeps the slab test finite at cardinal yaws
	vec3 axis_sign = mix(vec3(-1.0), vec3(1.0), step(vec3(0.0), toward_camera));
	vec3 inverse_ray = axis_sign / max(abs(toward_camera), vec3(0.000001));
	for (int i = 0; i < MAX_WALLS; i++) {
		if (i >= wall_count) {
			break;
		}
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
			return true;
		}
	}
	return false;
}

// A hidden pixel: the silhouette tint, as opaque as the art was there, so the outline survives
vec4 wall_silhouette(float art_alpha) {
	return vec4(silhouette_color.rgb, silhouette_color.a * art_alpha);
}
