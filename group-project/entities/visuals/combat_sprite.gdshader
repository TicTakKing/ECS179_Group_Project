shader_type canvas_item;

#include "res://common/shaders/dungeon_fog.gdshaderinc"

uniform float fog_depth;
uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0);

void fragment() {
	COLOR.rgb = dungeon_fog_canvas(COLOR.rgb, fog_depth);
	COLOR.rgb = mix(COLOR.rgb, flash_color.rgb, hit_flash);
}
