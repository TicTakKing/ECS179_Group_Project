// Sprite billboard that stays perfectly vertical: it yaws with the camera about the
// world Y axis and never tilts, so it keeps its upright pixel grid under the
// 45-degree camera. Not a camera-normal billboard.
//
// Lighting matches `tile.gdshader`: a fully lit texel is its source colour plus the
// environment's flat ambient term, so only an actually shadowed sprite darkens
// further, toward ambient-only.
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, specular_disabled;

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
	float scale_x = length(MODEL_MATRIX[0].xyz);
	float scale_y = length(MODEL_MATRIX[1].xyz);

	vec3 world = origin + right * (VERTEX.x * scale_x) + up * (VERTEX.y * scale_y);
	POSITION = iso_clip(VIEW_MATRIX, PROJECTION_MATRIX, world);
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
