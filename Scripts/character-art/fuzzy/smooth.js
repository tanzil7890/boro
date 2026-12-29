// Five smooth character options for Boro (round 5, second try): Wisp, Bit, Pea, Axo and Miso.
// No fur: the same soft light as the built-in characters, on a small figure seen from the chest up, with
// arms, a face low on a big head, things to wear and other colours.
// One thing on each shows the state in a colour: blue working, orange needs you, green done, violet asleep.
// Uses the helpers of chars.js (E, SE, SA, SC, ST4, P, zOn, yawOn, blush, gear).

// Eyes (mode 0 open, 1 happy, 2 asleep) and an optional mouth and nose on the shape h.
// col/glow: dark glossy eyes by default, or lit ones (on a visor). cat: a small "w" mouth.
function face2(h, o) {
  const out = [], [lx, ly] = o.look || [0, 0], [ew, eh] = o.es, col = o.col || INK, lit = o.glow ? { f: 2 } : {}, z0 = o.out || 0;
  for (const sx of [-1, 1]) {
    const x = h.c[0] + sx * o.ex + lx, y = o.ey + ly, z = zOn(h, x, y) + z0, ry = yawOn(h, x, y) * .85;
    if (!o.mode) out.push(SE([x, y, z], [ew, eh, .045], col, o.glow ? { ry, f: 2 } : { ry, g: 1, f: 1 }));
    else if (o.mode == 1) out.push(SA([x, y - ew * .6, z + .012], ew * 1.2, 1.02, .03, col, { ry, ...lit }));
    else out.push(SA([x, y + ew * .55, z + .012], ew * 1.2, .95, .027, col, { ry, rz: PI, ...lit }));
  }
  const cx = h.c[0] + lx * .5;
  if (o.nose) { const [y, w, hh, c] = o.nose; out.push(SE([cx, y, zOn(h, cx, y) + z0 + .01], [w, hh, .035], c, { g: .7 })); }
  if (o.mouth) {
    const [y, w] = o.mouth, z = zOn(h, cx, y) + z0 + .012, mc = o.mouthCol || '#3A2030';
    if (o.cat) for (const s of [-1, 1]) out.push(SA([cx + s * w * .95, y + w * .5, z], w, 1.25, .016, mc, { rz: PI }));
    else if (o.oh) out.push(SE([cx, y, z], [w * .55, w * .7, .03], mc, { g: .3 }));
    else out.push(SA([cx, y + w * .55, z], w, o.wide || 1.0, .018, mc, { rz: PI, ...lit }));
  }
  return out;
}
const TORSO2 = E([0, -.78, -.02], [.50, .60, .46], 0, .10);
const ARMS2 = { down: [[-.45, -.70, .24, .45], [.45, -.70, .24, -.45]],
                chin: [[-.45, -.70, .24, .45], [.22, -.40, .52, -1.0]],
                up: [[-.62, -.40, .18, 1.1], [.62, -.40, .18, -1.1]],
                clap: [[-.14, -.52, .50, -.6], [.14, -.52, .50, .6]] };
const arms2 = (name, at = ARMS2) => (at[name] || at.down).map(([x, y, z, rot]) => E([x, y, z], [.12, .21, .12], rot, .06));
const wear = (h, o, eye, col, bowAt) => o.gear == 'bow'
  ? [SE([h.c[0] - .15, bowAt[0], bowAt[1]], [.15, .1, .06], o.gearCol || col, { rz: -.35, g: .2 }), SE([h.c[0] + .15, bowAt[0], bowAt[1]], [.15, .1, .06], o.gearCol || col, { rz: .35, g: .2 }), SE([h.c[0], bowAt[0], bowAt[1] + .03], [.06, .065, .06], o.gearCol || col, { g: .2 })]
  : gear(h, .035, o.gear, o.gearCol || col, o.gear == 'glasses' ? { ...eye, es: [eye.es[0], Math.max(eye.es[1], .1)] } : eye, o.gear == 'glasses' ? .07 : -.01);

// 1. Wisp: a small ghost, white with a lilac shade, that floats; its sheet ends in a wavy edge.
//    A spark floats beside it and takes the state's colour.
//    Wisp is now a built-in character. Its art is made by ../wisp.js and ../figure-shader.js;
//    this is the option as it was first shown, and the app does not use it.
function wisp(o = {}) {
  const H = { c: [0, .26, 0], r: [.80, .80, .74] }, [A, C, B] = o.col || ['#F4F1FF', '#8A7FDB', '#FFFFFF'];
  const eye = { ex: .265, ey: .20, es: [.085 * (o.big || 1), .125 * (o.big || 1)], look: o.look, mode: o.mode, mouth: o.oh ? [.02, .07] : [.045, .055], oh: o.oh };
  const at = { down: [[-.80, -.36, .12, 1.0], [.80, -.36, .12, -1.0]], chin: [[-.80, -.36, .12, 1.0], [.34, -.20, .62, -1.1]], up: [[-.86, -.02, .1, 2.2], [.86, -.02, .1, -2.2]], clap: [[-.2, -.34, .68, -.7], [.2, -.34, .68, .7]] };
  const fur = [E(H.c, H.r), E([0, -.50, 0], [.77, .88, .68], 0, .3), ...arms2(o.arms, at).map(a => ({ ...a, r: [.125, .2, .125], k: .1 }))];
  const sp = o.spark || [.98, 1.0], sc = o.accent || '#FFE08A';
  const solids = [...face2(H, eye), SE([sp[0], sp[1], .1], [.105, .105, .105], sc, { f: 2 }), SE([sp[0] + .17, sp[1] - .2, .1], [.045, .045, .045], sc, { f: 2 }),
                  ...wear(H, o, eye, '#8A7FDB', [-.56, .70])];
  return { fur, patches: blush(H, .47, .02, '#FF8FB3', .5), solids, A, C, L: 0, gloss: .55, hem: [-1.02, .085, 6], zm: .97, cy: .08 };
}
// 2. Bit: a small robot, a white shell with a dark visor. Its eyes are lights on the visor and take the state's colour.
function bit(o = {}) {
  const H = { c: [0, .34, 0], r: [.88, .74, .76] }, V = { c: [0, .31, .40], r: [.67, .45, .42] }, [A, C, B] = o.col || ['#EEF3FF', '#7C90C8', '#FFFFFF'];
  const lamp = o.accent || '#8FE6FF', trim = o.trim || '#5B7CFF';
  const eye = { ex: .25, ey: .32, es: [.075 * (o.big || 1), .115 * (o.big || 1)], look: o.look, mode: o.mode, col: lamp, glow: true, mouth: [.15, .05], mouthCol: lamp };
  const fur = [E(H.c, H.r), { ...TORSO2, k: .05 }, ...arms2(o.arms)];
  const top = H.c[1] + H.r[1], bend = o.bend || 0;
  const solids = [SE(V.c, V.r, '#0B0F1E', { g: 1 }), ...face2(V, eye),
                  SE([-H.r[0] + .01, .34, 0], [.075, .2, .2], trim, { g: .5 }), SE([H.r[0] - .01, .34, 0], [.075, .2, .2], trim, { g: .5 }),
                  SC([0, top - .05, 0], [bend, top + .2, 0], .022, '#9AA7C7', { g: .5 }), SE([bend * 1.2, top + .26, 0], [.085, .085, .085], lamp, { f: 2 }),
                  SE([0, -.60, .435], [.065, .065, .03], lamp, { f: 2 }), ...wear(H, o, eye, trim, [-.44, .46])];
  return { fur, patches: [P([0, -.9, .4], [.6, .2, .5], B, { soft: .6, a: .0 })], solids, A, C, L: 0, gloss: 1, zm: .95, cy: .15 };
}
// 3. Pea: one green shape with a sprout on top. The sprout opens as the work gets done; its bud takes the state's colour.
function pea(o = {}) {
  const H = { c: [0, -.02, 0], r: [.76, .94, .70] }, [A, C, B] = o.col || ['#9FE570', '#2C9952', '#EDFFD8'];
  const g = o.grow ?? .55, eye = { ex: .245, ey: .10, es: [.08 * (o.big || 1), .115 * (o.big || 1)], look: o.look, mode: o.mode, mouth: [-.06, .055] };
  const at = { down: [[-.70, -.56, .26, .6], [.70, -.56, .26, -.6]], chin: [[-.70, -.56, .26, .6], [.26, -.30, .66, -1.0]], up: [[-.78, -.26, .18, 1.2], [.78, -.26, .18, -1.2]], clap: [[-.17, -.46, .68, -.6], [.17, -.46, .68, .6]] };
  const fur = [E(H.c, H.r), E([0, -.95, 0], [.83, .52, .70], 0, .3), ...arms2(o.arms, at).map(a => ({ ...a, k: .08 }))];
  const top = H.c[1] + H.r[1], ty = top + .26, a = .15 + 1.0 * g, leaf = '#58B947';
  const solids = [...face2(H, eye), SC([0, top - .08, 0], [.02, ty, 0], .026, '#4E9A3A'),
                  SE([.02 - .13 * Math.cos(a - .2), ty + .08 * Math.sin(a - .2) + .02, 0], [.15, .062, .05], leaf, { rz: -(a - .2) * .6, g: .4 }),
                  SE([.02 + .13 * Math.cos(a - .2), ty + .08 * Math.sin(a - .2) + .02, 0], [.15, .062, .05], leaf, { rz: (a - .2) * .6, g: .4 }),
                  ...(o.accent ? [SE([.02, ty + .05, .02], [.07, .07, .07], o.accent, { f: 2 })] : []), ...wear(H, o, eye, '#FF8A4C', [-.46, .72])];
  return { fur, patches: [P([0, -.62, .6], [.44, .50, .4], B, { soft: .55, a: .7 }), ...blush(H, .44, -.02, '#FF8E7A', .55)], solids, A, C, L: 0, gloss: .8, zm: 1.0, cy: .085 };
}
// 4. Axo: pink, with a wide head and three soft gills on each side. The gills spread when Claude needs you and take the state's colour.
function axo(o = {}) {
  const H = { c: [0, .30, 0], r: [.92, .70, .74] }, [A, C, B] = o.col || ['#FFB4CA', '#D84C86', '#FFEAF1'];
  const fl = o.flare || 0, eye = { ex: .37, ey: .27, es: [.062 * (o.big || 1), .084 * (o.big || 1)], look: o.look, mode: o.mode, mouth: [.15, .10], wide: 1.15 };
  const gills = [];
  for (const s of [-1, 1]) for (const a of [-.34 - fl * .2, .20 + fl * .1, .74 + fl * .4]) {
    const d = [s * Math.cos(a), Math.sin(a)], R = 1 / Math.hypot(d[0] / H.r[0], d[1] / H.r[1]);
    gills.push(E([H.c[0] + d[0] * (R + .15), H.c[1] + d[1] * (R + .15), -.05], [.085, .24, .075], s > 0 ? a - PI / 2 : PI / 2 - a, .06));
  }
  const fur = [E(H.c, H.r), TORSO2, ...arms2(o.arms), ...gills];
  const gc = o.accent || o.gillCol || '#FF5E96';
  const patches = [P([0, -.76, .45], [.30, .42, .3], B, { soft: .5, a: .85 }), ...[-1, 1].map(s => P([s * 1.27, .44, 0], [.36, .72, .6], gc, { soft: .2 })), ...blush(H, .60, .14, '#FF6E9C', .6)];
  return { fur, patches, solids: [...face2(H, eye), ...wear(H, o, eye, '#59C8FF', [-.42, .44])], A, C, L: 0, gloss: .9, zm: .96, cy: .12 };
}
// 5. Miso: a small orange cat with a collar. The collar takes the state's colour, and its tail curls up beside it.
function miso(o = {}) {
  const H = { c: [0, .30, 0], r: [.86, .72, .74] }, [A, C, B] = o.col || ['#FFB75E', '#D4652B', '#FFF4DE'];
  const ea = o.ears ?? .45, eye = { ex: .30, ey: .27, es: [.08 * (o.big || 1), .115 * (o.big || 1)], look: o.look, mode: o.mode, nose: [.135, .042, .03, '#FF8FA3'], mouth: [.085, .045], cat: true };
  const ear = s => E([s * (.50 + .08 * Math.sin(ea)), .90 + .1 * Math.cos(ea), -.03], [.21, .28, .13], -s * ea, .07);
  const tw = o.wag || 0;
  const fur = [E(H.c, H.r), TORSO2, ...arms2(o.arms), ear(-1), ear(1), E([.66 + tw * .06, -.78, -.3], [.105, .40, .105], -.35 - tw * .35, .06), E([.86 + tw * .2, -.46, -.3], [.10, .13, .10], -.9, .08)];
  const patches = [P([0, .11, .7], [.33, .21, .3], B, { soft: .5 }), P([0, -.76, .45], [.30, .42, .3], B, { soft: .5, a: .9 }),
                   ...[-1, 1].map(s => P([s * (.515 + .08 * Math.sin(ea)), .92 + .1 * Math.cos(ea), .12], [.085, .14, .1], '#FF9FB0', { soft: .45, rot: -s * ea })), ...blush(H, .52, .10, '#FF8E7A', .5)];
  const solids = [...face2(H, eye), ST4([0, -.37, -.01], .40, .055, o.accent || '#FF5A66', { deep: .9, g: .35 }), SE([0, -.43, .40], [.062, .062, .05], '#FFD24A', { g: .9 }),
                  ...wear(H, o, eye, '#59C8FF', [-.52, .47])];
  return { fur, patches, solids, A, C, L: 0, gloss: .75, zm: .93, cy: .13 };
}

SETS.smooth = {
  wisp: { make: wisp, face: [.19, .76], poses: {
    idle: {}, thinking: { look: [.045, .05], arms: 'chin', accent: BLUE, spark: [.9, 1.08] }, approval: { big: 1.14, arms: 'up', accent: ORANGE, oh: true, spark: [.02, 1.26] },
    finished: { mode: 1, arms: 'clap', accent: GREEN }, sleeping: { mode: 2, accent: VIOLET, spark: [.95, .5] }, music: { mode: 1, gear: 'phones', gearCol: '#8A7FDB' },
    'v-beanie': { gear: 'beanie', gearCol: '#FF7FA8' }, 'v-glasses': { gear: 'glasses', gearCol: '#2A2D3A' }, 'v-bow': { gear: 'bow', gearCol: '#FF7FA8' },
    'c-mint': { col: ['#D9FFF0', '#49B894', '#FFFFFF'] }, 'c-peach': { col: ['#FFE9DA', '#E0865C', '#FFFFFF'] } } },
  bit: { make: bit, face: [.31, .74], poses: {
    idle: {}, thinking: { look: [.04, .04], arms: 'chin', accent: BLUE, bend: .07 }, approval: { big: 1.15, arms: 'up', accent: ORANGE },
    finished: { mode: 1, arms: 'clap', accent: GREEN }, sleeping: { mode: 2, accent: VIOLET, bend: -.12 }, music: { mode: 1, gear: 'phones', gearCol: '#5B7CFF' },
    'v-beanie': { gear: 'beanie', gearCol: '#FF8A4C' }, 'v-glasses': { gear: 'glasses', gearCol: '#FFFFFF' }, 'v-bow': { gear: 'bow', gearCol: '#FF5A66' },
    'c-yellow': { col: ['#FFD95A', '#C98A14', '#FFFFFF'], trim: '#2A2D3A' }, 'c-pink': { col: ['#FFB7D0', '#D0508A', '#FFFFFF'], trim: '#FFFFFF' } } },
  pea: { make: pea, face: [.13, .78], poses: {
    idle: {}, thinking: { look: [.04, .045], arms: 'chin', grow: .2, accent: BLUE }, approval: { big: 1.15, arms: 'up', grow: .75, accent: ORANGE },
    finished: { mode: 1, arms: 'clap', grow: 1, accent: GREEN }, sleeping: { mode: 2, grow: 0, accent: VIOLET }, music: { mode: 1, gear: 'phones', gearCol: '#FF8A4C' },
    'v-beanie': { gear: 'beanie', gearCol: '#FF8A4C' }, 'v-glasses': { gear: 'glasses', gearCol: '#2A2D3A' }, 'v-bow': { gear: 'bow', gearCol: '#FF8A4C' },
    'c-honey': { col: ['#FFD466', '#C9861C', '#FFF8DC'] }, 'c-sky': { col: ['#8FD0FF', '#2F78D0', '#EAF6FF'] } } },
  axo: { make: axo, face: [.29, .86], poses: {
    idle: {}, thinking: { look: [.04, .04], arms: 'chin', accent: BLUE }, approval: { big: 1.18, arms: 'up', accent: ORANGE, flare: 1 },
    finished: { mode: 1, arms: 'clap', accent: GREEN, flare: .4 }, sleeping: { mode: 2, accent: VIOLET, flare: -.6 }, music: { mode: 1, gear: 'phones', gearCol: '#59C8FF' },
    'v-beanie': { gear: 'beanie', gearCol: '#59C8FF' }, 'v-glasses': { gear: 'glasses', gearCol: '#2A2D3A' }, 'v-bow': { gear: 'bow', gearCol: '#59C8FF' },
    'c-blue': { col: ['#A9D8FF', '#3F7FD6', '#EEF8FF'], gillCol: '#5B8CFF' }, 'c-gold': { col: ['#FFE08A', '#D08E1E', '#FFF9E2'], gillCol: '#FF9A3C' } } },
  miso: { make: miso, face: [.30, .78], poses: {
    idle: {}, thinking: { look: [.045, .05], arms: 'chin', accent: BLUE, ears: .55 }, approval: { big: 1.14, arms: 'up', accent: ORANGE, ears: .3, wag: 1 },
    finished: { mode: 1, arms: 'clap', accent: GREEN, wag: .5 }, sleeping: { mode: 2, accent: VIOLET, ears: .8 }, music: { mode: 1, gear: 'phones', gearCol: '#59C8FF' },
    'v-beanie': { gear: 'beanie', gearCol: '#59C8FF' }, 'v-glasses': { gear: 'glasses', gearCol: '#2A2D3A' }, 'v-bow': { gear: 'bow', gearCol: '#59C8FF' },
    'c-grey': { col: ['#C3C9D9', '#6B7391', '#FFFFFF'] }, 'c-black': { col: ['#4A4E63', '#1D2030', '#F4F1FF'] } } } };
