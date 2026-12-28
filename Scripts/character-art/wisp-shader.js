// Draws one pose of Wisp, Boro's ghost, with WebGL. Bud and Bloom are one shape each with flat
// eyes (shader.js); Wisp is a small figure: a body of smoothly joined ellipsoids that ends in
// a wavy hem, solid parts on it (eyes, mouth, spark, headphones) and blush dyed into the body.
// The camera, the key light and the reflection are those of shader.js.
// Wisp's shapes and poses are in wisp.js; make.py runs wisp.html in headless Chrome and saves the PNGs.
const NB = 6, NS = 10, NP = 4;
const FS = `#version 300 es
precision highp float; out vec4 O;
uniform vec2 res; uniform float zm,cy,ox; uniform int nb,ns,np;
uniform vec4 bc[${NB}],br[${NB}]; uniform vec2 brot[${NB}];           /* body parts: centre + how softly it joins, radii, cos/sin of the turn */
uniform vec4 sa[${NS}],sb[${NS}],sc[${NS}],srot[${NS}]; uniform vec3 scol[${NS}];  /* solid parts */
uniform vec4 pa[${NP}],pb[${NP}],pc[${NP}];                           /* dyed patches */
uniform vec3 A,ST,hem; uniform float gloss,edge,hold;
#define S(a,b,x) smoothstep(a,b,x)
float smin(float a,float b,float k){float h=max(k-abs(a-b),0.)/k;return min(a,b)-h*h*h*k/6.;}
float ell(vec3 p,vec3 r){float k0=length(p/r),k1=max(length(p/(r*r)),1e-6);return k0*(k0-1.)/k1;}
vec2 tr(vec2 p,vec2 cs){return vec2(cs.x*p.x+cs.y*p.y,-cs.y*p.x+cs.x*p.y);}   /* the point as a turned shape sees it */
// Distance to the body.
// hem (height, wave, waves around): the body ends there in a wavy edge, like a sheet.
float body(vec3 p){float d=1e5;for(int i=0;i<${NB};i++){if(i>=nb)break;vec3 q=p-bc[i].xyz;q.xy=tr(q.xy,brot[i]);float e=ell(q,br[i].xyz);d=i==0?e:smin(d,e,bc[i].w);}
 if(hem.z>0.)d=-smin(-d,p.y-hem.x-hem.y*cos(hem.z*atan(p.x,p.z)),.07);return d;}
float arc0(vec2 p,float an,float ra){vec2 s=vec2(sin(an),cos(an));p.x=abs(p.x);return (s.y*p.x>s.x*p.y)?length(p-s*ra):abs(length(p)-ra);}
// Distance to the nearest solid part and which one. Kinds: 0 ellipsoid, 1 arc (a stitch or a band, facing forward).
vec2 solids(vec3 p){float d=1e5,id=-1.;for(int i=0;i<${NS};i++){if(i>=ns)break;vec3 q=p-sa[i].xyz;float e;
  q.xz=tr(q.xz,srot[i].zw);q.xy=tr(q.xy,srot[i].xy);
  if(int(sa[i].w)==0)e=ell(q,sb[i].xyz);else e=length(vec2(arc0(q.xy,sb[i].y,sb[i].x),q.z))-sb[i].z;
  if(e<d){d=e;id=float(i);}}return vec2(d,id);}
// The body's colour at a point: A, with the patches dyed in.
vec3 dye(vec3 q){vec3 c=A;for(int i=0;i<${NP};i++){if(i>=np)break;float k=1.-S(1.-pa[i].w,1.+pa[i].w,length((q-pa[i].xyz)/pb[i].xyz));c=mix(c,pc[i].rgb,k*pc[i].a);}return c;}
float box(vec2 q,vec2 c,vec2 h,float s){vec2 d=abs(q-c)-h;return (1.-S(-s,s,d.x))*(1.-S(-s,s,d.y));}
// What the surface reflects: a soft sky, one bright soft box up left, a strip light on the right.
vec3 env(vec3 d){float u=d.y*.5+.5;vec3 c=mix(vec3(.30,.31,.38),vec3(.86,.9,1.),S(.2,1.,u));
 vec2 q=d.xy/max(d.z+1.15,.15);vec2 k=(q-vec2(-.40,.52));k=tr(k,vec2(cos(.5),sin(.5)));c+=vec3(9.)*(1.-S(.25,1.05,length(k/vec2(.30,.15))));c+=vec3(1.5,1.6,1.9)*box(q,vec2(.92,.1),vec2(.05,.5),.22);return c;}
float ao(vec3 p,vec3 n){float o=0.,s=1.;for(int i=1;i<6;i++){float h=.085*float(i);o+=(h-min(body(p+n*h),solids(p+n*h).x))*s;s*=.72;}return clamp(1.-1.25*o,0.,1.);}
const vec3 key=vec3(-.4082,.6940,.6124);
// A solid part: sc.z is its gloss; sc.w 1 = an eye (two painted glints), 2 = a light (the spark).
vec3 solidCol(vec3 p,vec3 rd,int i){
 vec2 e=vec2(.0012,0);float d0=solids(p).x;vec3 n=normalize(vec3(solids(p+e.xyy).x-d0,solids(p+e.yxy).x-d0,solids(p+e.yyx).x-d0));
 vec3 base=scol[i];float g=sc[i].z;int fl=int(sc[i].w);
 float df=clamp(dot(n,key)*.5+.5,0.,1.);df*=df;float Lm=clamp(df*.92+.16*(n.y*.5+.5)+.06,0.,1.);
 vec3 col=mix(base*.42,base,S(.08,.8,Lm));col=mix(col,base*1.15+.06,S(.62,1.05,Lm));
 float fz=.04+.6*pow(1.-max(dot(n,-rd),0.),5.);col+=env(reflect(rd,n))*fz*g*.55;
 if(fl==1){vec3 l=p-sa[i].xyz;l.xz=tr(l.xz,srot[i].zw);l.xy=tr(l.xy,srot[i].xy);l/=sb[i].xyz;
  float g1=1.-S(.82,1.12,length((l.xy-vec2(.26,.36))/vec2(.33,.27)));float g2=1.-S(.7,1.2,length((l.xy-vec2(-.30,-.40))/vec2(.15,.13)));
  col=mix(col,vec3(1.),g1);col=mix(col,vec3(.75,.8,1.),g2*.55);}
 if(fl==2){float c=max(dot(n,-rd),0.);col=base*(1.25+.9*c*c)+vec3(.5)*pow(c,6.);}
 return col;}
vec4 shade(vec2 uv){
 vec3 ro=vec3(0,.95,6.),ta=vec3(0,-.02,0),f=normalize(ta-ro),r=normalize(cross(f,vec3(0,1,0))),u=cross(r,f);vec3 rd=normalize(uv.x*r+uv.y*u+4.15*f);
 float t=3.9;bool hit=false;for(int i=0;i<100;i++){vec3 p=ro+rd*t;float m=min(body(p),solids(p).x);if(m<.001){hit=true;break;}t+=m*.85;if(t>8.4)break;}
 if(!hit)return vec4(0);
 vec3 p=ro+rd*t,col;vec2 s=solids(p);
 if(s.x<.0015)col=solidCol(p,rd,int(s.y));
 else{if(hold>.5)return vec4(0);   /* props only: the body hides what is behind it and is not drawn */
  vec2 h=vec2(.0015,0);vec3 n=normalize(vec3(body(p+h.xyy)-body(p-h.xyy),body(p+h.yxy)-body(p-h.yxy),body(p+h.yyx)-body(p-h.yyx)));
  // Soft light, a reflection, and a rim so it reads on a dark boro. ST is the shadow side's tint.
  vec3 base=dye(p),dp=base*ST;float o=ao(p,n);
  float df=clamp(dot(n,key)*.5+.5,0.,1.);df*=df;float th=clamp(-body(p-n*.32)/.32,0.,1.);
  float Lm=clamp(df*.92+.16*(n.y*.5+.5)+.06,0.,1.)*mix(.70,1.,o);
  col=mix(dp*.66,base,S(.08,.80,Lm));col=mix(col,base*1.16+.09*vec3(1.,.97,.92),S(.62,1.05,Lm));
  float fz=pow(1.-max(dot(n,-rd),0.),3.);
  col+=base*(1.-th)*.10+mix(base,vec3(1.),.3)*fz*.34*S(-.6,.5,n.x*.6-n.y*.2+.2);
  col+=mix(base,vec3(1.),.2)*S(.15,-.95,n.y)*.16;
  col+=env(reflect(rd,n))*(.04+.55*pow(1.-max(dot(n,-rd),0.),5.))*mix(.6,1.,o)*gloss;
  // The body is nearly white: its outline takes a little of the shade, so it also reads on a light boro.
  col=mix(col,dp,edge*S(.45,1.,1.-max(dot(n,-rd),0.)));}
 col=col/(1.+max(max(col.r,max(col.g,col.b))-.86,0.)*.75);
 return vec4(pow(clamp(col,0.,1.),vec3(1./2.2)),1.);}
void main(){vec4 c=vec4(0);const int N=4;for(int i=0;i<N;i++)for(int j=0;j<N;j++){vec2 q=gl_FragCoord.xy+(vec2(i,j)+.5)/float(N)-.5;vec4 s=shade((2.*q-res)/res.y*zm+vec2(-ox,cy));c+=vec4(s.rgb*s.a,s.a);}O=c/float(N*N);}`;
const lin = h => [1, 3, 5].map(i => Math.pow(parseInt(h.substr(i, 2), 16) / 255, 2.2));
let cv, gl, pr;
function init() {
  cv = document.createElement('canvas');
  gl = cv.getContext('webgl2', { alpha: true, premultipliedAlpha: true, preserveDrawingBuffer: true, antialias: false });
  const sh = (t, s) => { const x = gl.createShader(t); gl.shaderSource(x, s); gl.compileShader(x); if (!gl.getShaderParameter(x, gl.COMPILE_STATUS)) throw gl.getShaderInfoLog(x); return x; };
  pr = gl.createProgram();
  gl.attachShader(pr, sh(gl.VERTEX_SHADER, `#version 300 es
in vec2 a;void main(){gl_Position=vec4(a,0,1);}`));
  gl.attachShader(pr, sh(gl.FRAGMENT_SHADER, FS));
  gl.linkProgram(pr);
  if (!gl.getProgramParameter(pr, gl.LINK_STATUS)) throw gl.getProgramInfoLog(pr);
  gl.useProgram(pr);
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
  const l = gl.getAttribLocation(pr, 'a'); gl.enableVertexAttribArray(l); gl.vertexAttribPointer(l, 2, gl.FLOAT, false, 0, 0);
}
const pad = (rows, n, w) => { const a = new Float32Array(n * w); rows.forEach((r, i) => a.set(r, i * w)); return a; };
const cs = a => [Math.cos(a || 0), Math.sin(a || 0)];
/// One pose as a PNG data URL, w x h pixels, transparent around the character.
/// o: { body, solids, patches, A, C, gloss, edge, hem, zm, cy, ox } (see wisp.js). hold: draw the solid parts only (the
/// body still hides what is behind it): props.js lays those over the stills of Bud and Bloom.
function render(o, w, h) {
  if (o.body.length > NB || o.solids.length > NS || o.patches.length > NP) throw 'too many shapes: ' + [o.body.length, o.solids.length, o.patches.length];
  cv.width = w; cv.height = h; gl.viewport(0, 0, w, h);
  const U = n => gl.getUniformLocation(pr, n);
  gl.uniform2f(U('res'), w, h);
  gl.uniform1f(U('zm'), o.zm || 1); gl.uniform1f(U('cy'), o.cy || 0); gl.uniform1f(U('ox'), o.ox || 0);
  gl.uniform1i(U('nb'), o.body.length); gl.uniform1i(U('ns'), o.solids.length); gl.uniform1i(U('np'), o.patches.length);
  gl.uniform4fv(U('bc'), pad(o.body.map(b => [...b.c, b.k]), NB, 4));
  gl.uniform4fv(U('br'), pad(o.body.map(b => [...b.r, 0]), NB, 4));
  gl.uniform2fv(U('brot'), pad(o.body.map(b => cs(b.rot)), NB, 2));
  gl.uniform4fv(U('sa'), pad(o.solids.map(s => [...s.c, s.t]), NS, 4));
  gl.uniform4fv(U('sb'), pad(o.solids.map(s => s.b), NS, 4));
  gl.uniform4fv(U('sc'), pad(o.solids.map(s => [0, 0, s.g, s.f]), NS, 4));
  gl.uniform4fv(U('srot'), pad(o.solids.map(s => [...cs(s.rz), ...cs(s.ry)]), NS, 4));
  gl.uniform3fv(U('scol'), pad(o.solids.map(s => lin(s.col)), NS, 3));
  gl.uniform4fv(U('pa'), pad(o.patches.map(p => [...p.c, p.soft]), NP, 4));
  gl.uniform4fv(U('pb'), pad(o.patches.map(p => [...p.r, 0]), NP, 4));
  gl.uniform4fv(U('pc'), pad(o.patches.map(p => [...lin(p.col), p.a]), NP, 4));
  const a = lin(o.A), c = lin(o.C);
  gl.uniform3f(U('A'), ...a); gl.uniform3f(U('ST'), ...a.map((v, i) => Math.min(c[i] / Math.max(v, 1e-3), 1.2)));
  gl.uniform1f(U('gloss'), o.gloss ?? 1); gl.uniform1f(U('edge'), o.edge || 0); gl.uniform3f(U('hem'), ...(o.hem || [0, 0, 0]));
  gl.uniform1f(U('hold'), o.hold ? 1 : 0);
  gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT); gl.drawArrays(gl.TRIANGLES, 0, 3); gl.finish();
  return cv.toDataURL('image/png');
}
