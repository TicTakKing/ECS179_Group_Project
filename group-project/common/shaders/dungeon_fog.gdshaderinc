// World materials supply view-space Z. Projected actors use the Z of their world anchor.
global uniform vec4 dungeon_fog_color;
global uniform vec2 dungeon_fog_range;

float dungeon_fog_amount(float view_depth) {
	float far_depth = max(dungeon_fog_range.y, dungeon_fog_range.x + 0.001);
	return dungeon_fog_color.a * smoothstep(dungeon_fog_range.x, far_depth, view_depth);
}

vec3 dungeon_fog_srgb_to_linear(vec3 color) {
	return mix(color / 12.92, pow((color + 0.055) / 1.055, vec3(2.4)),
		greaterThan(color, vec3(0.04045)));
}

vec3 dungeon_fog_linear_to_srgb(vec3 color) {
	return mix(color * 12.92, 1.055 * pow(color, vec3(1.0 / 2.4)) - 0.055,
		greaterThan(color, vec3(0.0031308)));
}

vec3 dungeon_fog_canvas(vec3 color, float view_depth) {
	float amount = dungeon_fog_amount(view_depth);
	if (amount <= 0.0) {
		return color;
	}
	vec3 blended = mix(dungeon_fog_srgb_to_linear(color), dungeon_fog_color.rgb, amount);
	return dungeon_fog_linear_to_srgb(blended);
}
