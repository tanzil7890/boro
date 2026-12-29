// Wisp, the first of Boro's built-in characters and the default: a small ghost, white with a
// lilac shade, that floats. Its sheet ends in a wavy hem. A spark floats beside it and takes the
// state's colour: yellow normally, blue while Claude works, orange when Claude needs you, green
// when done, violet asleep.
// Drawn by figure-shader.js. Units: x right, y up, z towards the viewer; the head is 0.8 wide (half width).
//
// The rule of packs.js holds here too: every pose stays inside the idle pose's outline box
// (make.py checks it, 5 pt leeway). The idle spark sits high, above the arm's reach, so that
// box has room for the spark over the head when Claude needs you.
const BLUE = '#6E86FF', ORANGE = '#FF8A1F', GREEN = '#3DDC84', VIOLET = '#A58BFF', YELLOW = '#FFD666', INK = '#0B0D1C', LILAC = '#8A7FDB';
const PI = Math.PI;
// Where a point at height y (on the centre line) lands on the picture, in the shader's units.
const uvY = y => { const py = y - .95, pz = -6; return 4.15 * (py * .9872 + pz * -.1596) / (py * -.1596 + pz * -.9872); };
// A part of the body: centre, radii, turn (counter-clockwise), how softly it joins the rest.
const E = (c, r, rot = 0, k = .2) => ({ c, r, rot, k });
// Solid parts: an ellipsoid, and an arc (a stitch or a band, facing forward). g = gloss, f = 1 eye glints, 2 a light.
const SE = (c, r, col, o = {}) => ({ t: 0, c, b: [...r, 0], col, rz: o.rz || 0, ry: o.ry || 0, rx: o.rx || 0, g: o.g ?? .15, f: o.f || 0 });
const SA = (c, ra, an, rb, col, o = {}) => ({ t: 1, c, b: [ra, an, rb, 0], col, rz: o.rz || 0, ry: o.ry || 0, rx: o.rx || 0, g: o.g ?? .1, f: o.f || 0 });
// A band from p to q ([x, y, z]) that bows out by `sag`, to the left of the way from p to q (to the right when negative).
const bow = (p, q, sag, rb, col, o = {}) => {
  const L = Math.hypot(q[0] - p[0], q[2] - p[2]) || 1e-6, ux = (q[0] - p[0]) / L, uz = (q[2] - p[2]) / L;   // the band's plane stands on this line
  const dy = q[1] - p[1], h = Math.hypot(L, dy) / 2, s = Math.abs(sag), k = sag < 0 ? -1 : 1;
  const nx = -k * dy / (2 * h), ny = k * L / (2 * h), ra = (h * h + s * s) / (2 * s);
  const cs = L / 2 + nx * (s - ra), cy = (p[1] + q[1]) / 2 + ny * (s - ra);
  return SA([p[0] + ux * cs, cy, p[2] + uz * cs], ra, Math.asin(Math.min(1, h / ra)), rb, col, { ...o, rz: Math.atan2(-nx, ny), ry: Math.atan2(uz, ux) });
};
// The colour of the things it talks through, and their dark parts.
const TALK = '#34C759', DARK = '#262A3A';
// A telephone handset from the ear (p) to the mouth (q), both [x, y, z], on the right of the face: a handle
// that bows away from the face, with a pad at each end that points to it.
const handset = (p, q, sag = -.1) => [bow(p, q, sag, .062, TALK, { g: .6 }),
  ...[p, q].map(e => SE([e[0] - .045, e[1], e[2]], [.145, .108, .1], TALK, { g: .6 }))];
// A headset on a head (centre line x 0, middle at height y, half width r): the band over the top, a cup on each
// side, and a microphone at m ([x, y, z]) on a boom from the right cup. o: cup (how thick the cups are),
// band ([height of its centre, radius], for a head that is not round), z0 (how far forward the boom starts).
const headset = (y, r, m, o = {}) => [SA([0, (o.band || [y - .08])[0], -.06], (o.band || [0, r])[1], 1.22, .042, DARK, { g: .5 }),
  ...[-1, 1].map(s => SE([s * (r - .01), y - .04, -.02], [o.cup || .105, .25, .23], TALK, { g: .45 })),
  bow([r - .03, y - .2, o.z0 || .16], m, -.09, .026, DARK, { g: .5 }), SE(m, [.075, .075, .075], DARK, { g: .5 })];
// A patch of colour dyed into the body: centre, radii, colour, soft edge, strength.
const P = (c, r, col, soft, a) => ({ c, r, col, soft, a });
// The body's material: white (A) with a lilac shadow side (C) and a little of the shade along
// the outline (edge), so the white also reads on a light boro.
const SKIN = { A: '#F4F1FF', C: LILAC, gloss: .55, edge: .7 };
// The two small arms, each [x, y, z, turn]: at its sides, one at the chin, both out, both together in front,
// one up to the handset at its ear, one up in a wave, both out to the sides (it floats along).
const ARMS = { down: [[-.80, -.36, .12, 1.0], [.80, -.36, .12, -1.0]], chin: [[-.80, -.36, .12, 1.0], [.34, -.20, .62, -1.1]],
               up: [[-.82, -.02, .1, 2.2], [.82, -.02, .1, -2.2]], clap: [[-.2, -.34, .68, -.7], [.2, -.34, .68, .7]],
               phone: [[-.80, -.36, .12, 1.0], [.80, -.05, .34, -.25]], wave: [[-.82, -.02, .1, 2.2], [.80, -.36, .12, -1.0]],
               out: [[-.86, -.1, .1, 1.6], [.86, -.1, .1, -1.6]] };

// One pose. look (where the eyes point), mode (1 happy eyes, 2 sleeping eyes), big (eye size),
// oh (a round mouth), arms (see ARMS), sink (the head and arms come down by this much; the hem
// stays), spark ([x, y]), dot (where the spark's small dot is from it, or false for none),
// accent (the spark's colour), phones (headphones on), phone (a handset at its ear), headset (a headset
// with a microphone), shift (points to the right in the 124 pt box).
function wisp(o = {}) {
  const sink = o.sink || 0, hy = .26 - sink, R = [.80, .80, .74];   // the head: centre (0, hy, 0), radii R
  // Where the front of the head is at (x, y), and how far it faces sideways there.
  const zOn = (x, y) => R[2] * Math.sqrt(Math.max(.02, 1 - (x / R[0]) ** 2 - ((y - hy) / R[1]) ** 2));
  const yawOn = (x, y) => Math.atan2(x / R[0] ** 2, zOn(x, y) / R[2] ** 2);
  const [lx, ly] = o.look || [0, 0], ew = .085 * (o.big || 1), eh = .125 * (o.big || 1), solids = [];
  for (const sx of [-1, 1]) {
    const x = sx * .265 + lx, y = hy - .06 + ly, z = zOn(x, y), ry = yawOn(x, y) * .85;
    if (!o.mode) solids.push(SE([x, y, z], [ew, eh, .045], INK, { ry, g: 1, f: 1 }));
    else if (o.mode == 1) solids.push(SA([x, y - ew * .6, z + .012], ew * 1.2, 1.02, .03, INK, { ry }));
    else solids.push(SA([x, y + ew * .55, z + .012], ew * 1.2, .95, .027, INK, { ry, rz: PI }));
  }
  const mx = lx * .5, [my, mw] = o.oh ? [hy - .24, .07] : [hy - .215, .055], mz = zOn(mx, my) + .012;
  solids.push(o.oh ? SE([mx, my, mz], [mw * .55, mw * .7, .03], '#3A2030', { g: .3 }) : SA([mx, my + mw * .55, mz], mw, 1.0, .018, '#3A2030', { rz: PI }));
  const [x, y] = o.spark || [.80, 1.27], col = o.accent || YELLOW;
  solids.push(SE([x, y, .1], [.105, .105, .105], col, { f: 2 }));
  if (o.dot !== false) { const [dx, dy] = o.dot || [.17, -.2]; solids.push(SE([x + dx, y + dy, .1], [.045, .045, .045], col, { f: 2 })); }
  if (o.phones) {
    const r = R[0] + .065;
    solids.push(SA([0, hy - .08, -.06], r, 1.22, .042, '#262A3A', { g: .5 }),
                SE([-r + .01, hy - .04, -.02], [.105, .25, .23], LILAC, { g: .45 }), SE([r - .01, hy - .04, -.02], [.105, .25, .23], LILAC, { g: .45 }));
  }
  if (o.phone) solids.push(...handset([.80, hy + .27, .5], [.52, hy - .33, .5]));
  if (o.headset) solids.push(...headset(hy, R[0] + .065, [.33, hy - .37, .7]));
  const body = [E([0, hy, 0], R), E([0, -.50, 0], [.77, .88, .68], 0, .3),
                ...ARMS[o.arms || 'down'].map(([x, y, z, rot]) => E([x, y - sink, z], [.125, .2, .125], rot, .1))];
  const patches = [-1, 1].map(s => P([s * .47, hy - .24, zOn(s * .47, hy - .24)], [.15, .095, .32], '#FF8FB3', .8, .5));
  return { body, patches, solids, ...SKIN, hem: [-1.02, .085, 6] };
}
// w x h: the still in pixels (3x), taller than Bud's and Bloom's: the spark needs the room over the head.
// Every pose uses the same camera.
const PACK = { w: 372, h: 360, zm: .94, cy: .0814, tb: { zm: .6, cy: uvY(.26) }, poses: {
  idle: {}, idleAlt: { look: [.055, .045], spark: [.78, 1.23] },
  // It sinks a little, and the spark comes down to rest by its arm, out of the way of the z's (drawn top right).
  sleeping: { mode: 2, sink: .12, accent: VIOLET, spark: [.93, -.12], dot: [.06, .17] },
  music: { mode: 1, phones: true },
  thinking: { look: [.045, .05], arms: 'chin', accent: BLUE, spark: [.72, 1.27] },
  // The spark jumps over its head, as high as the idle spark, so it stays inside the idle outline.
  approval: { big: 1.14, arms: 'up', oh: true, accent: ORANGE, spark: [.02, 1.27], dot: [.19, -.13] },
  finished: { mode: 1, arms: 'clap', accent: GREEN },
  // The file lands on the left of the box (x 24 to 46 pt): lean away a little, so it does not cover an eye.
  // The spark keeps its place in the picture, inside the idle outline.
  shelf: { mode: 1, shift: 5.5, spark: [.68, 1.27] },
  // The watch is drawn top right (x 70 to 96 pt, y 32 to 58 pt): duck under it, so it does not cover an eye.
  meeting: { look: [.055, .035], sink: .2, shift: -3 },
  // On the phone: the handset at its ear, held up with one arm, and it talks.
  call: { look: [.04, .03], oh: true, arms: 'phone', phone: true },
  // In a meeting: a headset with a microphone, and a wave to the others.
  inMeeting: { arms: 'wave', headset: true } },
  // Out on the desktop (see DeskCharacter.swift). These only have to fit the picture, not the idle outline.
  desk: { walkA: { arms: 'out', look: [.05, 0] }, walkB: { look: [.05, .02] }, drag: { big: 1.14, oh: true }, perk: { big: 1.14, look: [0, .03] },
    boop: { mode: 1 }, lookLeft: { look: [-.07, .01] }, lookRight: { look: [.07, .01] }, fall: { big: 1.14, oh: true, arms: 'up' },
    land: { mode: 2, arms: 'out', sink: .1 }, yawn: { mode: 2, oh: true, arms: 'up' }, slump: { mode: 2, sink: .16, dot: false, spark: [.9, -.2], accent: LILAC },
    hello: { mode: 1, arms: 'wave' } } };
// Everything to render: [file, pose, width, height].
const JOBS = [];
for (const [s, o] of Object.entries(PACK.poses))
  JOBS.push([`wisp/${s}`, { ...wisp(o), zm: PACK.zm, cy: PACK.cy, ox: (o.shift || 0) * 2 * PACK.zm / (PACK.h / 3) }, PACK.w, PACK.h]);
for (const [s, o] of Object.entries(PACK.desk)) JOBS.push([`wisp/desk-${s}`, { ...wisp(o), zm: PACK.zm, cy: PACK.cy }, PACK.w, PACK.h]);
// Touch Bar stills: the face and shoulders. The whole still is the "face" of the manifest (the
// round clone faces in the closed pill). The spark sits in the top right corner, which the round
// faces cut off.
for (const s of ['idle', 'thinking', 'approval', 'finished', 'sleeping'])
  JOBS.push([`wisp/tb-${s}`, { ...wisp({ ...PACK.poses[s], sink: 0, spark: [.70, .975], dot: false }), ...PACK.tb }, 180, 180]);
// One ball of the body's material, for the puff when a movie starts (make.py builds movie.png from it).
JOBS.push(['wisp/_ball', { body: [E([0, 0, 0], [.6, .6, .6])], patches: [], solids: [], ...SKIN, zm: .48, cy: uvY(0) }, 120, 120]);
