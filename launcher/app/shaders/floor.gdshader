shader_type spatial;
// The floor under a model: the backdrop's own colour, so that it isn't seen, darker where the model's shadow falls.
// All of it is drawn in the shadow's pass, as model.gdshader is.
render_mode ambient_light_disabled;

uniform vec3 backdrop = vec3(0.02);  // linear
uniform float shadow = 0.6;
uniform float fade_from = 2.0;
uniform float fade_to = 6.0;
varying vec2 at;


void vertex() {
	at = VERTEX.xz;
}


void fragment() {
	ALBEDO = vec3(1.0);
}


void light() {
	float reach = 1.0 - smoothstep(fade_from, fade_to, length(at));
	DIFFUSE_LIGHT += backdrop * (1.0 - shadow * reach * (1.0 - ATTENUATION));
}
