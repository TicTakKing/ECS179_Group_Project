// Sprite billboard that stays perfectly vertical: it yaws with the camera about the
// world Y axis and never tilts, so it keeps its upright pixel grid under the
// 45-degree camera. Not a camera-normal billboard.
//
// Lighting matches `tile.gdshader`: a fully lit texel is its source colour plus the
// environment's flat ambient term, so only an actually shadowed sprite darkens
// further, toward ambient-only.
shader_type spatial;
// `world_vertex_coords` so the billboarded position can be written back into `VERTEX`.
// Without it the engine keeps deriving its own view-space vertex from the untouched local
// quad -- which lies flat in the node's XY and is never rotated -- and that stale position
// is what it uses for fog depth, for the shadow-map lookup and for an omni light's
// falloff. The card was being drawn in one place and lit as if it stood in another (#101).
render_mode cull_disabled, depth_draw_opaque, specular_disabled, world_vertex_coords;

#include "res://common/shaders/iso_stretch.gdshaderinc"

uniform sampler2D albedo : source_color, filter_nearest, repeat_disable;
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.5;
// Set every frame by `CameraRig`, not read from `INV_VIEW_MATRIX`: that matrix is the
// *light's* view during a shadow pass, which would billboard (and shadow-cast) the
// sprite toward the light instead of the camera.
uniform vec3 camera_right = vec3(1.0, 0.0, 0.0);
// The sheet region to draw, in UV space: origin in `xy`, size in `zw`. A sampler2D
// uniform binds an `AtlasTexture`'s whole sheet and drops its region, so an animated
// sprite hands the sheet over here and carries the frame's window itself.
uniform vec4 region = vec4(0.0, 0.0, 1.0, 1.0);
uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);

void vertex() {
	// Camera right, flattened onto the grid plane: yaw only, no pitch, no roll.
	vec3 right = normalize(vec3(camera_right.x, 0.0, camera_right.z));
	vec3 up = vec3(0.0, 1.0, 0.0);

	vec3 origin = MODEL_MATRIX[3].xyz;
	// Under `world_vertex_coords` VERTEX arrives already through MODEL_MATRIX, so the offset
	// from the node's origin is the quad's own corner with the node's scale already in it --
	// which is why this no longer reads the scale off the matrix columns by hand. The quad
	// is authored flat in XY and the node is never rotated, so x is across and y is up.
	vec3 offset = VERTEX - origin;

	vec3 world = origin + right * offset.x + up * offset.y;
	// Written back so the engine lights and shadows the card where it is actually drawn.
	VERTEX = world;
	// Faces the camera: for a camera basis (right, up) the view direction is
	// cross(up, right), so the side turned toward it is the opposite one.
	NORMAL = normalize(cross(right, up));
	POSITION = iso_clip(VIEW_MATRIX, PROJECTION_MATRIX, world, IN_SHADOW_PASS);
}

void fragment() {
	vec4 tex = texture(albedo, region.xy + UV * region.zw);
	ALBEDO = mix(tex.rgb, flash_color.rgb, hit_flash);
	EMISSION = flash_color.rgb * hit_flash;
	ALPHA = tex.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
}

void light() {
	// Engine multiplies accumulated DIFFUSE_LIGHT by ALBEDO on output; omit ALBEDO here to avoid squaring it.
	DIFFUSE_LIGHT += ATTENUATION;
}
