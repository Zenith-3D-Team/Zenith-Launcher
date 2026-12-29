shader_type spatial;
// Every model in the model viewer, drawn as Zenith draws a machine that stands still: its materials are
// client/shaders/factorio_material.gdshaderinc's and its light Looks.noon_rig()'s, both worked out here.
//
// The launcher's renderer (Compatibility) draws a light with a shadow in a pass of its own and adds that to the picture
// after the colours are made ready for the screen, which is too bright wherever something else lights the same spot. So
// that one pass draws everything, and the first one nothing: fragment() works the colour out, light() adds the shadow.
// Pictures come as they are stored, so they are made linear here (lin()); colours in uniforms are linear already.
//
// model_look.gd makes the other kinds of it by changing the next lines: two-sided, cut out (CUT), see-through (GLASS).
render_mode cull_back, ambient_light_disabled;
//KIND

// The light (data/zenith_look.json), in the world's directions.
uniform vec3 sun = vec3(1.0);
uniform vec3 to_sun = vec3(0.0, 1.0, 0.0);
uniform float sun_specular = 0.5;
uniform vec3 fill = vec3(0.0);
uniform vec3 to_fill = vec3(0.0, 1.0, 0.0);
uniform float fill_specular = 0.25;
uniform vec3 sky = vec3(0.25);
uniform vec3 ground = vec3(0.25);
uniform float exposure = 1.0;

// The material as its file has it.
uniform vec4 paint = vec4(1.0);
uniform float roughness = 1.0;
uniform float metallic = 0.0;
uniform bool pictured = false;
uniform bool crisp = false;  // its picture has square pixels
uniform bool rough_pictured = false;
uniform bool rough_crisp = false;
uniform bool bumped = false;
uniform float normal_scale = 1.0;
uniform sampler2D picture : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D picture_crisp : filter_nearest_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D rough_picture : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D rough_picture_crisp : filter_nearest_mipmap, repeat_enable, hint_default_white;
uniform sampler2D normal_picture : filter_linear_mipmap, repeat_enable, hint_normal;
uniform sampler2D shade_picture : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D glow_picture : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform float cut_at = 0.5;

// What Zenith makes of it.
uniform bool pbr = false;  // drawn as the file says, without Factorio's shading
uniform bool parts = false;  // TEXCOORD_4 and _5 are a part's colour and how much of it there is
uniform bool shaded = false;  // COLOR is a tint, its alpha how open the corner is
uniform float shade_strength = 1.0;  // above 1 a power
uniform float grime = 0.0;
uniform bool matt = false;  // ore: plain diffuse light
uniform vec3 glow = vec3(0.0);
uniform float lit = 0.0;  // how much it glows: a machine standing still doesn't
uniform bool dims = false;  // its paint goes dark with its glow
uniform bool fades = false;  // it is gone without its glow
uniform float turret = 0.0;  // Factorio's orange on a turret: 1 where the paint is like it, 2 where turret_mask says
uniform sampler2D turret_mask : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_black;

// A belt's surface.
uniform bool belt = false;
uniform int belt_shape = 0;  // 1 a curve to the left, 2 to the right
uniform float belt_way = 1.0;  // -1: it runs towards +Z
uniform float belt_speed = 1.875;  // tiles a second: a fast belt's slats are fainter
uniform vec3 chevron = vec3(0.0);
uniform float chevron_period = 0.5;

const float PART_RANGE = 4.0;
const float PART_SHARE = 0.25;
const vec2 PART_LIGHT = vec2(0.95, 0.6);  // a part's own colour on its sides and on top
const vec3 GRIME = vec3(0.0152, 0.0116, 0.0086);
const float GRIME_HEIGHT = 0.45;
const float BELT_PERIOD = 0.25;
const vec3 TURRET = vec3(1.0, 0.3564, 0.0545);

varying vec4 part;
varying vec3 at;
varying vec3 at_normal;
varying float height;
// From fragment() to light(): what the sun gives, and everything else.
varying vec3 sunlit;
varying vec3 steady;


vec3 lin(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}


void vertex() {
	part = CUSTOM1;
	at = VERTEX;
	at_normal = NORMAL;
	height = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}


float to_the_fifth(float u) {
	float m = 1.0 - u;
	return m * m * m * m * m;
}


// Godot's Burley diffuse and GGX highlight, for a light of colour 1.
void lit_by(vec3 l, vec3 n, vec3 v, float rough, vec3 f0, float metal, out float diffuse, out vec3 highlight) {
	float nl = max(dot(n, l), 0.0);
	float nv = max(dot(n, v), 1e-4);
	vec3 h = normalize(l + v);
	float nh = clamp(dot(n, h), 0.0, 1.0);
	float lh = clamp(dot(l, h), 0.0, 1.0);
	float edge = 2.0 * lh * lh * rough - 0.5;
	diffuse = matt ? nl : nl * (1.0 + edge * to_the_fifth(nv)) * (1.0 + edge * to_the_fifth(nl));
	float a = max(rough * rough, 1e-3);
	float d = a / (1.0 - nh * nh + nh * nh * a * a);
	float g = min(0.5 / max(mix(2.0 * nl * nv, nl + nv, a), 1e-4), 1.0);
	float f90 = clamp(dot(f0, vec3(16.5)), metal, 1.0);
	highlight = nl * d * d * g * (f0 + (f90 - f0) * to_the_fifth(lh));
}


// What a surface this rough mirrors of the sky and the ground (a GGX lobe over the two halves, within 0.04 of it).
vec3 mirrored(float up, float rough) {
	float wide = mix(0.08, 1.35, smoothstep(0.0, 1.0, rough));
	return mix(ground, sky, smoothstep(-wide, wide, up));
}


void fragment() {
	vec4 tex = vec4(1.0);
	if (pictured) {
		tex = crisp ? texture(picture_crisp, UV) : texture(picture, UV);
		tex.rgb = lin(tex.rgb);
	}
#ifdef CUT
	if (paint.a * tex.a < cut_at) {
		discard;
	}
#endif
	bool room = part.a <= PART_SHARE + 0.0001;
	float share = !parts ? 0.0 : clamp(room ? part.a / PART_SHARE : part.a, 0.0, 1.0);
	vec3 base = paint.rgb * tex.rgb;
	vec3 col = mix(base, max(part.rgb, vec3(0.0)) * (room ? PART_RANGE : 1.0), share);
	if (pictured || pbr) {
		share = 1.0;
		col = base;
	}
	if (shaded) {
		col *= max(COLOR.rgb, vec3(0.0));
	}
	float open = shaded ? clamp(COLOR.a, 0.0, 1.0) : 1.0;
	float crevice = pictured || pbr ? 0.0 : 1.0 - open;
	float own = pbr ? 0.0 : share;  // Factorio's paint: mostly diffuse, whatever it is made of
	float rough = mix(roughness, 0.85, own);
	float metal = metallic * mix(1.0, 0.1, own);
	float file_metal = 1.0;
	if (rough_pictured) {
		vec3 orm = rough_crisp ? texture(rough_picture_crisp, UV).rgb : texture(rough_picture, UV).rgb;
		file_metal = orm.b;
		rough = roughness * orm.g;
		metal = metallic * orm.b * (pbr ? 1.0 : 0.1);
	}
	float painted_shade = matt ? 1.0 : texture(shade_picture, UV).r;
	if (!pbr) {
		open *= painted_shade;
		painted_shade = 1.0;
	}

	vec3 n = normalize(NORMAL);
	if (bumped) {
		vec3 nm = texture(normal_picture, UV).rgb * 2.0 - 1.0;
		if (nm.z < -0.998) {  // only two of its three channels are kept
			nm.z = sqrt(max(0.0, 1.0 - dot(nm.xy, nm.xy)));
		}
		nm.xy *= normal_scale;
		vec3 dx = dFdx(VERTEX);
		vec3 dy = cross(dFdy(VERTEX), n);
		vec2 ux = dFdx(UV);
		vec2 uy = dFdy(UV);
		vec3 along = dy * ux.x + cross(n, dx) * uy.x;
		vec3 down = dy * ux.y + cross(n, dx) * uy.y;
		float hand = dot(dx, dy) < 0.0 ? -1.0 : 1.0;
		float unit = hand * inversesqrt(max(max(dot(along, along), dot(down, down)), 1e-20));
		n = normalize(mat3(along * unit, -down * unit, n) * nm);
	}
	vec3 v = (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz;
	n = (INV_VIEW_MATRIX * vec4(n, 0.0)).xyz;
	if (!(dot(n, n) > 0.25)) {
		n = vec3(0.0, 1.0, 0.0);
	}

	// A colour without a part's: a little greyed and darker.
	col = mix(mix(vec3(dot(col, vec3(0.299, 0.587, 0.114))), col, 0.82) * 0.86, col, share);
	// Grime in the corners and at the foot: the mean of the game's, which is patchy.
	float dirt = grime * mix(1.0, 0.6, share) * clamp(crevice * 1.4 + 0.8 - 0.8 * smoothstep(0.0, GRIME_HEIGHT, height), 0.0, 1.0);
	col = mix(col, GRIME, dirt * 0.85);
	metal = mix(metal, 0.1, dirt * 0.85);
	rough = mix(rough, 0.95, dirt * 0.85);

	if (belt && !pictured) {
		float s = -at.z;
		float across = at.x;
		if (belt_shape > 0) {
			float side = belt_shape == 1 ? 1.0 : -1.0;
			vec2 d = at.xz - vec2(-0.5 * side, -0.5);
			s = atan(-d.y, d.x * side) / 1.5707963 + 0.5;
			across = length(d) - 0.5;
		}
		float along = (fract((s + 0.1625) / chevron_period) - 0.5) * chevron_period * belt_way;
		float aa = max(fwidth(s), 0.004);
		float stroke = 1.0 - smoothstep(0.04 - aa, 0.04 + aa, abs(along - 0.05 + abs(across) * 0.67));
		stroke *= (1.0 - smoothstep(0.15 - aa, 0.15 + aa, abs(across))) * smoothstep(0.6, 0.9, normalize(at_normal).y)
			* (1.0 - smoothstep(0.03, 0.06, aa));
		float phase = fract(s / BELT_PERIOD);
		float slat = smoothstep(0.0, 0.08, phase) * (1.0 - smoothstep(0.62, 0.78, phase));
		float seam = 1.0 - smoothstep(0.0, 0.06, phase) * (1.0 - smoothstep(0.9, 1.0, phase));
		float strong = clamp(1.15 - belt_speed * 0.09, 0.45, 1.0) * (1.0 - smoothstep(0.25, 0.6, fwidth(s) / BELT_PERIOD));
		col *= 1.0 + strong * (0.45 * slat - 0.45 * seam - 0.12);
		col = mix(col, chevron, stroke);
	}

	float shade = shade_strength > 1.0 ? pow(open, shade_strength) : mix(1.0, open, shade_strength);
	vec3 before = col;
	col *= mix(1.0, shade, 0.65);
	if (turret > 1.5) {
		col *= mix(vec3(1.0), TURRET, texture(turret_mask, UV).r);
	} else if (turret > 0.5) {
		float ochre = smoothstep(0.24, 0.44, (col.r - col.b) / max(max(col.r, max(col.g, col.b)), 0.02)) * smoothstep(0.015, 0.05, col.r)
			* step(col.g, col.r) * smoothstep(0.05, 0.30, (col.r - col.g) / max(col.r - col.b, 0.0001));
		col = mix(col, TURRET * clamp(col.r / 0.35, 0.0, 1.6), ochre);
		float white = smoothstep(0.28, 0.62, min(before.r, min(before.g, before.b))) * (1.0 - smoothstep(0.15, 0.80, file_metal));
		col *= mix(vec3(1.0), TURRET, white);
	}
	if (!pbr) {
		col *= mix(1.0, mix(PART_LIGHT.x, PART_LIGHT.y, clamp(n.y, 0.0, 1.0)), share);
	}
	if (dims) {
		col *= mix(0.3, 1.0, lit);
	}

	rough = clamp(rough, 0.0, 1.0);
	metal = clamp(metal, 0.0, 1.0);
	float ambient_open = shade * painted_shade;
	float direct_open = 1.0 - 0.3 * (1.0 - shade);
	float specular = mix(0.5, 0.2, own);
	vec3 f0 = mix(vec3(0.16 * specular * specular), col, metal);
	float nv = clamp(dot(n, v), 1e-4, 1.0);
	// How much of what it mirrors is seen (Karis's fit), and the light that bounces more than once.
	vec4 r = rough * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
	vec2 seen = vec2(-1.04, 1.04) * (min(r.x * r.x, exp2(-9.28 * nv)) * r.x + r.y) + r.zw;
	vec3 bounce = 1.0 + f0 * (1.0 / max(seen.x + seen.y, 0.05) - 1.0);

	vec3 around = mix(ground, sky, 0.5 + 0.5 * n.y) * ambient_open;
	vec3 ray = mix(reflect(-v, n), n, rough * rough);
	float horizon = min(1.0 + dot(ray, n), 1.0);
	float hidden = min(dot(around, vec3(0.3, 0.59, 0.11)) * 8.0, 1.0);
	hidden = max(min((1.0 - rough) * metal * hidden * 10.0, 1.0), hidden);
	vec3 mirror = mirrored(normalize(ray).y, rough) * horizon * horizon * hidden;
	mirror *= bounce * (f0 * seen.x + clamp(50.0 * f0.g, metal, 1.0) * seen.y);

	vec3 body = col * (1.0 - metal);
	float diffuse;
	vec3 highlight;
	lit_by(to_fill, n, v, rough, f0, metal, diffuse, highlight);
	steady = body * around + mirror + fill * direct_open * (body * diffuse + highlight * bounce * fill_specular);
	steady += glow * lin(texture(glow_picture, UV).rgb) * lit * lit;
	lit_by(to_sun, n, v, rough, f0, metal, diffuse, highlight);
	sunlit = sun * direct_open * (body * diffuse + highlight * bounce * sun_specular);

	ALBEDO = vec3(1.0);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
#ifdef GLASS
	ALPHA = paint.a * tex.a * (fades ? lit : 1.0);
#endif
}


void light() {
	DIFFUSE_LIGHT += (steady + sunlit * ATTENUATION) * exposure;
}
