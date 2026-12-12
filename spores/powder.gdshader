shader_type spatial;
render_mode cull_disabled;
uniform sampler2D cave_spill : hint_default_black, filter_linear, repeat_disable;
uniform float spill_gain = 1.0;
uniform sampler2D terrain_field : filter_linear,repeat_disable;
uniform sampler2D prints : filter_linear,repeat_disable;
uniform sampler2D noise_lattice : filter_linear,repeat_enable;
uniform bool has_prints = false;
uniform float deposited;
uniform vec4 pressed_color : source_color = vec4(.53725,.58039,.58824,1.);
uniform vec4 dust_color : source_color = vec4(.70980,.74902,.74118,1.);
uniform vec4 fresh_color : source_color = vec4(.85490,.86667,.82745,1.);
varying vec3 surface;
varying vec2 print_uv;
varying vec3 smooth_normal;
float noise2(vec2 p){
	vec2 i=floor(p),f=fract(p);
	f=f*f*(3.-2.*f);
	return textureLod(noise_lattice,(i+f+.5)/211.,0.).r;
}
vec4 state(vec2 uv){
	vec4 t=textureLod(prints,(uv*128.+1.)/130.,0.);
	float remaining=max(0.,t.r-max(0.,deposited-t.b));
	return vec4(remaining,t.g*(remaining/max(.0001,t.r)),0.,0.);
}
void vertex(){
	vec2 xz=(MODEL_MATRIX*vec4(VERTEX,1.)).xz;
	vec2 uv=(xz+60.)/120.;
	vec4 field=textureLod(terrain_field,(uv*256.+.5)/257.,0.);
	vec2 local=VERTEX.xz/15.+.5;
	print_uv=local;
	vec2 texel=vec2(1./257.,0.);
	vec2 tc=(uv*256.+.5)/257.;
	vec2 dx=textureLod(terrain_field,tc+texel,0.).rg-textureLod(terrain_field,tc-texel,0.).rg;
	vec2 dz=textureLod(terrain_field,tc+texel.yx,0.).rg-textureLod(terrain_field,tc-texel.yx,0.).rg;
	smooth_normal=normalize(mat3(VIEW_MATRIX)*vec3(-dx.x-dx.y,.9375,-dz.x-dz.y));
	vec4 mark=has_prints ? state(local) : vec4(0.);
	VERTEX.y=field.r+max(.003,field.g-mark.r+mark.g);
	surface=vec3(xz.x,VERTEX.y,xz.y);
}
void fragment(){
	vec2 p=surface.xz;
	vec4 mark=has_prints ? state(print_uv) : vec4(0.);
	vec2 field_uv=((p+60.)/120.*256.+.5)/257.;
	vec4 field=textureLod(terrain_field,field_uv,0.);
	float loose=max(0.,field.g-mark.r);
	float compression=clamp(field.b*.65+mark.r/max(.04,field.g)*1.4,0.,1.);
	float patch=noise2(p*1.9);
	float fracture=smoothstep(.35,.65,noise2(p*5.7+patch*2.));
	float rock_edge=.012+.038*patch+.04*compression*fracture;
	if(field.a<.98 || loose+mark.g<rock_edge){discard;}
	// Loose depth, not compaction alone, determines how difficult this surface is to cross.
	float bank=smoothstep(.07,.35,loose);
	float deep=smoothstep(.30,.50,loose);
	float fiber=noise2(vec2(p.x*16.+p.y*6.,p.y*3.)+patch*2.);
	float freshness=clamp(.12+.76*bank+.12*deep,0.,1.);
	vec3 diffuse=mix(dust_color.rgb,fresh_color.rgb,freshness);
	diffuse=mix(diffuse,pressed_color.rgb,compression*(1.-.8*bank));
	float edge_blend=smoothstep(rock_edge,rock_edge+.035,loose+mark.g);
	diffuse=mix(pressed_color.rgb,diffuse,edge_blend);
	float broken_detail=(1.-bank)*(.10+.16*compression)*(1.-fiber);
	float horizon=smoothstep(88.,145.,length(VERTEX));
	// Neutral absorption keeps the pale palette readable under the basin's raking sun.
	ALBEDO=.56*mix(diffuse,pressed_color.rgb,broken_detail+.24*horizon);


	vec2 spill_uv = ((surface.xz + 60.0) / 120.0 * 256.0 + 0.5) / 257.0;
	EMISSION = ALBEDO * texture(cave_spill, spill_uv).rgb * spill_gain;
	ROUGHNESS=mix(.96,.995,bank);
	SPECULAR=.09;
	vec3 normal=normalize(cross(dFdx(VERTEX),dFdy(VERTEX)));
	float facets=mix(.18+.45*compression,.025,bank);
	NORMAL=normalize(mix(smooth_normal,dot(normal,VIEW)<0. ? -normal : normal,facets));
}
