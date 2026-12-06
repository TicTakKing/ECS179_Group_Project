shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;

#include "res://common/shaders/iso_stretch.gdshaderinc"

varying vec2 ground_position;

void vertex() {
	vec3 world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	ground_position = world_position.xz;
	POSITION = iso_clip(VIEW_MATRIX, PROJECTION_MATRIX, world_position, IN_SHADOW_PASS);
}

void fragment() {
	// Low-contrast rock striations have no tile boundaries or walkable-floor markings.
	vec2 rock = floor(ground_position * 4.0) * 0.25;
	float grain = sin(rock.x * 1.4 + rock.y * 2.1) * sin(rock.y * 0.65 - rock.x * 0.3);
	ALBEDO = vec3(0.099, 0.111, 0.145) + grain * vec3(0.015, 0.018, 0.025);
}
