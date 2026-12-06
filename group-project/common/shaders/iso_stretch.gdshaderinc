// Clip-space vertical stretch for the 45-degree orthographic camera (board item #17).
//
// At a 45-degree pitch, a cell's depth axis and a sprite's height both project at
// cos(45) = 0.707, so the whole image needs a 1/cos(45) = sqrt(2) vertical stretch for
// a cell to land square. Doing it in clip space keeps world units square, costs no
// resolution (no stretched blit) and survives camera yaw, but it is a convention:
// EVERY material in the 3D world must go through `iso_clip()`. A StandardMaterial3D
// dropped into the world will render squashed next to everything else.

const float ISO_STRETCH = 1.4142135623730951;

// World-space vertex -> stretched clip position. Call from vertex() and assign POSITION.
//
// `shadow_pass` must be the caller's `IN_SHADOW_PASS`, and it is not optional: a shader
// that hardcodes `false` reintroduces #101. Godot runs vertex() again to fill the sun's
// shadow map, and in that pass `view` and `projection` are the *light's*, not the camera's.
// Stretching there writes every caster into the shadow map scaled along the light's
// vertical axis, while receivers look their shadow up at the real unstretched position --
// so shadows land beside their casters, by an amount that grows with distance from the
// centre of the single orthogonal shadow map, and near the top of the screen a sprite's own
// shadow falls back across it and darkens it.
//
// The stretch is a camera-framing convention, so it belongs only in the camera's pass. The
// shadow map is not framed for the player and does not want it.
vec4 iso_clip(mat4 view, mat4 projection, vec3 world_vertex, bool shadow_pass) {
	vec4 clip = projection * view * vec4(world_vertex, 1.0);
	if (!shadow_pass) {
		clip.y *= ISO_STRETCH;
	}
	return clip;
}
