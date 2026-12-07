// Full-screen transition shader supporting alpha fade (mode 0) and directional wipe (mode 1).
shader_type canvas_item;

// Default matches UiDesign.INK (0.0784, 0.0941, 0.1294, 1.0).
uniform vec4 color : source_color = vec4(0.0784, 0.0941, 0.1294, 1.0);
// 0 = smooth full-screen fade, 1 = directional dungeon-entry wipe.
uniform int mode : hint_range(0, 1) = 0;
// 0.0 = fully open/transparent, 1.0 = fully covered/opaque.
uniform float progress : hint_range(0.0, 1.0) = 0.0;
// Sweep direction for wipe mode; normalized internally.
uniform vec2 wipe_dir = vec2(1.0, 0.25);
// Width of the feathered edge in normalized screen space.
uniform float edge_softness : hint_range(0.001, 0.5) = 0.12;

void fragment() {
	float p = clamp(progress, 0.0, 1.0);
	float alpha = p;
	if (mode == 1) {
		vec2 dir = length(wipe_dir) > 0.0001 ? normalize(wipe_dir) : vec2(1.0, 0.0);
		float span = max(abs(dir.x) + abs(dir.y), 0.0001);
		float coord = dot(UV - vec2(0.5), dir) / span + 0.5;
		float softness = max(edge_softness, 0.001);
		float edge = p * (1.0 + softness);
		alpha = 1.0 - smoothstep(edge - softness, edge, coord);
	}
	COLOR = vec4(color.rgb, color.a * alpha);
}
