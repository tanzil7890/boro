// Five fuzzy character options for Boro (round 5): Tuft, Moss, Pom, Ember and Nim.
// Each is a bust (head, shoulders, two small arms) that fades out at the bottom, with one
// trick that shows the state in a colour: blue working, orange needs you, green done, violet asleep.
// Units: x right, y up, z towards the viewer; the head is about 0.8 wide (half width).
const BLUE = '#6E86FF', ORANGE = '#FF8A1F', GREEN = '#3DDC84', VIOLET = '#A58BFF', INK = '#0B0D1C';
const PI = Math.PI;
// Fur ellipsoid: centre, radii, turn (counter-clockwise), how softly it joins the rest.
const E = (c, r, rot = 0, k = .2) => ({ c, r, rot, k });
// Solid shapes: ellipsoid, arc (stitch or ring), capsule, cap. g = gloss, f = 1 eye glints, 2 a light.
const SE = (c, r, col, o = {}) => ({ t: 0, c, b: [...r, 0], col, rz: o.rz || 0, ry: o.ry || 0, g: o.g ?? .15, f: o.f || 0 });
const SA = (c, ra, an, rb, col, o = {}) => ({ t: 1, c, b: [ra, an, rb, 0], col, rz: o.rz || 0, ry: o.ry || 0, g: o.g ?? .1, f: o.f || 0 });
const SC = (a, b, r, col, o = {}) => ({ t: 2, c: a, b: [b[0] - a[0], b[1] - a[1], b[2] - a[2], r], col, rz: 0, ry: 0, g: o.g ?? .15, f: o.f || 0 });
const SH = (c, r, y0, col, o = {}) => ({ t: 3, c, b: [...r, y0], col, rz: o.rz || 0, ry: o.ry || 0, g: o.g ?? .08, f: o.f || 0 });
// A ring lying flat (a collar): centre, radius, thickness, depth as a part of the width.
const ST4 = (c, R, r, col, o = {}) => ({ t: 4, c, b: [R, r, o.deep ?? 1, 0], col, rz: 0, ry: 0, g: o.g ?? .2, f: o.f || 0 });
// Patch of dyed fur: centre, radii, colour; soft edge, strength, fur length there (1 = full)
// and how strongly the length applies (la; a patch with a = 0 only trims the fur).
const P = (c, r, col, o = {}) => ({ c, r, col, soft: o.soft ?? .3, a: o.a ?? 1, len: o.len ?? 1, la: o.la ?? (o.len === undefined ? 0 : o.a ?? 1), rot: o.rot || 0 });
// Shorter fur around the eyes, so they are not covered.
const trim = (h, y, len = .5, r = [.62, .30, .5]) => P([h.c[0], y, zOn(h, h.c[0], y)], r, '#000000', { a: 0, la: 1, len, soft: .5 });
// Where the front of the head h is at (x, y), and how far it faces sideways there.
const zOn = (h, x, y) => h.c[2] + h.r[2] * Math.sqrt(Math.max(.02, 1 - ((x - h.c[0]) / h.r[0]) ** 2 - ((y - h.c[1]) / h.r[1]) ** 2));
const yawOn = (h, x, y) => Math.atan2((x - h.c[0]) / h.r[0] ** 2, (zOn(h, x, y) - h.c[2]) / h.r[2] ** 2);

// Eyes (mode 0 open, 1 happy, 2 asleep), and an optional mouth and nose, on the head h.
function face(h, lf, o) {
  const out = [], [lx, ly] = o.look || [0, 0], [ew, eh] = o.es;
  for (const sx of [-1, 1]) {
    const x = h.c[0] + sx * o.ex + lx, y = o.ey + ly, z = zOn(h, x, y), ry = yawOn(h, x, y) * .85;
    if (!o.mode) out.push(SE([x, y, z + lf * .45], [ew, eh, .05], INK, { ry, g: 1, f: 1 }));
    else if (o.mode == 1) out.push(SA([x, y - ew * .6, z + lf * .9], ew * 1.25, 1.02, .03, INK, { ry }));
    else out.push(SA([x, y + ew * .55, z + lf * .9], ew * 1.25, .95, .028, INK, { ry, rz: PI }));
  }
  if (o.nose) { const [y, w, hh, col] = o.nose; out.push(SE([h.c[0] + lx * .4, y, zOn(h, h.c[0], y) + lf * .7], [w, hh, .04], col, { g: .7 })); }
  if (o.mouth) { const [y, w] = o.mouth; out.push(SA([h.c[0] + lx * .4, y + w * .55, zOn(h, h.c[0], y) + lf * .9], w, 1.0, .017, o.mouthCol || '#4A2230', { rz: PI })); }
  return out;
}
// Two blush patches on the cheeks.
const blush = (h, x, y, col = '#FF6F86', a = .55) => [-1, 1].map(s => P([h.c[0] + s * x, y, zOn(h, h.c[0] + s * x, y)], [.15, .095, .32], col, { soft: .8, a, len: .6 }));
// Things to wear: 'phones', 'beanie', 'glasses', 'bow'. top = the height of the fur on the head.
function gear(h, L, kind, col, eye, fl = L * .55) {
  const cx = h.c[0], cy = h.c[1];
  if (kind == 'phones') {
    const R = h.r[0] + L + .03;
    return [SA([cx, cy - .08, -.06], R, 1.22, .042, '#262A3A', { g: .5 }),
            SE([cx - R + .01, cy - .04, -.02], [.105, .25, .23], col, { g: .45 }), SE([cx + R - .01, cy - .04, -.02], [.105, .25, .23], col, { g: .45 })];
  }
  if (kind == 'beanie') {
    const r = [h.r[0] + L * .95, h.r[1] + L * .95, h.r[2] + L * .95];
    return [SH([cx, cy, 0], r, h.r[1] * .46, col), SE([cx, cy + h.r[1] * .46, 0], [h.r[0] * .888 + L + .075, .085, h.r[2] * .888 + L + .075], col, { g: .05 }),
            SE([cx, cy + r[1] + .09, 0], [.14, .14, .14], '#FFFFFF', { g: .05 })];
  }
  if (kind == 'glasses') {
    const out = [];
    for (const s of [-1, 1]) { const x = cx + s * eye.ex, z = zOn(h, x, eye.ey) + fl + .05; out.push(SA([x, eye.ey, z], eye.es[1] * 1.42, PI, .017, col, { ry: yawOn(h, x, eye.ey) * .8, g: .7 })); }
    const zb = zOn(h, cx, eye.ey) + fl + .05;
    out.push(SC([cx - eye.ex + eye.es[1] * 1.42, eye.ey + .02, zb - .02], [cx + eye.ex - eye.es[1] * 1.42, eye.ey + .02, zb - .02], .016, col, { g: .7 }));
    return out;
  }
  if (kind == 'bow') {
    const y = cy - h.r[1] - .02, z = .66;
    return [SE([cx - .15, y, z], [.15, .1, .06], col, { rz: -.35, g: .2 }), SE([cx + .15, y, z], [.15, .1, .06], col, { rz: .35, g: .2 }), SE([cx, y, z + .03], [.06, .065, .06], col, { g: .2 })];
  }
  return [];
}
// The two small arms. Each: [x, y, z, turn]; default hangs at the sides of the chest.
const ARMS = { down: [[-.50, -.68, .34, .32], [.50, -.68, .34, -.32]],
               chin: [[-.50, -.68, .34, .32], [.26, -.36, .64, -1.0]],
               up: [[-.70, -.34, .22, .95], [.70, -.34, .22, -.95]],
               clap: [[-.17, -.46, .64, -.55], [.17, -.46, .64, .55]],
               tuck: [[-.40, -.74, .44, .9], [.40, -.74, .44, -.9]] };
const arms = (list, k = .1) => list.map(([x, y, z, rot]) => E([x, y, z], [.15, .245, .15], rot, k));
const TORSO = E([0, -.82, -.02], [.60, .66, .54], 0, .22);
// The bust is cut off by the bottom edge of the picture; ?fade=1 lets it fade out there instead.
const QS = new URLSearchParams(location.search), FADE = QS.get('fade') ? [-1.30, .34] : [0, 0];

// 1. Tuft: apricot, a curl of fur on top. The curl stands up when Claude needs you; its tip takes the state's colour.
function tuft(o = {}) {
  const L = .11, H = { c: [0, .30, 0], r: [.84, .74, .74] }, [A, C, B] = o.col || ['#FFAE78', '#D4573A', '#FFE9D2'];
  const up = o.up ?? 0, k = 1 - up, eye = { ex: .275, ey: .32, es: [.082 * (o.big || 1), .124 * (o.big || 1)], look: o.look, mode: o.mode };
  const fur = [E(H.c, H.r), TORSO, ...arms(ARMS[o.arms || 'down']), ...(o.gear == 'beanie' ? [] :   // the hat covers the curl
               [E([.03 * k, 1.07, 0], [.115, .18, .10], -.3 * k, .12), E([.13 * k, 1.21 + .05 * up, 0], [.088, .135, .08], -1.0 * k, .1), E([.245 * k, 1.235 + .11 * up, 0], [.062, .085, .06], -1.5 * k, .08)])];
  const patches = [trim(H, .30, .55, [.66, .40, .5]), P([0, .22, .62], [.62, .45, .5], B, { soft: .45, a: .92 }), P([0, -.80, .5], [.36, .46, .4], B, { soft: .4, a: .9 }), ...blush(H, .50, .08)];
  if (o.accent) patches.push(P([.26 * k, 1.25 + .14 * up, 0], [.13, .13, .3], o.accent, { soft: .6, a: .95 }));
  return { fur, patches, solids: [...face(H, L * .55, eye), ...gear(H, L, o.gear, o.gearCol || BLUE, eye)], A, C, L, F: 40, droop: .9, dk: 10, fade: FADE, zm: 1.0, cy: .10 };
}
// 2. Moss: sage green and shaggy, one gumdrop with a sprout. The sprout opens as work gets done, and its bud takes the state's colour.
function moss(o = {}) {
  const L = .165, H = { c: [0, -.02, 0], r: [.78, .94, .70] }, [A, C, B] = o.col || ['#A5C87C', '#3C7A45', '#F6EFCB'];
  const g = o.grow ?? .55, eye = { ex: .215, ey: .16, es: [.066 * (o.big || 1), .092 * (o.big || 1)], look: o.look, mode: o.mode, mouth: [-.09, .075] };
  const fur = [E(H.c, H.r), E([0, -.92, 0], [.86, .56, .72], 0, .3),
               ...(o.arms == 'up' ? [[-.80, -.30, .2, 1.0], [.80, -.30, .2, -1.0]] : o.arms == 'clap' ? [[-.2, -.52, .7, -.5], [.2, -.52, .7, .5]] : o.arms == 'chin' ? [[-.72, -.62, .3, .5], [.3, -.36, .68, -1.0]] : [[-.72, -.62, .3, .5], [.72, -.62, .3, -.5]])
                 .map(([x, y, z, r]) => E([x, y, z], [.13, .22, .13], r, .1))];
  const patches = [trim(H, .10, .45, [.50, .36, .5]), P([0, .02, .64], [.40, .30, .4], B, { soft: .5, a: .9 }), ...blush(H, .40, -.06, '#FF8E7A', .5)];
  const top = H.c[1] + H.r[1] + L * .5, sx = .02, ty = top + .30, a = .15 + 1.0 * g, leaf = '#6FB34A';
  const solids = [...face(H, L * .5, eye), SC([0, top - .1, 0], [sx, ty, 0], .026, '#5B9A3C'),
                  SE([sx - .13 * Math.cos(a - .2) , ty + .13 * Math.sin(a - .2) * .6 + .02, 0], [.15, .062, .05], leaf, { rz: -(a - .2) * .6 + .0, g: .35 }),
                  SE([sx + .13 * Math.cos(a - .2), ty + .13 * Math.sin(a - .2) * .6 + .02, 0], [.15, .062, .05], leaf, { rz: (a - .2) * .6, g: .35 }),
                  ...(o.accent ? [SE([sx, ty + .05, .02], [.07, .07, .07], o.accent, { f: 2 })] : []),
                  ...gear(H, L, o.gear, o.gearCol || ORANGE, eye, L * .45)];
  return { fur, patches, solids, A, C, L, F: 27, droop: 1.5, dk: 9, fade: FADE, zm: 1.0, cy: .085 };
}
// 3. Pom: lilac, with two long soft ears. The ears lift when Claude needs you; the bow on one ear takes the state's colour.
function pom(o = {}) {
  const L = .12, H = { c: [0, .28, 0], r: [.80, .72, .72] }, [A, C, B] = o.col || ['#B9A5FF', '#6646D4', '#F6F1FF'];
  const th = o.ears ?? .16, ec0 = o.earCol || (o.col ? o.col[1] : '#8F6FF2'), eye = { ex: .265, ey: .34, es: [.078 * (o.big || 1), .118 * (o.big || 1)], look: o.look, mode: o.mode, nose: [.14, .05, .036, '#FF8AA5'], mouth: [.045, .05] };
  const base = [.68, .74], ec = s => [s * base[0] + s * Math.sin(th) * .56, base[1] - Math.cos(th) * .56, .12], ear = s => E(ec(s), [.2, .60, .17], s * th, .07);
  const fur = [E(H.c, H.r), TORSO, ...arms(ARMS[o.arms || 'down']), ear(-1), ear(1)];
  const patches = [trim(H, .33), P([0, .10, .68], [.30, .21, .3], B, { soft: .55, len: .5, a: .95 }), P([0, -.80, .5], [.36, .46, .4], B, { soft: .4, a: .9 }), ...blush(H, .50, .10, '#FF7FA8', .5),
                   ...[-1, 1].map(s => P(ec(s), [.23, .64, .3], ec0, { soft: .25, rot: s * th, a: o.col ? .55 : 1 }))];
  const bx = -(base[0] - .04), by = base[1] + .12, bc = o.accent || '#FF8AA5';
  const solids = [...face(H, L * .55, eye), SE([bx - .1, by, .22], [.11, .075, .05], bc, { rz: -.4, g: .25 }), SE([bx + .1, by, .22], [.11, .075, .05], bc, { rz: .4, g: .25 }), SE([bx, by, .25], [.05, .05, .05], bc, { g: .25 }),
                  ...gear(H, L, o.gear, o.gearCol || '#FFD166', eye)];
  return { fur, patches, solids, A, C, L, F: 36, droop: 1.0, dk: 10, fade: FADE, zm: 1.03, cy: .04 };
}
// 4. Ember: coral, with two soft pointed ears, a cream mask and a tail. The tail's tip takes the state's colour.
function ember(o = {}) {
  const L = .105, H = { c: [0, .24, 0], r: [.84, .70, .72] }, [A, C, B] = o.col || ['#FF7A52', '#BE332D', '#FFF2E0'];
  const ea = o.ears ?? .40, eye = { ex: .29, ey: .33, es: [.08 * (o.big || 1), .12 * (o.big || 1)], look: o.look, mode: o.mode, nose: [.10, .058, .042, INK] };
  const ear = s => E([s * (.54 + .1 * Math.sin(ea)), .90 + .12 * Math.cos(ea), -.05], [.20, .29, .13], -s * ea, .1);
  const tw = o.wag || 0, tail = E([.86 + tw * .1, -.78, -.3], [.24, .47, .22], -.5 - tw * .5, .12);
  const fur = [E(H.c, H.r), TORSO, ...arms(ARMS[o.arms || 'down']), ear(-1), ear(1), tail];
  const tip = [1.07 + tw * .3, -.40 + tw * .02, -.3];
  const patches = [trim(H, .34, .55), P([0, -.06, .6], [.64, .36, .5], B, { soft: .22, len: .6 }), P([0, -.70, .5], [.40, .40, .4], B, { soft: .35 }),
                   ...[-1, 1].map(s => P([s * (.54 + .1 * Math.sin(ea)), .92 + .11 * Math.cos(ea), .1], [.095, .17, .12], '#6A1F22', { soft: .5, len: .35, rot: -s * ea })),
                   P(tip, [.24, .25, .4], o.accent || B, { soft: .3 }), ...blush(H, .52, .04, '#FF8E7A', .45)];
  return { fur, patches, solids: [...face(H, L * .6, eye), ...gear(H, L, o.gear, o.gearCol || '#3FA7FF', eye)], A, C, L, F: 42, droop: .8, dk: 10, fade: FADE, zm: .985, cy: .075 };
}
// 5. Nim: sky blue with a cream face, like a hood, and a small light on a stalk. The light takes the state's colour.
function nim(o = {}) {
  const L = .13, H = { c: [0, .24, 0], r: [.82, .74, .72] }, [A, C, B] = o.col || ['#79B4FF', '#2B5BD2', '#FFF5E4'];
  const eye = { ex: .235, ey: .29, es: [.074 * (o.big || 1), .11 * (o.big || 1)], look: o.look, mode: o.mode, mouth: [.075, .055] };
  const fur = [E(H.c, H.r), TORSO, ...arms(ARMS[o.arms || 'down']), E([-.63, .90, -.05], [.2, .2, .15], 0, .1), E([.63, .90, -.05], [.2, .2, .15], 0, .1)];
  const patches = [P([0, .23, .68], [.555, .465, .46], B, { soft: .09, len: .34 }), P([0, -.80, .5], [.34, .44, .4], B, { soft: .4, a: .9 }), ...blush(H, .40, .075, '#FF8597', .6)];
  const bend = o.bend || 0, top = H.c[1] + H.r[1] + L * .4, lamp = o.accent || '#C8D4F0';
  const solids = [...face(H, L * .34, eye), SC([0, top - .08, 0], [bend, top + .26, 0], .022, '#3B4C80', { g: .4 }), SE([bend * 1.15, top + .33, 0], [.105, .105, .105], lamp, o.accent ? { f: 2 } : { g: .6 }),
                  ...gear(H, L, o.gear, o.gearCol || '#FF7A9C', eye, L * .34)];
  return { fur, patches, solids, A, C, L, F: 34, droop: 1.1, dk: 10, fade: FADE, zm: 1.0, cy: .1 };
}

// The pictures of each option: the states, things to wear, and other colours.
const SETS = {};
SETS.fuzzy = {
  tuft: { make: tuft, face: [.27, .70], poses: {
    idle: {}, thinking: { look: [.045, .05], arms: 'chin', accent: BLUE, up: .35 }, approval: { big: 1.14, up: 1, arms: 'up', accent: ORANGE, look: [0, .01] },
    finished: { mode: 1, arms: 'clap', accent: GREEN, up: .5 }, sleeping: { mode: 2, arms: 'tuck', accent: VIOLET }, music: { mode: 1, gear: 'phones', gearCol: BLUE },
    'v-beanie': { gear: 'beanie', gearCol: '#4C6FFF', up: 0 }, 'v-glasses': { gear: 'glasses', gearCol: '#2A2D3A' }, 'v-bow': { gear: 'bow', gearCol: '#4C6FFF' },
    'c-mint': { col: ['#8EDDB6', '#2E9471', '#F1FFF6'] }, 'c-sky': { col: ['#8DC3FF', '#3A6BD8', '#F2F8FF'] } } },
  moss: { make: moss, face: [.13, .76], poses: {
    idle: {}, thinking: { look: [.04, .045], arms: 'chin', grow: .2, accent: BLUE }, approval: { big: 1.16, arms: 'up', grow: .75, accent: ORANGE },
    finished: { mode: 1, arms: 'clap', grow: 1, accent: GREEN }, sleeping: { mode: 2, grow: 0, accent: VIOLET }, music: { mode: 1, gear: 'phones', gearCol: ORANGE },
    'v-beanie': { gear: 'beanie', gearCol: '#FF8A4C' }, 'v-glasses': { gear: 'glasses', gearCol: '#2A2D3A' }, 'v-bow': { gear: 'bow', gearCol: '#FF8A4C' },
    'c-honey': { col: ['#F2C76B', '#B9791F', '#FFF6DA'] }, 'c-rose': { col: ['#F3A0B4', '#B8496A', '#FFF1F3'] } } },
  pom: { make: pom, face: [.17, .80], poses: {
    idle: {}, thinking: { look: [.045, .05], arms: 'chin', accent: BLUE, ears: .24 }, approval: { big: 1.14, arms: 'up', accent: ORANGE, ears: .52 },
    finished: { mode: 1, arms: 'clap', accent: GREEN, ears: .38 }, sleeping: { mode: 2, arms: 'tuck', accent: VIOLET, ears: .04 }, music: { mode: 1, gear: 'phones', gearCol: '#FFD166', ears: .1 },
    'v-beanie': { gear: 'beanie', gearCol: '#FF7FA8' }, 'v-glasses': { gear: 'glasses', gearCol: '#2A2D3A' }, 'v-bow': { gear: 'bow', gearCol: '#FFD166' },
    'c-cream': { col: ['#FFE2B8', '#D08A4E', '#FFFDF5'] }, 'c-mint': { col: ['#9FE3C4', '#33997A', '#F3FFF8'] } } },
  ember: { make: ember, face: [.31, .76], poses: {
    idle: {}, thinking: { look: [.045, .05], arms: 'chin', accent: BLUE, ears: .5 }, approval: { big: 1.14, arms: 'up', accent: ORANGE, ears: .22, wag: 1 },
    finished: { mode: 1, arms: 'clap', accent: GREEN, wag: .6 }, sleeping: { mode: 2, arms: 'tuck', accent: VIOLET, ears: .85 }, music: { mode: 1, gear: 'phones', gearCol: '#3FA7FF' },
    'v-beanie': { gear: 'beanie', gearCol: '#3FA7FF' }, 'v-glasses': { gear: 'glasses', gearCol: '#2A2D3A' }, 'v-bow': { gear: 'bow', gearCol: '#3FA7FF' },
    'c-grey': { col: ['#AEB6C8', '#565E78', '#FFFFFF'] }, 'c-gold': { col: ['#FFC24A', '#C9781A', '#FFF8E4'] } } },
  nim: { make: nim, face: [.30, .76], poses: {
    idle: {}, thinking: { look: [.04, .045], arms: 'chin', accent: BLUE, bend: .08 }, approval: { big: 1.15, arms: 'up', accent: ORANGE },
    finished: { mode: 1, arms: 'clap', accent: GREEN }, sleeping: { mode: 2, arms: 'tuck', accent: VIOLET, bend: -.16 }, music: { mode: 1, gear: 'phones', gearCol: '#FF7A9C', bend: .1 },
    'v-beanie': { gear: 'beanie', gearCol: '#FF7A9C' }, 'v-glasses': { gear: 'glasses', gearCol: '#2A2D3A' }, 'v-bow': { gear: 'bow', gearCol: '#FF7A9C' },
    'c-pink': { col: ['#FF9EBB', '#C8477A', '#FFF7EE'] }, 'c-green': { col: ['#8FD69A', '#2F8F58', '#FFF8E6'] } } } };
