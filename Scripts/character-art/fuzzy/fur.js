// Draws one pose of a fuzzy (plush) Boro character option with WebGL.
// The body is a soft shape (smoothly joined ellipsoids) covered in fur: the ray is marched
// through a thin shell above the skin, where strands come from 3D noise and thin out towards
// the tips. Eyes, mouths and accessories are solid shapes inside or on top of the fur, and
// coloured patches (belly, face, blush) are dyed into it.
// The characters and their poses are in chars.js; make.py runs this in headless Chrome.
const NF = 14, NS = 18, NP = 12;
const FS = `#version 300 es
precision highp float; out vec4 O;
uniform vec2 res; uniform float zm,cy,ox; uniform int nf,ns,np,SS;
uniform vec4 fc[${NF}],fr[${NF}]; uniform vec2 frot[${NF}];           /* fur ellipsoids: centre + blend, radii, cos/sin of the turn */
uniform vec4 sa[${NS}],sb[${NS}],sc[${NS}],srot[${NS}]; uniform vec3 scol[${NS}];  /* solid shapes */
uniform vec4 pa[${NP}],pb[${NP}],pc[${NP}]; uniform vec2 prot[${NP}]; uniform float pl[${NP}];  /* fur patches */
uniform vec3 A,ST,hem; uniform float L,F,droop,dk,gloss; uniform vec2 fade;   /* L = 0: no fur, a smooth body */
#define S(a,b,x) smoothstep(a,b,x)
float smin(float a,float b,float k){float h=max(k-abs(a-b),0.)/k;return min(a,b)-h*h*h*k/6.;}
float ell(vec3 p,vec3 r){float k0=length(p/r),k1=max(length(p/(r*r)),1e-6);return k0*(k0-1.)/k1;}
vec2 tr(vec2 p,vec2 cs){return vec2(cs.x*p.x+cs.y*p.y,-cs.y*p.x+cs.x*p.y);}   /* the point as a turned shape sees it */
float h13(vec3 p){p=fract(p*.1031);p+=dot(p,p.zyx+31.32);return fract((p.x+p.y)*p.z);}
float vn(vec3 x){vec3 i=floor(x),f=fract(x);f=f*f*(3.-2.*f);
 return mix(mix(mix(h13(i),h13(i+vec3(1,0,0)),f.x),mix(h13(i+vec3(0,1,0)),h13(i+vec3(1,1,0)),f.x),f.y),
            mix(mix(h13(i+vec3(0,0,1)),h13(i+vec3(1,0,1)),f.x),mix(h13(i+vec3(0,1,1)),h13(i+vec3(1,1,1)),f.x),f.y),f.z);}
// Distance to the skin under the fur.
// hem (height, wave, waves around): the body ends there in a wavy edge, like a sheet.
float body(vec3 p){float d=1e5;for(int i=0;i<${NF};i++){if(i>=nf)break;vec3 q=p-fc[i].xyz;q.xy=tr(q.xy,frot[i]);float e=ell(q,fr[i].xyz);d=i==0?e:smin(d,e,fc[i].w);}
 if(hem.z>0.)d=-smin(-d,p.y-hem.x-hem.y*cos(hem.z*atan(p.x,p.z)),.07);return d;}
float arc0(vec2 p,float an,float ra){vec2 s=vec2(sin(an),cos(an));p.x=abs(p.x);return (s.y*p.x>s.x*p.y)?length(p-s*ra):abs(length(p)-ra);}
// Distance to the nearest solid shape and which one. Kinds: 0 ellipsoid, 1 arc (a stitch or a
// ring, facing forward), 2 capsule, 3 cap (the part of an ellipsoid above a height), 4 ring lying flat (a collar).
vec2 solids(vec3 p){float d=1e5,id=-1.;for(int i=0;i<${NS};i++){if(i>=ns)break;int T=int(sa[i].w);vec3 q=p-sa[i].xyz;float e;
  if(T==2){vec3 ba=sb[i].xyz;float h=clamp(dot(q,ba)/dot(ba,ba),0.,1.);e=length(q-ba*h)-sb[i].w;}
  else{q.xz=tr(q.xz,srot[i].zw);q.xy=tr(q.xy,srot[i].xy);
   if(T==0)e=ell(q,sb[i].xyz);
   else if(T==1)e=length(vec2(arc0(q.xy,sb[i].y,sb[i].x),q.z))-sb[i].z;
   else if(T==3)e=max(ell(q,sb[i].xyz),sb[i].w-q.y);
   else{q.z/=sb[i].z;e=length(vec2(length(q.xz)-sb[i].x,q.y))-sb[i].y;}}
  if(e<d){d=e;id=float(i);}}return vec2(d,id);}
// The fur's colour at a point of the skin, and how long the fur is there (1 = full length).
vec3 furCol(vec3 q,out float lm){vec3 c=A;lm=1.;for(int i=0;i<${NP};i++){if(i>=np)break;vec3 l=q-pa[i].xyz;l.xy=tr(l.xy,prot[i]);
  float k=1.-S(1.-pa[i].w,1.+pa[i].w,length(l/pb[i].xyz));c=mix(c,pc[i].rgb,k*pc[i].a);lm=mix(lm,pl[i],k*pb[i].w);}return c;}
float box(vec2 q,vec2 c,vec2 h,float s){vec2 d=abs(q-c)-h;return (1.-S(-s,s,d.x))*(1.-S(-s,s,d.y));}
vec3 env(vec3 d){float u=d.y*.5+.5;vec3 c=mix(vec3(.30,.31,.38),vec3(.86,.9,1.),S(.2,1.,u));
 vec2 q=d.xy/max(d.z+1.15,.15);vec2 k=(q-vec2(-.40,.52));k=tr(k,vec2(cos(.5),sin(.5)));c+=vec3(9.)*(1.-S(.25,1.05,length(k/vec2(.30,.15))));c+=vec3(1.5,1.6,1.9)*box(q,vec2(.92,.1),vec2(.05,.5),.22);return c;}
float ao(vec3 p,vec3 n){float o=0.,s=1.;for(int i=1;i<6;i++){float h=.085*float(i);o+=(h-min(body(p+n*h),solids(p+n*h).x))*s;s*=.72;}return clamp(1.-1.25*o,0.,1.);}
const vec3 key=vec3(-.4082,.6940,.6124);
vec3 solidCol(vec3 p,vec3 rd,int i){
 vec2 e=vec2(.0012,0);float d0=solids(p).x;vec3 n=normalize(vec3(solids(p+e.xyy).x-d0,solids(p+e.yxy).x-d0,solids(p+e.yyx).x-d0));
 vec3 base=scol[i];float g=sc[i].z;int fl=int(sc[i].w);
 float df=clamp(dot(n,key)*.5+.5,0.,1.);df*=df;float Lm=clamp(df*.92+.16*(n.y*.5+.5)+.06,0.,1.);
 vec3 col=mix(base*.42,base,S(.08,.8,Lm));col=mix(col,base*1.15+.06,S(.62,1.05,Lm));
 float fz=.04+.6*pow(1.-max(dot(n,-rd),0.),5.);col+=env(reflect(rd,n))*fz*g*.55;
 if(fl==1){vec3 l=p-sa[i].xyz;l.xz=tr(l.xz,srot[i].zw);l.xy=tr(l.xy,srot[i].xy);l/=sb[i].xyz;   /* an eye: two painted glints */
  float g1=1.-S(.82,1.12,length((l.xy-vec2(.26,.36))/vec2(.33,.27)));float g2=1.-S(.7,1.2,length((l.xy-vec2(-.30,-.40))/vec2(.15,.13)));
  col=mix(col,vec3(1.),g1);col=mix(col,vec3(.75,.8,1.),g2*.55);}
 if(fl==2){float c=max(dot(n,-rd),0.);col=base*(1.25+.9*c*c)+vec3(.5)*pow(c,6.);}                /* a light */
 return col;}
vec4 shade(vec2 uv){
 vec3 ro=vec3(0,.95,6.),ta=vec3(0,-.02,0),f=normalize(ta-ro),r=normalize(cross(f,vec3(0,1,0))),u=cross(r,f);vec3 rd=normalize(uv.x*r+uv.y*u+4.15*f);
 float t=3.9;bool hit=false;for(int i=0;i<100;i++){vec3 p=ro+rd*t;float m=min(body(p)-L,solids(p).x);if(m<.001){hit=true;break;}t+=m*.85;if(t>8.4)break;}
 if(!hit)return vec4(0);
 float y0=(ro+rd*t).y;
 if(L<=0.){   /* a smooth body: soft light, a reflection, a rim so it reads on a dark boro */
  vec3 p=ro+rd*t,col;vec2 s=solids(p);
  if(s.x<.0015)col=solidCol(p,rd,int(s.y));
  else{vec2 h=vec2(.0015,0);vec3 n=normalize(vec3(body(p+h.xyy)-body(p-h.xyy),body(p+h.yxy)-body(p-h.yxy),body(p+h.yyx)-body(p-h.yyx)));
   float lm;vec3 base=furCol(p,lm),dp=base*ST;float o=ao(p,n);
   float df=clamp(dot(n,key)*.5+.5,0.,1.);df*=df;float th=clamp(-body(p-n*.32)/.32,0.,1.);
   float Lm=clamp(df*.92+.16*(n.y*.5+.5)+.06,0.,1.)*mix(.70,1.,o);
   col=mix(dp*.66,base,S(.08,.80,Lm));col=mix(col,base*1.16+.09*vec3(1.,.97,.92),S(.62,1.05,Lm));
   float fz=pow(1.-max(dot(n,-rd),0.),3.);
   col+=base*(1.-th)*.10+mix(base,vec3(1.),.3)*fz*.34*S(-.6,.5,n.x*.6-n.y*.2+.2);
   col+=mix(base,vec3(1.),.2)*S(.15,-.95,n.y)*.16;
   col+=env(reflect(rd,n))*(.04+.55*pow(1.-max(dot(n,-rd),0.),5.))*mix(.6,1.,o)*gloss;}
  col=col/(1.+max(max(col.r,max(col.g,col.b))-.86,0.)*.75);
  return vec4(pow(clamp(col,0.,1.),vec3(1./2.2)),fade.y>0.?S(fade.x,fade.x+fade.y,y0):1.);}
 vec3 acc=vec3(0);float al=0.,ds=L/9.,aov=1.;bool need=true;const float e=.004;
 for(int i=0;i<240;i++){
  vec3 p=ro+rd*t;vec2 s=solids(p);
  if(s.x<.0015){acc+=(1.-al)*solidCol(p,rd,int(s.y));al=1.;break;}
  float d=body(p);
  if(d>L){t+=max(min(d-L,s.x)*.85,ds*.5);need=true;if(t>8.4)break;continue;}
  vec3 n=normalize(vec3(body(p+vec3(e,0,0))-d,body(p+vec3(0,e,0))-d,body(p+vec3(0,0,e))-d));
  vec3 q=p-n*max(d,0.);float lm;vec3 base=furCol(q,lm);
  if(need){aov=ao(q+n*L*lm,n);need=false;}
  if(d<=0.){acc+=(1.-al)*base*mix(ST,vec3(1.),.7)*.66*mix(.5,1.,aov);al=1.;break;}
  float hh=d/(L*lm),stp=ds*clamp(lm,.3,1.);
  if(hh<1.){
   vec3 up=vec3(0,1,0)-n*n.y;vec3 qq=q+up*(droop*hh*hh*L*lm);
   qq+=.03*(vec3(vn(q*6.),vn(q*6.+11.),vn(q*6.+23.))-.5)*hh;
   float v=.62*vn(qq*F)+.38*vn(qq*F*2.17+5.),len=.6+.4*vn(qq*F*.31+9.),x=hh/len;
   float de=S(mix(-.12,.60,x),mix(.06,.75,x),v)*(1.-S(.86,1.,x));
   float a=1.-exp(-de*dk*stp/(L*lm));
   float tip=pow(clamp(x,0.,1.),.7);
   float wrap=clamp((dot(n,key)+.62)/1.62,0.,1.);
   float Lm=(wrap*.8+.2*(n.y*.5+.5))*mix(.52,1.,tip)*mix(.42,1.,aov);
   vec3 col=mix(base*ST*.62,base,S(.05,.70,Lm));col=mix(col,base*1.10+.045,S(.66,1.05,Lm));
   float fz=pow(1.-max(dot(n,-rd),0.),2.3);col+=mix(base,vec3(1.),.35)*fz*.34*tip*S(-.7,.4,n.y+n.x*-.3);
   col*=.94+.12*vn(qq*F*.53+31.);
   acc+=(1.-al)*a*col;al+=(1.-al)*a;if(al>.985){al=1.;break;}
  }
  else stp=min(ds,d-L*lm+stp*.5);
  t+=min(stp,max(s.x*.9,.0015));if(t>8.4)break;
 }
 if(al<=0.)return vec4(0);
 vec3 col=acc/al;col=col/(1.+max(max(col.r,max(col.g,col.b))-.86,0.)*.75);
 float fa=fade.y>0.?S(fade.x,fade.x+fade.y,y0):1.;
 return vec4(pow(clamp(col,0.,1.),vec3(1./2.2)),al*fa);}
void main(){vec4 c=vec4(0);for(int i=0;i<SS;i++)for(int j=0;j<SS;j++){vec2 q=gl_FragCoord.xy+(vec2(i,j)+.5)/float(SS)-.5;vec4 s=shade((2.*q-res)/res.y*zm+vec2(-ox,cy));c+=vec4(s.rgb*s.a,s.a);}O=c/float(SS*SS);}`;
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
/// o: { fur, solids, patches, A, C, L, F, droop, dk, fade, zm, cy, ox, ss } (see chars.js).
function render(o, w, h) {
  if (o.fur.length > NF || o.solids.length > NS || o.patches.length > NP) throw 'too many shapes: ' + [o.fur.length, o.solids.length, o.patches.length];
  cv.width = w; cv.height = h; gl.viewport(0, 0, w, h);
  const U = n => gl.getUniformLocation(pr, n);
  gl.uniform2f(U('res'), w, h); gl.uniform2f(U('fade'), ...(o.fade || [0, 0]));
  gl.uniform1f(U('zm'), o.zm || 1); gl.uniform1f(U('cy'), o.cy || 0); gl.uniform1f(U('ox'), o.ox || 0);
  gl.uniform1i(U('nf'), o.fur.length); gl.uniform1i(U('ns'), o.solids.length); gl.uniform1i(U('np'), o.patches.length); gl.uniform1i(U('SS'), o.ss || 3);
  gl.uniform4fv(U('fc'), pad(o.fur.map(f => [...f.c, f.k]), NF, 4));
  gl.uniform4fv(U('fr'), pad(o.fur.map(f => [...f.r, 0]), NF, 4));
  gl.uniform2fv(U('frot'), pad(o.fur.map(f => cs(f.rot)), NF, 2));
  gl.uniform4fv(U('sa'), pad(o.solids.map(s => [...s.c, s.t]), NS, 4));
  gl.uniform4fv(U('sb'), pad(o.solids.map(s => s.b), NS, 4));
  gl.uniform4fv(U('sc'), pad(o.solids.map(s => [0, 0, s.g, s.f]), NS, 4));
  gl.uniform4fv(U('srot'), pad(o.solids.map(s => [...cs(s.rz), ...cs(s.ry)]), NS, 4));
  gl.uniform3fv(U('scol'), pad(o.solids.map(s => lin(s.col)), NS, 3));
  gl.uniform4fv(U('pa'), pad(o.patches.map(p => [...p.c, p.soft]), NP, 4));
  gl.uniform4fv(U('pb'), pad(o.patches.map(p => [...p.r, p.la]), NP, 4));
  gl.uniform4fv(U('pc'), pad(o.patches.map(p => [...lin(p.col), p.a]), NP, 4));
  gl.uniform2fv(U('prot'), pad(o.patches.map(p => cs(p.rot)), NP, 2));
  gl.uniform1fv(U('pl'), pad(o.patches.map(p => [p.len]), NP, 1));
  const a = lin(o.A), c = lin(o.C);
  gl.uniform3f(U('A'), ...a); gl.uniform3f(U('ST'), ...a.map((v, i) => Math.min(c[i] / Math.max(v, 1e-3), 1.2)));
  gl.uniform1f(U('L'), o.L || 0); gl.uniform1f(U('F'), o.F || 30); gl.uniform1f(U('droop'), o.droop || 0); gl.uniform1f(U('dk'), o.dk || 10);
  gl.uniform1f(U('gloss'), o.gloss ?? 1); gl.uniform3f(U('hem'), ...(o.hem || [0, 0, 0]));
  // Drawn in strips, so no single draw call runs long enough for the browser to stop it.
  gl.clearColor(0, 0, 0, 0); gl.disable(gl.SCISSOR_TEST); gl.clear(gl.COLOR_BUFFER_BIT); gl.enable(gl.SCISSOR_TEST);
  const strips = 8, sh = Math.ceil(h / strips);
  for (let i = 0; i < strips; i++) { gl.scissor(0, i * sh, w, sh); gl.drawArrays(gl.TRIANGLES, 0, 3); gl.finish(); }
  return cv.toDataURL('image/png');
}
