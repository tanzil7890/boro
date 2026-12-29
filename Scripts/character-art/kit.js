// Kit, one of Boro's built-in characters: a pale tabby kitten with big eyes, a white bib, muzzle and socks. Put
// together like Pip (a stance sets where its chest, hips and head are; the rest hangs on those), with fine fur and soft
// shadows, turned a little to one side. What makes it a kitten: a large round head with low full cheeks, big dark
// round eyes set low and wide apart, a tiny nose and mouth close under them, a blush, large ears, a short round body,
// a ringed tail, and a tabby's soft stripes around its body, legs and tail. Drawn by figure-shader.js.
// Units as in wisp.js; z is the way it faces; the ground is at y = -1.
// Pose words as Pip's: stance (sit, stand, bow, lie), legs (stepL, stepR, dangle, padA, padB), arms (up, wave, chin,
// phone, reach), ears (up, back, flat), tail (up, hook, wrap, low, out), eyes (wide, half, happy, sleep, wink),
// mouth (oh, yawn), look ([x, y]: it turns its head), hy / hp / tilt (the head's turn, nod and tilt), byaw (how far
// the whole kitten is turned: an eye that is then on the far side is left out).
function kit(o = {}) {
  const FUR = '#CDC4B6', SHADE = '#7C7166', MARK = '#7B7067', WHITE = '#FFFBF5', PINK = '#EE93A2', EAR = '#F0B9BA', BLUSH = '#F7A8A8', LINE = '#4A3F39', TOE = '#B9AEA3', GUM = '#5A1E2A', EYE = '#0B0B0D';
  const happy = o.eyes == 'happy' || o.eyes == 'wink', worn = o.phones || o.phone || o.headset;
  const st = o.stance || (o.legs && o.legs != 'sit' ? 'stand' : 'sit'), [lx, ly] = o.look || [0, 0];
  const [Cst, Hp, hd, nod] = { stand: [[0, -.44, .14], [0, -.46, -.46], [0, .5, .26], 0], sit: [[0, -.34, .08], [0, -.7, -.24], [0, .56, .16], 0],
    bow: [[0, -.64, .18], [0, -.36, -.42], [0, .46, .32], -.2], lie: [[0, -.68, .1], [0, -.72, -.48], o.eyes == 'sleep' ? [0, .2, .4] : [0, .36, .36], o.eyes == 'sleep' ? .3 : .1] }[st];
  const Hc = vadd(Cst, hd), yaw = worn ? 0 : (o.hy ?? -.3) + lx * 2.2, pitch = nod + (o.hp || 0) - ly * 2, roll = o.tilt || 0, en = o.ears || 'up';
  const H = v => vadd(Hc, vrot(v, yaw, pitch, roll));
  const on = (v, r, col, q = {}) => ({ ...SE(H(v), r, col, { ...q, ry: -(yaw + (q.ry || 0)), rx: pitch + (q.rx || 0), rz: roll + (q.rz || 0) }), iris: q.iris || 0, slit: q.slit });
  const arcOn = (v, ra, an, rb, col, q = {}) => SA(H(v), ra, an, rb, col, { ry: -(yaw + (q.ry || 0)), rx: pitch + (q.rx || 0), rz: roll + (q.rz || 0) });
  const open = o.mouth == 'yawn' ? 2 : o.mouth == 'oh' ? 1 : 0;

  // The head: a round skull, full cheeks with a tuft of fur at each jaw, a short muzzle (a bridge, two pale pads, a
  // pale chin), and two large ears.
  const earTip = { up: [.47, .58, -.06], back: [.6, .42, -.28], flat: [.72, .3, -.1] }[en];
  const body = [E(Hc, [.52, .44, .46], roll), ...[-1, 1].map(s => E(H([s * .31, -.19, .1]), [.27, .22, .25], 0, .16)),
    E(H([0, -.1, .39]), [.085, .1, .09], 0, .09),
    ...[-1, 1].map(s => tint(E(H([s * .072, -.2, .425]), [.098, .078, .088], 0, .05), WHITE)), tint(E(H([0, -.285 - open * .04, .37]), [.085, .058, .09], 0, .05), WHITE),
    ...[-1, 1].map(s => C(H([s * .3, .2, -.02]), H([s * earTip[0], earTip[1], earTip[2]]), .2, .065, .08, [1, .45])),
    C(vadd(Cst, [0, .16, .08]), H([0, -.22, -.12]), .25, .24, .18), ring(C(Hp, Cst, .34, .31, .22), [9, .4, .62]),
    tint(E(vadd(Cst, [0, -.07, .1]), [.27, .29, .27], 0, .22), WHITE), ...[-1, 1].map(s => E(vadd(Cst, [s * .19, -.02, .03]), [.15, .18, .17], 0, .14))];
  // Front legs: slender, ringed, with white socks.
  const paws = [];
  const fz = Cst[2] + .18, PAW = { up: [[-.15, Cst[1] + .12, Cst[2] + .46], [.15, Cst[1] + .12, Cst[2] + .46]], wave: [0, [.3, Cst[1] + .3, Cst[2] + .42]], chin: [0, [.1, Cst[1] + .36, Cst[2] + .52]],
    phone: [0, [.38, Cst[1] + .58, Cst[2] + .46]], reach: [0, [.6, Hc[1] + .36, Hc[2] + .2]] }[o.arms] || [0, 0];
  const STEP = { stepL: [[-.18, -.84, fz + .3], [.18, -.94, fz - .22]], stepR: [[-.18, -.94, fz - .22], [.18, -.84, fz + .3]], dangle: [[-.19, Cst[1] - .6, Cst[2] + .2], [.19, Cst[1] - .6, Cst[2] + .2]],
    padA: [[-.19, Cst[1] - .4, Cst[2] + .62], [.19, Cst[1] - .48, Cst[2] + .5]], padB: [[-.19, Cst[1] - .58, Cst[2] + .02], [.19, Cst[1] - .54, Cst[2] + .14]] }[o.legs] || [0, 0];
  [-1, 1].forEach((s, i) => { const flat = st == 'bow' || st == 'lie', paw = flat ? [s * .19, -.94, Cst[2] + .6] : PAW[i] || STEP[i] || [s * .16, -.94, fz], up = paw[1] > -.72;
    body.push(ring(C(vadd(Cst, [s * .16, -.12, .1]), vadd(paw, up ? [0, .02, -.08] : [0, .08, -.06]), .13, .095, .1), [12, 1 + i, .45]), tint(E(vadd(paw, up ? [0, -.04, .03] : [0, 0, 0]), up ? [.11, .12, .105] : [.125, .09, .16], 0, .07), WHITE));
    if (!up) paws.push(paw); });
  // Hind legs: a round, striped thigh folded under it when it sits or lies; a straight leg when it stands.
  const HSTEP = { stepL: [[-.21, -.94, Hp[2] - .2], [.21, -.84, Hp[2] + .3]], stepR: [[-.21, -.84, Hp[2] + .3], [.21, -.94, Hp[2] - .2]], dangle: [[-.21, Hp[1] - .58, Hp[2]], [.21, Hp[1] - .58, Hp[2]]],
    padA: [[-.21, Hp[1] - .4, Hp[2] - .52], [.21, Hp[1] - .48, Hp[2] - .4]], padB: [[-.21, Hp[1] - .56, Hp[2] + .3], [.21, Hp[1] - .52, Hp[2] + .2]] }[o.legs] || [0, 0];
  [-1, 1].forEach((s, i) => {
    if (st == 'sit' || st == 'lie') { const paw = st == 'sit' ? [s * .33, -.945, Hp[2] + .5] : [s * .42, -.955, Hp[2] + .34];
      body.push(ring(E(vadd(Hp, [s * .28, st == 'sit' ? -.02 : -.08, .12]), st == 'sit' ? [.21, .26, .31] : [.18, .2, .3], 0, .16), [8, .6 + i, .55]), tint(E(paw, [.125, .09, .16], 0, .07), WHITE));
      paws.push(paw);
    } else { const paw = HSTEP[i] || [s * .21, -.94, Hp[2] + .02]; body.push(ring(C(vadd(Hp, [s * .2, -.06, -.02]), vadd(paw, [0, .08, -.07]), .19, .098, .12), [10, 2 + i, .5]), tint(E(paw, [.125, .09, .16], 0, .07), WHITE));
      if (paw[1] < -.9) paws.push(paw); } });
  // The tail: long, in three parts, ringed, with a dark tip.
  const tn = o.tail || (happy ? 'hook' : st == 'sit' ? 'wrap' : 'up'), tb = vadd(Hp, [0, .1, -.27]);
  const bends = { up: [[0, .36, -.22], [.03, .36, -.02], [.1, .24, .12]], hook: [[0, .38, -.18], [.1, .32, .02], [.24, .1, .12]], wrap: [[.4, -.26, -.06], [.26, -.12, .34], [-.1, -.02, .3]],
    low: [[.04, -.16, -.34], [.07, -.12, -.24], [.1, .08, -.18]], out: [[0, .1, -.38], [0, .06, -.34], [0, .1, -.26]] }[tn];
  let tp = tb; const rr = [.115, .105, .095, .08];
  bends.forEach((d, i) => { const q = vadd(tp, d.map(v => v * .86)); body.push(ring(C(tp, q, rr[i], rr[i + 1], i ? .05 : .1), [13, i * 1.3, .6])); tp = q; });
  body.push(tint(E(tp, [.086, .086, .086], 0, .03), MARK));

  const solids = [];
  for (const s of [-1, 1]) {
    const big = o.eyes == 'wide' ? 1.14 : 1, q = { ry: s * .32, rx: -.08 }, m = o.eyes == 'wink' ? (s > 0 ? 'happy' : 'open') : o.eyes;
    const seen = Math.cos((o.byaw || 0) + yaw + s * .46), ex = s * .215, ey = -.035;
    if (seen >= (m == 'happy' || m == 'sleep' ? .55 : .3)) {
      if (m == 'happy') solids.push(arcOn([ex, ey - .04, .418], .1, 1.02, .026, LINE, q));
      else if (m == 'sleep') solids.push(arcOn([ex, ey + .045, .418], .1, .95, .024, LINE, { ...q, rz: Math.PI }));
      else {
        // An eye: large and round, set low and wide apart, most of it pupil (a kitten's), in a thin dark rim.
        const w = .118 * big, h = .122 * big * (m == 'half' ? .6 : 1);
        solids.push(on([ex, ey, .398], [w * 1.045, h * 1.045, .034], LINE, { ...q, rz: s * .08, g: .1 }));
        solids.push(on([ex, ey, .405], [w, h, .04], EYE, { ...q, rz: s * .08, g: 1, f: 3, iris: 1, slit: o.eyes == 'wide' ? .92 : 1.0 }));
      }
    }
    // The inside of the ear.
    const mid = [s * (.3 + earTip[0]) / 2 * 1.03, (.2 + earTip[1]) / 2 + .0, earTip[2] / 2 + .07], lean = roll - s * Math.atan2(earTip[0] - .3, earTip[1] - .2);
    solids.push(SE(H(mid), [.075, .11, .018], EAR, { ry: -yaw, rz: lean, g: .03 }));
  }
  solids.push(on([0, -.13, .508], [.042, .03, .028], PINK, { g: .65 }));
  if (open) solids.push(on([0, -.245 - open * .02, .45], [.06 + open * .02, .028 + open * .04, .09], GUM, { g: .2 }));
  else solids.push(on([0, -.166, .506], [.005, .018, .007], LINE), ...[-1, 1].map(s => arcOn([s * .036, -.158, .508], .036, .95, .0085, LINE, { rz: Math.PI })));
  // Whiskers, and two toe lines on each paw that is on the ground.
  for (const s of [-1, 1]) for (const k of [-1, 0, 1]) solids.push(on([s * .34, -.205 + k * .04, .3], [.2, .0058, .0058], WHITE, { rz: s * k * .17, ry: s * .55, g: 0 }));
  for (const p of paws) for (const s of [-1, 1]) solids.push(SE(vadd(p, [s * .04, -.008, .153]), [.0055, .024, .014], TOE, { g: 0 }));
  solids.push(...wear(o, { y: Hc[1], r: .52, z: Hc[2], ear: vadd(Hc, [.46, .16, .3]), lip: vadd(Hc, [.26, -.26, .54]), mic: vadd(Hc, [.22, -.3, .62]), shade: MARK }));
  // Dyed into the fur: three soft marks on its brow, one on each cheek, a white blaze up its nose, a blush, a darker line down its back.
  const patches = [...[-1, 0, 1].map(k => P(H([k * .11, .39, .26]), [.026, .1, .24], MARK, .5, .75)),
    ...[-1, 1].map(s => P(H([s * .47, -.1, .12]), [.13, .02, .24], MARK, .6, .55)),
    P(H([0, -.06, .46]), [.05, .12, .16], WHITE, .7, .85), ...[-1, 1].map(s => P(H([s * .33, -.16, .34]), [.1, .06, .2], BLUSH, .8, .5)),
    P(vadd(vmix(Hp, Cst, .5), [0, .3, -.02]), [.1, .12, .62], MARK, .6, .45)];
  return { body, solids, patches, A: FUR, C: SHADE, gloss: .1, edge: .5, fur: 1, fine: true, shadow: true };
}

// w x h: the still in pixels (3x). Every pose of the notch's states uses the same camera and the same turn, and stays
// inside the idle pose's outline box (make.py checks it).
const kitPose = (o, yaw = KIT.yaw) => ({ ...kit({ ...o, byaw: yaw }), zm: KIT.zm, cy: KIT.cy, T: { yaw } });
const KIT = { w: 372, h: 360, zm: .76, cy: uvY(-.17), yaw: .42, poses: {
  idle: {}, idleAlt: { look: [.06, .02] },
  sleeping: { eyes: 'sleep', hp: .16, hy: -.25 },
  music: { eyes: 'happy', phones: true },
  thinking: { look: [.05, .04], tilt: .14 },
  approval: { eyes: 'wide', arms: 'up' },
  finished: { eyes: 'happy' },
  shelf: { eyes: 'happy', shift: 4 },
  meeting: { look: [.05, .03], shift: -4 },
  call: { mouth: 'oh', phone: true },
  inMeeting: { headset: true } },
  // Out on the desktop (see DeskCharacter.swift): [pose, how far it is turned, drawn on a larger picture]. These
  // only have to fit the picture.
  desk: { walkA: [{ legs: 'stepL', tail: 'up' }, .95], walkB: [{ legs: 'stepR', tail: 'up' }, .95], drag: [{ eyes: 'wide', mouth: 'oh', legs: 'dangle', tail: 'low' }, .3],
    perk: [{ eyes: 'wide' }], boop: [{ eyes: 'happy' }], sit: [{}], lookLeft: [{ hy: -.95 }], lookRight: [{ hy: .12 }],
    fall: [{ eyes: 'wide', mouth: 'oh', legs: 'dangle', ears: 'back', tail: 'up' }, .3], land: [{ stance: 'bow', eyes: 'sleep', hp: .2, tail: 'up' }, .7],
    yawn: [{ eyes: 'sleep', mouth: 'yawn' }], slump: [{ stance: 'lie', eyes: 'half', tail: 'low' }, .7], hello: [{ eyes: 'happy', arms: 'wave' }],
    sleep: [{ stance: 'lie', eyes: 'sleep', tail: 'wrap' }, .7],
    // On its thread (it hangs by the scruff of its neck): a paw up for a new thread; its legs going as if it ran, ears
    // back and tail out (two steps); looking down as it lets itself down. Where the thread ends in each is in the
    // manifest ("grips").
    reach: [{ eyes: 'wide', mouth: 'oh', arms: 'reach', legs: 'dangle', tail: 'up' }, .3, 1],
    swing: [{ eyes: 'happy', legs: 'padA', ears: 'back', tail: 'out' }, .95, 1], swingB: [{ eyes: 'happy', legs: 'padB', ears: 'back', tail: 'out' }, .95, 1],
    lower: [{ legs: 'dangle', hp: .22, tail: 'low' }, .3, 1] } };
for (const [s, o] of Object.entries(KIT.poses)) JOBS.push([`kit/${s}`, { ...kitPose(o), ox: (o.shift || 0) * 2 * KIT.zm / (KIT.h / 3) }, KIT.w, KIT.h]);
for (const [s, [o, yaw, wide]] of Object.entries(KIT.desk)) { const k = wide ? WIDE : 1; JOBS.push([`kit/desk-${s}`, { ...kitPose(o, yaw), zm: KIT.zm * k }, KIT.w * k, KIT.h * k]); }
// Touch Bar stills: the head, seen a little from the side as on the big stills.
for (const s of ['idle', 'thinking', 'approval', 'finished', 'sleeping'])
  JOBS.push([`kit/tb-${s}`, { ...kitPose(KIT.poses[s]), zm: .5, cy: uvY(.2), ox: -.12 }, 180, 180]);
JOBS.push(['kit/_ball', { body: [E([0, 0, 0], [.6, .6, .6])], patches: [], solids: [], A: '#CDC4B6', C: '#7C7166', gloss: .1, edge: .5, fur: 1, fine: true, zm: .48, cy: uvY(0) }, 120, 120]);
