shader_type spatial;
render_mode unshaded, fog_disabled;

uniform sampler2D portal_tex : source_color, filter_linear, repeat_disable;

void fragment() {
	vec2 uv = clamp(SCREEN_UV, vec2(0.0), vec2(1.0));
	ALBEDO = textureLod(portal_tex, uv, 0.0).rgb;
}
