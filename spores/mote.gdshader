shader_type spatial;
render_mode unshaded,cull_disabled,shadows_disabled,depth_draw_never,fog_disabled,blend_mix;
uniform vec4 mote_tint : source_color = vec4(0.64, 0.76, 0.78, 1.0);
void vertex(){
	MODELVIEW_MATRIX=VIEW_MATRIX*mat4(INV_VIEW_MATRIX[0],INV_VIEW_MATRIX[1],INV_VIEW_MATRIX[2],MODEL_MATRIX[3]);
	VERTEX.xy*=length(MODEL_MATRIX[0].xyz);
	float phase = dot(MODEL_MATRIX[3].xz, vec2(1.7, 2.3));
	VERTEX.xy += vec2(sin(TIME * 0.74 + phase), cos(TIME * 0.43 + phase)) * 0.027;
}
void fragment(){
	vec2 disk = UV * 2.0 - 1.0;
	float r2 = dot(disk, disk);
	if (r2 >= 1.0) { discard; }
	float halo = exp(-4.3 * r2) * (1.0 - smoothstep(0.58, 1.0, r2));
	ALBEDO = mote_tint.rgb * (0.76 + 0.38 * exp(-12.0 * r2));
	ALPHA = COLOR.a * halo;
}
