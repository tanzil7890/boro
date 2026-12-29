// Pip, one of Boro's built-in characters: a hound pup with a yellow collar. It is modelled part by part (skull, muzzle,
// cheeks, chin, ears, neck, chest, back, four tapered legs with paws, tail) and posed like a puppet: a stance sets where
// its chest, hips and head are, and the rest hangs on those. Drawn by figure-shader.js with fur and soft shadows on, and
// turned a little to one side (yaw), so its body shows. Units as in wisp.js; z is the way it faces; the ground is at y = -1.
// Pose words: stance (sit, stand, bow, lie), legs (stepL, stepR, dangle), arms (up, wave, chin, phone, out),
// ears (down, perk, back, tilt), tail (up, wag, down), eyes (wide, half, happy, sleep, wink), mouth (oh, yawn),
// hold (its mouth is shut on something), look ([x, y]: it turns its head), hy / hp / tilt (the head's turn, nod and
// tilt), byaw (how far the whole pup is turned: an eye that is then on the far side is left out).
const vadd = (a, b) => [a[0] + b[0], a[1] + b[1], a[2] + b[2]], vmix = (a, b, t) => a.map((v, i) => v + (b[i] - v) * t);
// Turn a point: tilt (about z), then nod (about x; + is down), then turn (about y; + brings its front to the right).
const vrot = ([x, y, z], yaw = 0, pitch = 0, roll = 0) => {
  let c = Math.cos(roll), s = Math.sin(roll); [x, y] = [x * c - y * s, x * s + y * c];
  c = Math.cos(pitch); s = Math.sin(pitch); [y, z] = [y * c - z * s, y * s + z * c];
  c = Math.cos(yaw); s = Math.sin(yaw); return [x * c + z * s, y, -x * s + z * c]; };
function pip(o = {}) {
  const FUR = '#FFF6EA', SHADE = '#C6A084', TAN = '#E59C56', SADDLE = '#C47F45', EAR = '#855234', BROW = '#F7CD98', NOSE = '#2B1F1D', LINE = '#3A2622',
    GUM = '#5A1E2A', TONGUE = '#FF7B93', BAND = '#FFD24D', TAG = '#E3A02A', EYE = '#120E10';
  const happy = o.eyes == 'happy' || o.eyes == 'wink', low = o.eyes == 'half' || o.eyes == 'sleep', worn = o.phones || o.phone || o.headset;
  const st = o.stance || (o.legs && o.legs != 'sit' ? 'stand' : 'sit'), [lx, ly] = o.look || [0, 0];
  // Where the chest, the hips and the head are, and how far the head nods.
  const [Cst, Hp, hd, nod] = { stand: [[0, -.3, .14], [0, -.3, -.54], [0, .6, .3], 0], sit: [[0, -.2, .1], [0, -.62, -.36], [0, .62, .26], 0],
    bow: [[0, -.6, .2], [0, -.24, -.5], [0, .52, .36], -.2], lie: [[0, -.6, .12], [0, -.64, -.56], o.eyes == 'sleep' ? [0, .24, .46] : [0, .4, .42], o.eyes == 'sleep' ? .32 : .12] }[st];
  const Hc = vadd(Cst, hd), yaw = worn ? 0 : (o.hy ?? -.32) + lx * 2.2, pitch = nod + (o.hp || 0) - ly * 2, en = o.ears || (o.eyes == 'wide' ? 'perk' : 'down'),
    roll = o.tilt ?? (en == 'tilt' ? .2 : 0);
  const H = v => vadd(Hc, vrot(v, yaw, pitch, roll));                                  // a point of the head
  const on = (v, r, col, q = {}) => SE(H(v), r, col, { ...q, ry: -(yaw + (q.ry || 0)), rx: pitch + (q.rx || 0), rz: roll + (q.rz || 0) });   // a solid part on the head
  const arcOn = (v, ra, an, rb, col, q = {}) => SA(H(v), ra, an, rb, col, { ry: -(yaw + (q.ry || 0)), rx: pitch + (q.rx || 0), rz: roll + (q.rz || 0) });
  const open = o.mouth == 'yawn' ? 2 : o.mouth == 'oh' || (happy && !o.hold) ? 1 : 0, chinY = [-.275, -.335, -.4][open];

  // The body, skull first.
  const earTip = { down: [.5, -.4, .12], perk: [.66, -.3, .1], back: [.62, -.06, -.4] };
  const ears = [-1, 1].map(s => { const t = earTip[en == 'tilt' ? (s > 0 ? 'perk' : 'down') : en]; return [H([s * .38, .2, 0]), H([s * t[0], t[1], t[2]])]; });
  const neckA = vadd(Cst, [0, .22, .16]), neckB = H([0, -.24, -.16]);
  const body = [E(Hc, [.46, .42, .44], roll), C(H([0, -.1, .3]), H([0, -.13, .56]), .215, .16, .12), ...[-1, 1].map(s => E(H([s * .1, -.17, .585]), [.105, .1, .105], 0, .05)),
    E(H([0, chinY, .42 - open * .02]), [.13, .085, .15], 0, .07), ...ears.map(([a, b]) => ({ ...C(a, b, .12, .18, .05, [.5, 1.1]), col: EAR })),
    C(neckA, neckB, .3, .26, .18), C(Hp, Cst, .35, .39, .22), E(vadd(Cst, [0, -.03, .06]), [.38, .4, .38], 0, .2)];
  // Front legs: from the shoulder to a paw.
  const fz = Cst[2] + .2, PAW = { up: [[-.17, Cst[1] + .1, Cst[2] + .5], [.17, Cst[1] + .1, Cst[2] + .5]], wave: [0, [.32, Cst[1] + .26, Cst[2] + .44]], chin: [0, [.12, Cst[1] + .36, Cst[2] + .56]],
    phone: [0, [.4, Cst[1] + .6, Cst[2] + .5]], out: [[-.34, -.91, fz + .1], [.34, -.91, fz + .1]],
    // On its thread: one paw thrown out ahead for the next thread.
    reach: [0, [.66, Hc[1] + .34, Hc[2] + .22]] }[o.arms] || [0, 0];
  const STEP = { stepL: [[-.21, -.8, fz + .3], [.21, -.91, fz - .22]], stepR: [[-.21, -.91, fz - .22], [.21, -.8, fz + .3]], dangle: [[-.24, Cst[1] - .62, Cst[2] + .22], [.24, Cst[1] - .62, Cst[2] + .22]],
    // Off the ground on its thread, its legs go as if it ran: stretched out (padA), then gathered under it (padB).
    padA: [[-.23, Cst[1] - .42, Cst[2] + .64], [.23, Cst[1] - .5, Cst[2] + .52]], padB: [[-.23, Cst[1] - .6, Cst[2] + .02], [.23, Cst[1] - .56, Cst[2] + .14]] }[o.legs] || [0, 0];
  [-1, 1].forEach((s, i) => { const flat = st == 'bow' || st == 'lie', paw = flat ? [s * .23, -.92, Cst[2] + .62] : PAW[i] || STEP[i] || [s * .21, -.91, fz], up = paw[1] > -.7;
    body.push(C(vadd(Cst, [s * .21, -.12, .12]), vadd(paw, up ? [0, .02, -.1] : [0, .09, -.07]), .16, .1, .12), E(vadd(paw, up ? [0, -.05, .03] : [0, 0, 0]), up ? [.115, .13, .11] : [.125, .09, .17], 0, .08)); });
  // Hind legs: a thigh folded under it when it sits or lies, a straight leg when it stands.
  const HSTEP = { stepL: [[-.26, -.91, Hp[2] - .2], [.26, -.8, Hp[2] + .3]], stepR: [[-.26, -.8, Hp[2] + .3], [.26, -.91, Hp[2] - .2]], dangle: [[-.27, Hp[1] - .6, Hp[2]], [.27, Hp[1] - .6, Hp[2]]],
    padA: [[-.27, Hp[1] - .42, Hp[2] - .52], [.27, Hp[1] - .5, Hp[2] - .4]], padB: [[-.27, Hp[1] - .58, Hp[2] + .3], [.27, Hp[1] - .54, Hp[2] + .2]] }[o.legs] || [0, 0];
  [-1, 1].forEach((s, i) => {
    if (st == 'sit' || st == 'lie') { const paw = st == 'sit' ? [s * .37, -.92, Hp[2] + .52] : [s * .46, -.93, Hp[2] + .34];
      body.push(E(vadd(Hp, [s * .3, st == 'sit' ? -.06 : -.08, .12]), st == 'sit' ? [.18, .25, .3] : [.17, .2, .3], 0, .15), C(vadd(Hp, [s * .34, -.2, .32]), vadd(paw, [0, .07, -.08]), .12, .09, .1), E(paw, [.125, .09, .17], 0, .08));
    } else { const paw = HSTEP[i] || [s * .26, -.91, Hp[2] + .02]; body.push(C(vadd(Hp, [s * .23, -.1, -.02]), vadd(paw, [0, .09, -.08]), .2, .095, .14), E(paw, [.125, .09, .17], 0, .08)); } });
  const tn = o.tail || (happy ? 'wag' : low ? 'down' : 'up'), tb = vadd(Hp, [0, .14, -.34]), tt = vadd(tb, { up: [0, .46, -.16], wag: [.22, .42, -.12], down: [0, -.3, -.3] }[tn]);
  body.push({ ...C(tb, tt, .085, .045, .12), col: SADDLE }, E(tt, [.062, .066, .062], 0, .03));

  // Solid parts: eyes, nose, mouth, collar, and what it wears.
  const solids = [];
  for (const s of [-1, 1]) {
    const big = o.eyes == 'wide' ? 1.14 : 1, q = { ry: s * .3, rx: -.1 }, m = o.eyes == 'wink' ? (s > 0 ? 'happy' : 'open') : o.eyes;
    const seen = Math.cos((o.byaw || 0) + yaw + s * .46);          // an eye on the far side of the head is left out
    if (seen < (m == 'happy' || m == 'sleep' ? .55 : .3)) continue;
    if (m == 'happy') solids.push(arcOn([s * .18, .04, .388], .085, 1.02, .026, EYE, q));
    else if (m == 'sleep') solids.push(arcOn([s * .18, .11, .388], .085, .95, .024, EYE, { ...q, rz: Math.PI }));
    else solids.push(on([s * .18, .07, .376], [.086 * big, .102 * big * (m == 'half' ? .6 : 1), .04], EYE, { ...q, g: 1, f: 3 }));
  }
  solids.push(on([0, -.035, .7], [.09, .066, .058], NOSE, { g: .9 }), on([0, -.125, .722], [.012, .034, .012], LINE));
  if (open) solids.push(on([0, (-.19 + chinY) / 2 - .03, .5], [.125, .03 + open * .028, .15], GUM, { g: .2 }),
    ...(o.mouth ? [] : [on([0, chinY + .075, .58], [.078, .028, .13], TONGUE, { g: .5 }), on([0, chinY + .02, .7], [.066, .085, .03], TONGUE, { g: .5, rx: .5 })]));
  else solids.push(...[-1, 1].map(s => arcOn([s * .052, -.158, .712], .052, 1.15, .014, LINE, { rz: Math.PI })));
  const nd = [neckB[0] - neckA[0], neckB[1] - neckA[1], neckB[2] - neckA[2]], nl = Math.hypot(...nd), nm = vmix(neckA, neckB, .5);
  solids.push({ t: 2, c: vmix(neckA, neckB, .42), b: [.435, .04, 1, 0], col: BAND, rz: 0, rx: Math.acos(nd[1] / nl), ry: Math.atan2(-nd[0], nd[2]), g: .4, f: 0 },
    SE(vadd(nm, [0, -.16, .44]), [.05, .058, .022], TAG, { g: .8 }));
  // Whisker dots, and two toe lines on each front paw that is on the ground.
  for (const s of [-1, 1]) solids.push(on([s * .085, -.15, .69], [.011, .011, .011], LINE), on([s * .125, -.178, .655], [.011, .011, .011], LINE));
  body.forEach(b => { if (!b.cone && b.r[0] == .125 && b.c[2] > Cst[2]) for (const s of [-1, 1]) solids.push(SE(vadd(b.c, [s * .042, -.02, .155]), [.008, .032, .03], LINE)); });
  solids.push(...wear(o, { y: Hc[1], r: .46, z: Hc[2], ear: vadd(Hc, [.46, .22, .26]), lip: vadd(Hc, [.3, -.2, .56]), mic: vadd(Hc, [.22, -.24, .66]), shade: EAR }));

  // Dyed into the white fur: a tan mask each side of a white blaze, pale brows, a saddle. (The ears and the tail have their own colour.)
  const patches = [...[-1, 1].map(s => P(H([s * .3, .12, .1]), [.24, .34, .42], TAN, .3, 1)), ...[-1, 1].map(s => P(H([s * .2, .255, .32]), [.07, .05, .12], BROW, .5, 1)),
    P(vadd(vmix(Hp, Cst, .45), [0, .16, -.04]), [.5, .3, .6], SADDLE, .3, 1)];
  return { body, solids, patches, A: FUR, C: SHADE, gloss: .1, edge: .5, fur: 1, shadow: true };
}

// w x h: the still in pixels (3x). Every pose of the notch's states uses the same camera and the same turn, and stays
// inside the idle pose's outline box (the rule in wisp.js): so its ears stay down there.
const pipPose = (o, yaw = PIP.yaw) => ({ ...pip({ ...o, byaw: yaw }), zm: PIP.zm, cy: PIP.cy, T: { yaw } });
const PIP = { w: 372, h: 360, zm: .75, cy: uvY(-.07), yaw: .42, poses: {
  idle: {}, idleAlt: { look: [.06, .02] },
  sleeping: { eyes: 'sleep', hp: .16, hy: -.25 },
  music: { eyes: 'happy', phones: true },
  thinking: { look: [.05, .04], tilt: .16 },
  approval: { eyes: 'wide', ears: 'down', arms: 'up' },
  finished: { eyes: 'happy' },
  shelf: { eyes: 'happy', hold: true, shift: 4 },
  meeting: { look: [.05, .03], shift: -4 },
  call: { mouth: 'oh', phone: true },
  inMeeting: { headset: true } },
  // Out on the desktop (see DeskCharacter.swift): [pose, how far it is turned]. These only have to fit the picture.
  desk: { walkA: [{ legs: 'stepL', ears: 'back', eyes: 'happy' }, .95], walkB: [{ legs: 'stepR', ears: 'back', eyes: 'happy' }, .95],
    drag: [{ eyes: 'wide', mouth: 'oh', legs: 'dangle' }, .3], perk: [{ eyes: 'wide' }], boop: [{ eyes: 'happy' }], sit: [{}],
    lookLeft: [{ hy: -.95 }], lookRight: [{ hy: .12 }], fall: [{ eyes: 'wide', mouth: 'oh', legs: 'dangle', ears: 'back' }, .3],
    land: [{ stance: 'bow', eyes: 'sleep', hp: .2 }, .7], yawn: [{ eyes: 'sleep', mouth: 'yawn' }], slump: [{ stance: 'lie', eyes: 'half' }, .7],
    hello: [{ eyes: 'happy', arms: 'wave' }], sleep: [{ stance: 'lie', eyes: 'sleep' }, .7], carry: [{ legs: 'stepL', ears: 'back', eyes: 'happy', hold: true }, .95],
    // On its thread (it hangs by the scruff of its neck): a paw up and ears pricked for a new thread; its legs going
    // as if it ran, ears and tail flying (two steps); looking down as it lets itself down.
    reach: [{ eyes: 'wide', mouth: 'oh', arms: 'reach', legs: 'dangle', ears: 'perk' }, .3],
    swing: [{ eyes: 'happy', legs: 'padA', ears: 'back', tail: 'wag' }, .95], swingB: [{ eyes: 'happy', legs: 'padB', ears: 'back', tail: 'up' }, .95],
    lower: [{ legs: 'dangle', hp: .22, tail: 'down' }, .3] } };
for (const [s, o] of Object.entries(PIP.poses)) JOBS.push([`pip/${s}`, { ...pipPose(o), ox: (o.shift || 0) * 2 * PIP.zm / (PIP.h / 3) }, PIP.w, PIP.h]);
for (const [s, [o, yaw]] of Object.entries(PIP.desk)) JOBS.push([`pip/desk-${s}`, pipPose(o, yaw), PIP.w, PIP.h]);
// Touch Bar stills: the head, seen a little from the side as on the big stills.
for (const s of ['idle', 'thinking', 'approval', 'finished', 'sleeping'])
  JOBS.push([`pip/tb-${s}`, { ...pipPose(PIP.poses[s]), zm: .44, cy: uvY(.38), ox: -.2 }, 180, 180]);
JOBS.push(['pip/_ball', { body: [E([0, 0, 0], [.6, .6, .6])], patches: [], solids: [], A: '#FFF6EA', C: '#C6A084', gloss: .1, edge: .5, fur: 1, zm: .48, cy: uvY(0) }, 120, 120]);
