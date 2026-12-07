// Shared world-lighting helpers for tile, iso-mesh, and billboard shaders.
// Deliberately does not touch clip space or call iso_clip (see iso_stretch.gdshaderinc).

const int MAX_TORCHES = 64;
// gl_compatibility passes LIGHT_COLOR pre-scaled by PI (color * energy * PI).
const float INV_PI = 0.31830988618;

uniform float shape : hint_range(0.0, 1.0) = 0.55;
uniform float gain : hint_range(0.0, 4.0) = 1.0;

uniform int torch_count = 0;
uniform vec4 torch_pos_radius[64];
uniform vec4 torch_color_energy[64];
uniform sampler2D occluder_tex : hint_default_black, filter_nearest, repeat_disable;
uniform vec4 grid_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform int march_quality = 2;
uniform float fog_torch_boost : hint_range(0.0, 2.0) = 0.25;

vec3 lighting_accumulate_diffuse(
	vec3 diffuse,
	vec3 normal,
	vec3 light_dir,
	vec3 light_color,
	float atten,
	float shape_amount,
	float light_gain
) {
	float raw_ndotl = max(dot(normal, light_dir), 0.0);
	float ndotl = mix(1.0, raw_ndotl, clamp(shape_amount, 0.0, 1.0));
	vec3 contrib = (light_color * INV_PI) * (atten * ndotl * light_gain);
	vec3 headroom = clamp(vec3(1.15) - diffuse, vec3(0.0), vec3(1.0));
	return min(vec3(1.15), diffuse + contrib * headroom);
}

vec3 lighting_blinn_specular(
	vec3 normal,
	vec3 view_dir,
	vec3 light_dir,
	vec3 light_color,
	float atten,
	float spec_strength,
	float spec_shininess,
	float light_gain
) {
	float ndotl = max(dot(normal, light_dir), 0.0);
	if (ndotl <= 0.0 || spec_strength <= 0.0) {
		return vec3(0.0);
	}
	vec3 half_vec = normalize(light_dir + view_dir);
	float ndoth = max(dot(normal, half_vec), 0.0);
	float spec = pow(ndoth, max(spec_shininess, 1.0)) * spec_strength;
	return (light_color * INV_PI) * (atten * ndotl * spec * light_gain);
}

vec3 lighting_rim_specular(
	vec3 normal,
	vec3 view_dir,
	vec3 light_dir,
	vec3 light_color,
	float atten,
	float rim_strength,
	float rim_power,
	float light_gain
) {
	if (rim_strength <= 0.0) {
		return vec3(0.0);
	}
	float ndotv = clamp(dot(normal, view_dir), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, max(rim_power, 0.5));
	float side = clamp(dot(normal, light_dir) * 0.5 + 0.5, 0.0, 1.0);
	return (light_color * INV_PI) * (atten * fresnel * side * rim_strength * light_gain);
}

void lighting_eval_torch_surface(
	vec3 w_pos,
	vec3 geometric_normal,
	vec3 w_normal,
	float shape_amount,
	float time_sec,
	vec3 view_dir,
	vec2 specular_params,
	out vec3 out_diffuse,
	out vec3 out_fog,
	out vec3 out_specular
) {
	out_diffuse = vec3(0.0);
	out_fog = vec3(0.0);
	out_specular = vec3(0.0);
	if (torch_count <= 0) {
		return;
	}

	// Relief changes shading only. Offset rays from the actual geometry to avoid leaks.
	vec3 start_pos = w_pos + geometric_normal * 0.08;
	bool has_grid = grid_rect.z > 0.0 && grid_rect.w > 0.0;
	vec2 start_uv = has_grid ? (start_pos.xz - grid_rect.xy) / grid_rect.zw : vec2(0.0);
	// A wall's top face stands level with every occluder, since WALL is the only blocking
	// terrain and is one cell tall, so nothing on the grid plane can shadow it. Marching the
	// floor-plane occluder texture from up there samples the wall's own neighbours instead,
	// and binary visibility snaps along texel boundaries into jagged patches of light.
	bool above_occluders = geometric_normal.y > 0.5 && w_pos.y > 0.85;
	int steps = (march_quality >= 2) ? 16 : ((march_quality == 1) ? 6 : 0);

	for (int i = 0; i < MAX_TORCHES; i++) {
		if (i >= torch_count) {
			break;
		}
		vec4 pos_rad = torch_pos_radius[i];
		float t_radius = max(pos_rad.w, 0.001);
		vec3 to_light = pos_rad.xyz - w_pos;
		// Reject out-of-radius torches before sqrt() and occluder_tex raymarching.
		float dist_sq = dot(to_light, to_light);
		if (dist_sq >= t_radius * t_radius) {
			continue;
		}
		float dist = sqrt(dist_sq);

		float u = clamp(1.0 - dist / t_radius, 0.0, 1.0);
		float falloff = u * u;
		vec3 l_dir = to_light / max(dist, 0.0001);
		float raw_ndotl = max(dot(w_normal, l_dir), 0.0);
		float ndotl = mix(1.0, raw_ndotl, clamp(shape_amount, 0.0, 1.0));

		float vis = 1.0;
		float unoccluded_steps = 1.0;
		if (steps > 0 && has_grid && !above_occluders) {
			vec2 torch_uv = (pos_rad.xz - grid_rect.xy) / grid_rect.zw;
			vec2 ray_step = (torch_uv - start_uv) / float(steps + 1);
			int clear_count = 0;
			for (int s = 1; s <= 16; s++) {
				if (s > steps) {
					break;
				}
				vec2 sample_uv = start_uv + ray_step * float(s);
				if (sample_uv.x < 0.0 || sample_uv.x > 1.0 || sample_uv.y < 0.0 || sample_uv.y > 1.0) {
					clear_count++;
					continue;
				}
				if (texture(occluder_tex, sample_uv).r > 0.5) {
					vis = 0.0;
					break;
				}
				clear_count++;
			}
			unoccluded_steps = float(clear_count) / float(steps);
		}

		float flicker = 1.0
			+ 0.04 * sin(time_sec * 7.3 + float(i) * 2.17)
			+ 0.025 * cos(time_sec * 13.1 + float(i) * 4.91);
		vec3 light_rgb = torch_color_energy[i].rgb * torch_color_energy[i].a;
		vec3 contrib = light_rgb * (falloff * ndotl * vis * flicker);
		vec3 diff_headroom = clamp((vec3(1.65) - out_diffuse) / 1.65, vec3(0.0), vec3(1.0));
		out_diffuse = min(vec3(1.65), out_diffuse + contrib * diff_headroom);
		if (specular_params.x > 0.0 && vis > 0.0) {
			out_specular += lighting_blinn_specular(w_normal, view_dir, l_dir, light_rgb * PI,
				falloff * flicker, specular_params.x, specular_params.y, 1.0);
		}

		vec3 fog_contrib = light_rgb * (falloff * (0.25 + 0.75 * vis) * unoccluded_steps * flicker * fog_torch_boost * 0.25);
		vec3 fog_headroom = clamp(vec3(0.6) - out_fog, vec3(0.0), vec3(1.0));
		out_fog = min(vec3(0.6), out_fog + fog_contrib * fog_headroom);
	}
}

void lighting_eval_torches(
	vec3 w_pos,
	vec3 w_normal,
	float shape_amount,
	float time_sec,
	out vec3 out_diffuse,
	out vec3 out_fog
) {
	vec3 unused_specular;
	lighting_eval_torch_surface(w_pos, w_normal, w_normal, shape_amount, time_sec,
		vec3(0.0), vec2(0.0), out_diffuse, out_fog, unused_specular);
}
