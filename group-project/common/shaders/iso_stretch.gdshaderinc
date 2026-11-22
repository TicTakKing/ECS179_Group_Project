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
vec4 iso_clip(mat4 view, mat4 projection, vec3 world_vertex) {
	vec4 clip = projection * view * vec4(world_vertex, 1.0);
	clip.y *= ISO_STRETCH;
	return clip;
}
