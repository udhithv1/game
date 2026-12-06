shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 color : source_color = vec4(0.2, 0.8, 1.0, 1.0);
uniform float fresnel_power = 3.0;

void fragment() {
	float fresnel = pow(1.0 - dot(NORMAL, VIEW), fresnel_power);
	ALBEDO = color.rgb;
	ALPHA = fresnel * 0.9 + 0.1;
	EMISSION = color.rgb * (fresnel * 2.0 + 0.5);
	ROUGHNESS = 0.1;
}
