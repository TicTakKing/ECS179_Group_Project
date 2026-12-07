shader_type spatial;
render_mode cull_back, depth_draw_opaque;

#include "res://common/shaders/iso_stretch.gdshaderinc"
#include "res://common/shaders/dungeon_fog.gdshaderinc"

void vertex() {
	vec3 world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	POSITION = iso_clip(VIEW_MATRIX, PROJECTION_MATRIX, world_position, IN_SHADOW_PASS);
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.9;
	EMISSION = COLOR.rgb * (0.18 + 1.30 * COLOR.a);
	FOG = vec4(dungeon_fog_color.rgb, dungeon_fog_amount(-VERTEX.z));
}
