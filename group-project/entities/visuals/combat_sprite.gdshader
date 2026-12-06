shader_type canvas_item;

global uniform vec4 dungeon_sprite_fog;

uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0);

void fragment() {
	COLOR.rgb = mix(COLOR.rgb, dungeon_sprite_fog.rgb, dungeon_sprite_fog.a);
	COLOR.rgb = mix(COLOR.rgb, flash_color.rgb, hit_flash);
}
