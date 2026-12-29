// Draws one pose of Bud or Bloom with WebGL: a soft 3D shape (a signed distance field, ray
// marched), one key light, a soft reflection and flat eyes on the front. (Wisp is a figure with
// arms, is drawn by figure-shader.js, as are Tot and Pip.)
// The poses are in packs.js; make.py runs this in headless Chrome and saves the PNGs.
const BUD = 0, BLOOM = 1, BALL = 2;
const FS = `#version 300 es
precision highp float; out vec4 O;
uniform vec2 res; uniform int K,DONE,BC,BE;
uniform float sq,prog,rot,pop,zm,cy,ox,al;
uniform vec4 eye; /* x, y, half spacing, rotation */ uniform vec2 es,look; uniform vec3 A,B,C,A2,C2; uniform vec4 bd[3];
#define S(a,b,x) smoothstep(a,b,x)
mat2 r2(float a){float c=cos(a),s=sin(a);return mat2(c,-s,s,c);}
float smin(float a,float b,float k){float h=max(k-abs(a-b),0.)/k;return min(a,b)-h*h*h*k/6.;}
float ell(vec3 p,vec3 r){float k0=length(p/r),k1=length(p/(r*r));return k0*(k0-1.)/k1;}
// Distance to the character's surface.
float map(vec3 p){
 // Bloom: a ball with four bumps; "pop" swells the top right one, "rot" turns the whole shape.
 if(K==${BLOOM}){vec3 q=p;q.xy*=r2(rot);float d=ell(q,vec3(.72,.72,.68));for(int i=0;i<4;i++){float a=.7854+1.5708*float(i);float e=i==0?pop:0.;vec3 c=vec3(cos(a),sin(a),0)*(.52+e*.2);d=smin(d,ell(q-c,vec3(.52+e*.08,.52+e*.08,.52+e*.06)),.20);}return d*.85;}
 // Bud: a ball that stands on y = -1 ("sq" flattens it) and up to three small balls grown onto it.
 if(K==${BUD}){float d=ell(p-vec3(0,-1.+.8/sq,0),vec3(.8*sq,.8/sq,.78));for(int i=0;i<3;i++)if(bd[i].w>0.)d=smin(d,length(p-bd[i].xyz)-bd[i].w,.3);return d*.9;}
 return length(p)-.6;   // a plain ball of the character's material (the movie puff)
}
vec3 nrm(vec3 p){vec2 e=vec2(.0015,0);return normalize(vec3(map(p+e.xyy)-map(p-e.xyy),map(p+e.yxy)-map(p-e.yxy),map(p+e.yyx)-map(p-e.yyx)));}
float box(vec2 q,vec2 c,vec2 h,float s){vec2 d=abs(q-c)-h;return (1.-S(-s,s,d.x))*(1.-S(-s,s,d.y));}
// What the surface reflects: a soft sky, one bright soft box up left, a strip light on the right.
vec3 env(vec3 d){float u=d.y*.5+.5;vec3 c=mix(vec3(.30,.31,.38),vec3(.86,.9,1.),S(.2,1.,u));
 vec2 q=d.xy/max(d.z+1.15,.15);vec2 k=(q-vec2(-.40,.52));k*=r2(-.5);c+=vec3(9.)*(1.-S(.25,1.05,length(k/vec2(.30,.15))));c+=vec3(1.5,1.6,1.9)*box(q,vec2(.92,.1),vec2(.05,.5),.22);return c;}
float ao(vec3 p,vec3 n){float o=0.,s=1.;for(int i=1;i<6;i++){float h=.05*float(i);o+=(h-map(p+n*h))*s;s*=.75;}return clamp(1.-1.5*o,0.,1.);}
float arc(vec2 p,float an,float ra,float rb){vec2 sc=vec2(sin(an),cos(an));p.x=abs(p.x);return ((sc.y*p.x>sc.x*p.y)?length(p-sc*ra):abs(length(p)-ra))-rb;}
// The two eyes: dark ovals with a glint, happy arcs (DONE 1) or sleeping arcs (DONE 2).
vec4 eyes(vec2 q){
 q-=eye.xy;q*=r2(eye.w);float a=0.,hl=0.;float px=2.9/res.y;
 for(int i=0;i<2;i++){vec2 e=q-vec2(i==0?-eye.z:eye.z,0.);
  if(DONE==1){float w=es.x*1.22;a=max(a,1.-S(-px,px,arc(e+vec2(0,w*.55),1.02,w,.036)));}
  else if(DONE==2){float w=es.x*1.22;a=max(a,1.-S(-px,px,arc(vec2(e.x,-e.y)+vec2(0,w*.72),.95,w,.034)));}
  else{e-=look;vec2 b=es;float d=(length(e/b)-1.)*min(b.x,b.y);a=max(a,1.-S(-px,px,d));
   vec2 h=e-vec2(b.x*.3,b.y*.38);hl=max(hl,1.-S(-px,px,(length(h/vec2(b.x*.33,b.y*.27))-1.)*b.x*.3));}}
 return vec4(mix(vec3(.010,.012,.028),vec3(1.),hl),a);}
// The small eyes of one of Bud's small balls (radius r).
vec4 beye(vec2 q,float r){q.y+=r*.02;q/=r;float a=0.,hl=0.,px=2.9/res.y/r;for(int i=0;i<2;i++){vec2 e=q-vec2(i==0?-.33:.33,0.);vec2 b=vec2(.145,.21);a=max(a,1.-S(-px,px,(length(e/b)-1.)*b.x));hl=max(hl,1.-S(-px,px,(length((e-vec2(.05,.08))/vec2(.05,.058))-1.)*.05));}
 return vec4(mix(vec3(.010,.012,.028),vec3(1.),hl),a);}
vec4 shade(vec2 uv){
 vec3 ro=vec3(0,.95,6.),ta=vec3(0,-.02,0),f=normalize(ta-ro),r=normalize(cross(f,vec3(0,1,0))),u=cross(r,f);vec3 rd=normalize(uv.x*r+uv.y*u+4.15*f);
 float t=4.2,m;bool hit=false;for(int i=0;i<110;i++){m=map(ro+rd*t);if(m<.0007){hit=true;break;}t+=m*.9;if(t>8.2)break;}
 if(!hit)return vec4(0);
 vec3 p=ro+rd*t,n=nrm(p);vec3 base,dp=C;
 // Colour: A is the body, C its shadow side. Bloom's bumps go from B to A as "prog" rises.
 if(K==${BLOOM}){vec3 q=p;q.xy*=r2(rot);float w=0.;vec3 c=vec3(0);for(int i=0;i<4;i++){float a=.7854-1.5708*float(i);float k=pow(max(dot(normalize(q.xy+1e-4),vec2(cos(a),sin(a))),0.),5.);float on=S(float(i)+.02,float(i)+.98,prog*4.);c+=k*mix(B,A,on);w+=k;}base=c/max(w,1e-3);dp=mix(B*B*.8,C,1.-S(.0,.6,distance(base,A)));if(BC==1){float k0=1.-S(.34+pop*.08,.66+pop*.14,length(q.xy-vec2(.7071)*(.52+pop*.2)));base=mix(base,A2,k0);dp=mix(dp,C2,k0);}}
 else {base=A;if(K==${BUD}&&BC==1){float w=1.-S(bd[0].w*.95,bd[0].w*1.55,length(p-bd[0].xyz));base=mix(A,A2,w);dp=mix(C,C2,w);}}
 vec4 e=n.z>.05?eyes(p.xy):vec4(0);if(K==${BUD}&&BE==1&&n.z>.05)for(int i=0;i<3;i++)if(bd[i].w>.12){vec4 z=beye(p.xy-bd[i].xy,bd[i].w);if(z.a>e.a)e=z;}
 float o=ao(p,n);vec3 key=normalize(vec3(-.5,.85,.75));float df=clamp(dot(n,key)*.5+.5,0.,1.);df*=df;
 float th=clamp(-map(p-n*.32)/.32,0.,1.);
 float L=clamp(df*.92+.16*(n.y*.5+.5)+.06,0.,1.)*mix(.72,1.,o);
 vec3 col=mix(dp*.66,base,S(.08,.80,L));col=mix(col,base*1.18+.10*vec3(1.,.97,.92),S(.62,1.05,L));
 float fr=pow(1.-max(dot(n,-rd),0.),3.);
 col+=base*(1.-th)*.10+mix(base,vec3(1),.25)*fr*.30*S(-.6,.5,n.x*.6-n.y*.2+.2);
 col+=mix(base,vec3(1),.2)*S(.15,-.95,n.y)*.16;
 col=mix(col,e.rgb,e.a);
 float F=.04+.55*pow(1.-max(dot(n,-rd),0.),5.);vec3 rf=env(reflect(rd,n));
 col+=rf*F*(1.-.55*e.a)*mix(.6,1.,o);
 col=col/(1.+max(max(col.r,max(col.g,col.b))-.86,0.)*.75);
 return vec4(pow(clamp(col,0.,1.),vec3(1./2.2)),al);}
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
// Defaults for everything a pose can set (see packs.js).
const D = { sq: 1, prog: 1, rot: 0, pop: 0, look: [0, 0], DONE: 0, BC: 0, BE: 1, al: 1, ox: 0, zm: 1, cy: 0,
            bd: [], A: '#888888', B: '#ffffff', C: '#444444', A2: '#FF8A1F', C2: '#C04A00' };
/// One pose as a PNG data URL, w x h pixels, transparent around the character.
function render(o, w, h) {
  o = { ...D, ...o }; cv.width = w; cv.height = h; gl.viewport(0, 0, w, h);
  const U = n => gl.getUniformLocation(pr, n);
  gl.uniform2f(U('res'), w, h);
  for (const k of ['K', 'DONE', 'BC', 'BE']) gl.uniform1i(U(k), o[k]);
  for (const k of ['sq', 'prog', 'rot', 'pop', 'zm', 'cy', 'ox', 'al']) gl.uniform1f(U(k), o[k]);
  gl.uniform4f(U('eye'), ...o.eye); gl.uniform2f(U('es'), ...o.es); gl.uniform2f(U('look'), ...o.look);
  const b = [...o.bd]; while (b.length < 3) b.push([0, 0, 0, 0]); gl.uniform4fv(U('bd'), b.flat());
  for (const k of ['A', 'B', 'C', 'A2', 'C2']) gl.uniform3f(U(k), ...lin(o[k]));
  gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT); gl.drawArrays(gl.TRIANGLES, 0, 3); gl.finish();
  return cv.toDataURL('image/png');
}
