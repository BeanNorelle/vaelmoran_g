shader_type spatial;
varying vec3 stone;
void vertex(){ stone=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz; }
float hash(vec2 p){return fract(sin(dot(mod(p,213.),vec2(27.61,71.23)))*4375.71);}
float noise(vec2 p){
	vec2 i=floor(p),f=fract(p);
	f=f*f*(3.-2.*f);
	return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
void fragment(){
	vec2 p=stone.xz;
	float bedding=noise(p*vec2(.8,2.)+noise(p*.3)*2.);
	float grain=noise(p*6.)*.6+noise(p*17.)*.4;
	float pad=1.-smoothstep(8.,13.,distance(p,vec2(42.,-42.)));
	ALBEDO=vec3(.235,.244,.254)*(0.62+.27*noise(p*.13)+.26*bedding+.24*grain)+pad*.074;
	ROUGHNESS=.94;
}
