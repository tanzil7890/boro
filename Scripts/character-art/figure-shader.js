// Draws one pose of a figure with WebGL: every built-in character of Boro (Wisp, Dot, Bloom, Tot, Pip and Kit).
// A figure is a body of softly joined parts (ellipsoids, and round limbs that taper), solid parts on it (eyes, mouth,
// a spark, a collar, headphones) and colour dyed into the body. Parts can have a colour of their own (ears, a tail),
// and rings of darker fur around them (a tabby's stripes). Optional: fur (coarse, or fine), soft shadows of the figure
// on itself, eyes with an iris (a dog's, or a cat's), a wavy hem (Wisp's sheet). The whole figure can be turned,
// stretched and shifted (T), which Pip and Kit use to stand a little sideways.
// The shapes and poses are in wisp.js, dot.js, bloom.js, tot.js, pip.js and kit.js; make.py runs figures.html in
// headless Chrome and saves the PNGs.
const NB = 38, NS = 52, NP = 16;
const FS = `#version 300 es
precision highp float; out vec4 O;
uniform vec2 res; uniform float zm,cy,ox; uniform int nb,ns,np;
uniform vec4 bc[${NB}],br[${NB}],brot[${NB}],bk[${NB}],bcol[${NB}];           /* body parts: centre + how softly it joins, radii, cos/sin of the turn */
uniform vec4 sa[${NS}],sb[${NS}],sc[${NS}],srot[${NS}]; uniform vec2 srx[${NS}]; uniform vec3 scol[${NS}];  /* solid parts */
uniform vec4 pa[${NP}],pb[${NP}],pc[${NP}];                           /* dyed patches */
uniform vec4 bring[${NB}];                                             /* rings of darker fur around a part: how many to a unit of its length, where they start, how dark */
uniform vec3 A,ST,hem; uniform float gloss,edge,hold,fur,fine,shadow; uniform vec2 zr; uniform int steps;
uniform vec4 gT; uniform vec3 gS; uniform vec2 gO,gY;   /* the whole figure: turn (cos, sin) about a pivot, stretch (x, y, smallest), shift */
#define S(a,b,x) smoothstep(a,b,x)
float smin(float a,float b,float k){float h=max(k-abs(a-b),0.)/k;return min(a,b)-h*h*h*k/6.;}
float ell(vec3 p,vec3 r){float k0=length(p/r),k1=max(length(p/(r*r)),1e-6);return k0*(k0-1.)/k1;}
vec2 tr(vec2 p,vec2 cs){return vec2(cs.x*p.x+cs.y*p.y,-cs.y*p.x+cs.x*p.y);}   /* the point as a turned shape sees it */
vec3 W(vec3 p){p.xy-=gO+gT.zw;p.xy=tr(p.xy,gT.xy);p.xy/=gS.xy;p.z/=gS.x;p.xy+=gT.zw;p.xz=vec2(gY.x*p.x-gY.y*p.z,gY.y*p.x+gY.x*p.z);return p;}   /* the point as the turned, stretched, shifted figure sees it */
// Soft noise, for fur.
float h3(vec3 p){p=fract(p*.3183099+.1);p*=17.;return fract(p.x*p.y*p.z*(p.x+p.y+p.z));}
float fn(vec3 x){vec3 i=floor(x),f=fract(x);f=f*f*(3.-2.*f);return mix(mix(mix(h3(i),h3(i+vec3(1,0,0)),f.x),mix(h3(i+vec3(0,1,0)),h3(i+vec3(1,1,0)),f.x),f.y),mix(mix(h3(i+vec3(0,0,1)),h3(i+vec3(1,0,1)),f.x),mix(h3(i+vec3(0,1,1)),h3(i+vec3(1,1,1)),f.x),f.y),f.z);}
// A round limb from the origin up the y axis: radius r1 at the foot, r2 at the top, h long.
float rcone(vec3 p,float r1,float r2,float h){float b=(r1-r2)/h,a=sqrt(max(1.-b*b,0.));vec2 q=vec2(length(p.xz),p.y);float k=dot(q,vec2(-b,a));if(k<0.)return length(q)-r1;if(k>a*h)return length(q-vec2(0.,h))-r2;return dot(q,vec2(a,b))-r1;}
// Distance to the body.
// hem (height, wave, waves around): the body ends there in a wavy edge, like a sheet.
float part(int i,vec3 p){vec3 q=p-bc[i].xyz;q.xy=tr(q.xy,brot[i].xy);q.yz=tr(q.yz,brot[i].zw);
 if(bk[i].x<.5)return ell(q,br[i].xyz);q.x/=bk[i].z;q.z/=bk[i].w;return rcone(q,br[i].x,bk[i].y,br[i].y)*min(1.,min(bk[i].z,bk[i].w));}
// The colour of the parts that have one of their own (ears, a tail), and how much of the surface here is theirs.
vec4 own(vec3 q){vec3 c=vec3(0);float w=0.,wo=0.;for(int i=0;i<${NB};i++){if(i>=nb)break;float k=exp(-max(part(i,q),0.)*60.);w+=k;c+=k*bcol[i].rgb*bcol[i].a;wo+=k*bcol[i].a;}return vec4(c/max(wo,1e-4),wo/max(w,1e-4));}
// Rings of darker fur (a tabby's stripes): around the long axis of each part that has them, wandering a little.
float rings(vec3 q){float s=0.,w=0.;for(int i=0;i<${NB};i++){if(i>=nb)break;float k=exp(-max(part(i,q),0.)*34.);w+=k;if(bring[i].z>0.){vec3 l=q-bc[i].xyz;l.xy=tr(l.xy,brot[i].xy);l.yz=tr(l.yz,brot[i].zw);
  float t=l.y*bring[i].x+bring[i].y+(fn(q*5.)-.5)*2.6+(fn(q*13.)-.5)*.9;s+=k*S(.30,.62,sin(t)*.5+.5)*bring[i].z;}}return s/max(w,1e-4);}
float body(vec3 p){p=W(p);float d=1e5;for(int i=0;i<${NB};i++){if(i>=nb)break;float e=part(i,p);d=i==0?e:smin(d,e,bc[i].w);}
 if(fur>0.&&d<.05)d-=fur*(fine>.5?fn(p*120.)*.0022+fn(p*46.)*.0032+fn(p*15.)*.0045-.0049:fn(p*58.)*.0045+fn(p*21.)*.007-.0057);   /* fine: flatter, finer hairs */
 if(hem.z>0.)d=-smin(-d,p.y-hem.x-hem.y*cos(hem.z*atan(p.x,p.z)),.07);return d*gS.z;}
float arc0(vec2 p,float an,float ra){vec2 s=vec2(sin(an),cos(an));p.x=abs(p.x);return (s.y*p.x>s.x*p.y)?length(p-s*ra):abs(length(p)-ra);}
// Distance to the nearest solid part and which one. Kinds: 0 ellipsoid, 1 arc (a stitch or a band, facing forward).
vec2 solids(vec3 p){p=W(p);float d=1e5,id=-1.;for(int i=0;i<${NS};i++){if(i>=ns)break;vec3 q=p-sa[i].xyz;float e;
  q.xz=tr(q.xz,srot[i].zw);q.yz=tr(q.yz,srx[i]);q.xy=tr(q.xy,srot[i].xy);int kd=int(sa[i].w);
  if(kd==0)e=ell(q,sb[i].xyz);else if(kd==1)e=length(vec2(arc0(q.xy,sb[i].y,sb[i].x),q.z))-sb[i].z;else e=length(vec2(length(q.xz/vec2(1.,sb[i].z))-sb[i].x,q.y))-sb[i].y;
  if(e<d){d=e;id=float(i);}}return vec2(d*gS.z,id);}
// The body's colour at a point: A, with the patches dyed in.
vec3 dye(vec3 q){vec3 c=A;if(fur>0.)q+=(vec3(fn(q*7.),fn(q*7.+5.),fn(q*7.+11.))-.5)*.1*fur;for(int i=0;i<${NP};i++){if(i>=np)break;float k=1.-S(1.-pa[i].w,1.+pa[i].w,length((q-pa[i].xyz)/pb[i].xyz));c=mix(c,pc[i].rgb,k*pc[i].a);}return c;}
float box(vec2 q,vec2 c,vec2 h,float s){vec2 d=abs(q-c)-h;return (1.-S(-s,s,d.x))*(1.-S(-s,s,d.y));}
// What the surface reflects: a soft sky, one bright soft box up left, a strip light on the right.
vec3 env(vec3 d){float u=d.y*.5+.5;vec3 c=mix(vec3(.30,.31,.38),vec3(.86,.9,1.),S(.2,1.,u));
 vec2 q=d.xy/max(d.z+1.15,.15);vec2 k=(q-vec2(-.40,.52));k=tr(k,vec2(cos(.5),sin(.5)));c+=vec3(9.)*(1.-S(.25,1.05,length(k/vec2(.30,.15))));c+=vec3(1.5,1.6,1.9)*box(q,vec2(.92,.1),vec2(.05,.5),.22);return c;}
float ao(vec3 p,vec3 n){float o=0.,s=1.;for(int i=1;i<6;i++){float h=.085*float(i);o+=(h-min(body(p+n*h),solids(p+n*h).x))*s;s*=.72;}return clamp(1.-1.25*o,0.,1.);}
const vec3 key=vec3(-.4082,.6940,.6124);
// How much of the key light reaches a point (soft shadows of the figure on itself).
float shd(vec3 p){if(shadow<.5)return 1.;float r=1.,t=.035;for(int i=0;i<26;i++){vec3 q=p+key*t;float h=min(body(q),solids(q).x);r=min(r,9.*h/t);t+=clamp(h,.025,.14);if(r<.03||t>2.4)break;}return mix(1.,clamp(r,0.,1.),.62);}
// A solid part: sc.z is its gloss; sc.w 1 = an eye (two painted glints), 2 = a light (the spark), 3 = an eye with an
// iris: a dog's (brown), or with sc.x = 1 a cat's (green to gold; sc.y: how narrow its pupil stands, 1 = round).
vec3 solidCol(vec3 p,vec3 rd,int i){
 vec2 e=vec2(.0012,0);float d0=solids(p).x;vec3 n=normalize(vec3(solids(p+e.xyy).x-d0,solids(p+e.yxy).x-d0,solids(p+e.yyx).x-d0));
 vec3 base=scol[i];float g=sc[i].z;int fl=int(sc[i].w);
 float df=clamp(dot(n,key)*.5+.5,0.,1.);df*=df;float Lm=clamp(df*.92*shd(p+n*.02)+.16*(n.y*.5+.5)+.06,0.,1.);
 vec3 col=mix(base*.42,base,S(.08,.8,Lm));col=mix(col,base*1.15+.06,S(.62,1.05,Lm));
 float fz=.04+.6*pow(1.-max(dot(n,-rd),0.),5.);col+=env(reflect(rd,n))*fz*g*.55;
 if(fl==1||fl==3){vec3 l=W(p)-sa[i].xyz;l.xz=tr(l.xz,srot[i].zw);l.yz=tr(l.yz,srx[i]);l.xy=tr(l.xy,srot[i].xy);l/=sb[i].xyz;
  if(fl==3){float r=length(l.xy);bool ct=sc[i].x>.5;float rp=ct?length(l.xy*vec2(sc[i].y,1.)):r;
   vec3 ir=ct?mix(vec3(.13,.26,.05),vec3(.86,.84,.30),S(1.,.25,r))*(1.-.25*S(.2,.0,abs(fract(atan(l.y,l.x)*5.+r*3.)-.5))):mix(vec3(.20,.09,.03),vec3(.62,.34,.13),S(.9,-.5,l.y-l.x*.25));
   col=mix(vec3(.012,.012,.02),ir*(.55+.75*Lm),ct?S(.58,.70,rp):S(.50,.60,r));col=mix(col,vec3(.03,.02,.02),S(.84,1.,r));col+=env(reflect(rd,n))*fz*g*.55;}
  float g1=1.-S(.82,1.12,length((l.xy-vec2(.26,.36))/vec2(.33,.27)));float g2=1.-S(.7,1.2,length((l.xy-vec2(-.30,-.40))/vec2(.15,.13)));
  col=mix(col,vec3(1.),g1);col=mix(col,vec3(.75,.8,1.),g2*.55);}
 if(fl==2){float c=max(dot(n,-rd),0.);col=base*(1.25+.9*c*c)+vec3(.5)*pow(c,6.);}
 return col;}
vec4 shade(vec2 uv){
 vec3 ro=vec3(0,.95,6.),ta=vec3(0,-.02,0),f=normalize(ta-ro),r=normalize(cross(f,vec3(0,1,0))),u=cross(r,f);vec3 rd=normalize(uv.x*r+uv.y*u+4.15*f);
 float t=zr.x;bool hit=false;for(int i=0;i<140;i++){if(i>=steps)break;vec3 p=ro+rd*t;float m=min(body(p),solids(p).x);if(m<.001){hit=true;break;}t+=m*.85;if(t>zr.y)break;}
 if(!hit)return vec4(0);
 vec3 p=ro+rd*t,col;vec2 s=solids(p);
 if(s.x<.0015)col=solidCol(p,rd,int(s.y));
 else{if(hold>.5)return vec4(0);   /* props only: the body hides what is behind it and is not drawn */
  vec2 h=vec2(.0015,0);vec3 n=normalize(vec3(body(p+h.xyy)-body(p-h.xyy),body(p+h.yxy)-body(p-h.yxy),body(p+h.yyx)-body(p-h.yyx)));
  // Soft light, a reflection, and a rim so it reads on a dark boro. ST is the shadow side's tint.
  vec3 wq=W(p);vec3 base=dye(wq);vec4 ow=own(wq);base=mix(base,ow.rgb,S(.3,.62,ow.a+(fur>0.?(fn(wq*9.)-.5)*.25:0.)));base=mix(base,base*vec3(.40,.37,.35),rings(wq)*(1.-S(.25,.6,ow.a))*S(-.75,-.05,n.y));   /* the rings fade on the underside, and leave parts of another colour alone */if(fur>0.)base*=fine>.5?1.+(fn(vec3(wq.x*120.,wq.y*13.,wq.z*120.))-.5)*.26*fur+(fn(vec3(wq.x*46.,wq.y*7.,wq.z*46.))-.5)*.14*fur+(fn(wq*3.)-.5)*.1*fur:1.+(fn(vec3(wq.x*70.,wq.y*10.,wq.z*70.))-.5)*.2*fur+(fn(wq*3.)-.5)*.08*fur;vec3 dp=base*ST;float o=ao(p,n);
  float df=clamp(dot(n,key)*.5+.5,0.,1.);df*=df;float th=clamp(-body(p-n*.32)/.32,0.,1.);
  float Lm=clamp(df*.92*shd(p+n*.03)+.16*(n.y*.5+.5)+.06,0.,1.)*mix(.70,1.,o);
  col=mix(dp*.66,base,S(.08,.80,Lm));col=mix(col,base*1.16+.09*vec3(1.,.97,.92),S(.62,1.05,Lm));
  float fz=pow(1.-max(dot(n,-rd),0.),3.);
  col+=base*(1.-th)*.10+mix(base,vec3(1.),.3)*fz*.34*S(-.6,.5,n.x*.6-n.y*.2+.2);
  col+=mix(base,vec3(1.),.2)*S(.15,-.95,n.y)*.16;
  col+=env(reflect(rd,n))*(.04+.55*pow(1.-max(dot(n,-rd),0.),5.))*mix(.6,1.,o)*gloss;
  col+=mix(base,vec3(1.),.5)*pow(1.-max(dot(n,-rd),0.),2.4)*.34*fur*mix(.5,1.,Lm);   /* the soft light fur catches at its edge */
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
/// A round limb from a to b ([x, y, z]), radius r0 at a and r1 at b; k: how softly it joins; flat: [across, deep] squeeze.
const C = (a, b, r0, r1, k = .2, flat) => { const d = [b[0] - a[0], b[1] - a[1], b[2] - a[2]], h = Math.hypot(...d) || 1e-6;
  return { cone: 1, c: a, h: Math.max(h, Math.abs(r0 - r1) * 1.02 + 1e-4), r0, r1, k, flat, rot: Math.atan2(-d[0], d[1]), rx: Math.asin(Math.max(-1, Math.min(1, d[2] / h))) }; };
/// One pose as a PNG data URL, w x h pixels, transparent around the character.
/// o: { body, solids, patches, A, C, gloss, edge, hem, zm, cy, ox } (see wisp.js); fur (0 to 1), fine (the fur is fine,
/// not coarse), shadow. A body part may have col (a colour of its own) and ring ([how many, where they start, how
/// dark]); an eye with an iris may have iris: 1 (a cat's) and slit (how narrow its pupil stands).
function render(o, w, h) {
  if (o.body.length > NB || o.solids.length > NS || o.patches.length > NP) throw 'too many shapes: ' + [o.body.length, o.solids.length, o.patches.length];
  cv.width = w; cv.height = h; gl.viewport(0, 0, w, h);
  const U = n => gl.getUniformLocation(pr, n);
  gl.uniform2f(U('res'), w, h);
  gl.uniform1f(U('zm'), o.zm || 1); gl.uniform1f(U('cy'), o.cy || 0); gl.uniform1f(U('ox'), o.ox || 0);
  gl.uniform1i(U('nb'), o.body.length); gl.uniform1i(U('ns'), o.solids.length); gl.uniform1i(U('np'), o.patches.length);
  gl.uniform4fv(U('bc'), pad(o.body.map(b => [...b.c, b.k]), NB, 4));
  gl.uniform4fv(U('br'), pad(o.body.map(b => b.cone ? [b.r0, b.h, 0, 0] : [...b.r, 0]), NB, 4));
  gl.uniform4fv(U('brot'), pad(o.body.map(b => [...cs(b.rot), ...cs(b.rx)]), NB, 4));
  gl.uniform4fv(U('bk'), pad(o.body.map(b => b.cone ? [1, b.r1, ...(b.flat || [1, 1])] : [0, 0, 1, 1]), NB, 4));
  gl.uniform4fv(U('bcol'), pad(o.body.map(b => b.col ? [...lin(b.col), 1] : [0, 0, 0, 0]), NB, 4));
  gl.uniform4fv(U('bring'), pad(o.body.map(b => b.ring ? [...b.ring, 0] : [0, 0, 0, 0]), NB, 4));
  gl.uniform4fv(U('sa'), pad(o.solids.map(s => [...s.c, s.t]), NS, 4));
  gl.uniform4fv(U('sb'), pad(o.solids.map(s => s.b), NS, 4));
  gl.uniform4fv(U('sc'), pad(o.solids.map(s => [s.iris || 0, s.slit || 2.2, s.g, s.f]), NS, 4));
  gl.uniform4fv(U('srot'), pad(o.solids.map(s => [...cs(s.rz), ...cs(s.ry)]), NS, 4));
  gl.uniform2fv(U('srx'), pad(o.solids.map(s => cs(s.rx)), NS, 2));
  gl.uniform3fv(U('scol'), pad(o.solids.map(s => lin(s.col)), NS, 3));
  gl.uniform4fv(U('pa'), pad(o.patches.map(p => [...p.c, p.soft]), NP, 4));
  gl.uniform4fv(U('pb'), pad(o.patches.map(p => [...p.r, 0]), NP, 4));
  gl.uniform4fv(U('pc'), pad(o.patches.map(p => [...lin(p.col), p.a]), NP, 4));
  const a = lin(o.A), c = lin(o.C);
  gl.uniform3f(U('A'), ...a); gl.uniform3f(U('ST'), ...a.map((v, i) => Math.min(c[i] / Math.max(v, 1e-3), 1.2)));
  gl.uniform1f(U('gloss'), o.gloss ?? 1); gl.uniform1f(U('edge'), o.edge || 0); gl.uniform3f(U('hem'), ...(o.hem || [0, 0, 0]));
  gl.uniform1f(U('hold'), o.hold ? 1 : 0); gl.uniform1f(U('fur'), o.fur || 0); gl.uniform1f(U('fine'), o.fine ? 1 : 0); gl.uniform1f(U('shadow'), o.shadow ? 1 : 0);
  const T = o.T || {}, tg = T.g || 0, pv = T.pivot || [0, -1], sx = T.sx || 1, sy = T.sy || 1;
  gl.uniform4f(U('gT'), Math.cos(tg), Math.sin(tg), pv[0], pv[1]); gl.uniform3f(U('gS'), sx, sy, Math.min(sx, sy, 1)); gl.uniform2f(U('gO'), T.dx || 0, T.dy || 0); gl.uniform2f(U('gY'), Math.cos(T.yaw || 0), Math.sin(T.yaw || 0));
  // A figure that is turned, moved or furry is looked for over a longer stretch of each ray.
  const deep = o.fur || T.yaw || T.g || T.dx || T.dy || sx != 1 || sy != 1;
  gl.uniform2f(U('zr'), deep ? 3.4 : 3.9, 8.4); gl.uniform1i(U('steps'), deep ? 140 : 100);
  gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT); gl.drawArrays(gl.TRIANGLES, 0, 3); gl.finish();
  return cv.toDataURL('image/png');
}
