shader_type spatial;

uniform sampler2D portal_tex;

void fragment() {
    vec2 uv = UV;

    uv.x = 1.0 - uv.x;

    ALBEDO = texture(portal_tex, uv).rgb;
}