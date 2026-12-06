// The drop-on material for any MeshInstance3D in the 3D world: an albedo texture times a
// colour, with alpha, lit the flat way the floor and the sprites are lit.
//
// It exists because of a trap. The camera is orthographic and pitched 45 degrees down,
// which squashes everything vertically by cos(45) = 0.707, and the engine does not undo
// that anywhere -- each world material cancels it itself, by calling `iso_clip()` from
// iso_stretch.gdshaderinc (see that file for why the fix lives in clip space). A
// StandardMaterial3D has no way to call it, so a mesh wearing one renders 0.707 as tall
// as the floor it stands on: squat enough to pass for a modelling mistake, which is how
// it goes unnoticed.
//
// To avoid it: set `material_override` on the MeshInstance3D to
// `res://common/shaders/iso_mesh.tres`, and keep StandardMaterial3D out of the 3D world.
// For your own look, duplicate the .tres and change the uniforms rather than reaching for
// a stock material. CanvasItem/2D nodes and everything under the UI CanvasLayer are
// unaffected -- the stretch is a 3D camera problem only.
//
// `common/tests/iso_mesh_contract.tscn` measures this against tile.gdshader and against a
// StandardMaterial3D off a real frame, and says what each one is.
shader_type spatial;
render_mode cull_back, depth_draw_opaque, specular_disabled;

#include "res://common/shaders/iso_stretch.gdshaderinc"

// Left unassigned the texture reads white, so `albedo_color` alone tints an untextured
// mesh. filter_nearest to match the tile and sprite art.
uniform sampler2D albedo : source_color, hint_default_white, filter_nearest, repeat_disable;
uniform vec4 albedo_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
// Above zero, a texel below this alpha is discarded instead of blended -- what cut-out
// artwork with hard edges wants. At zero nothing is discarded and alpha blends.
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.0;

void vertex() {
	POSITION = iso_clip(VIEW_MATRIX, PROJECTION_MATRIX, (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz, IN_SHADOW_PASS);
}

void fragment() {
	vec4 tex = texture(albedo, UV) * albedo_color;
	ALBEDO = tex.rgb;
	ALPHA = tex.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
}

// Flat lighting, the same as tile.gdshader and billboard_sprite.gdshader: a fully lit
// texel is its own colour plus the environment's ambient term, and only a texel actually
// in shadow darkens toward ambient-only. Engine multiplies DIFFUSE_LIGHT by ALBEDO on output.
void light() {
	DIFFUSE_LIGHT += ATTENUATION;
}
