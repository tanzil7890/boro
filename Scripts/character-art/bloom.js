// Bloom, one of Boro's built-in characters: four soft bumps around one face, violet, with two arms that come out of
// the dips at its sides, two feet, and a mouth. Its bumps fill with colour while Claude works, and one swells up in
// orange when Claude needs you. Out on the desktop it gets along in cartwheels. Drawn by figure-shader.js from the
// parts of figure-parts.js. Units as in wisp.js; the ground is at y = -1.
// Pose words: eyes (wide, half, happy, sleep, wink), look, mouth (smile, oh, yawn), arms (down, up, wave, chin, carry,
// phone, out, grip, hold), legs (stand, stepL, stepR, sit, dangle, trail, tuck, kick), pale (how many of its bumps are
// still pale), pop (how far one bump swells, in orange), rot (its bumps turned), phones, phone, headset.
function bloom(o = {}) {
  const VIOLET = '#8E6CFF', PALE2 = '#E2D9FF', ORANGE3 = '#FF8A1F', cy = -.08, rot = o.rot || 0, pop = o.pop || 0, pale = o.pale || 0;
  // The bumps: top right first, then top left, bottom left, bottom right. They fill with colour in the order top
  // right, bottom right, bottom left, top left (as in the app), so the pale ones are the last of that order.
  const bumps = [0, 1, 2, 3].map(i => { const a = .7854 + 1.5708 * i + rot, e = i == 0 ? pop : 0;
    return { c: [Math.cos(a) * (.52 + e * .2), cy + Math.sin(a) * (.52 + e * .2), 0], r: [.52 + e * .08, .52 + e * .08, .52 + e * .06] }; });
  const stillPale = [1, 2, 3, 0].slice(0, pale);
  const F = face([0, cy, 0], [.72, .72, .68], bumps.map(b => [b.c, b.r]), .012);
  // Its arms come out of the dips at its sides; one long arm for its thread (grip, hold).
  const ARMS = { down: [[-.86, cy - .06, .14, 1.0], [.86, cy - .06, .14, -1.0]], up: [[-.94, cy + .16, .14, .55], [.94, cy + .16, .14, -.55]],
    wave: [[-.86, cy - .06, .14, 1.0], [.95, cy + .18, .14, -.5]], chin: [[-.86, cy - .06, .14, 1.0], [.34, cy - .16, .7, -1.1]],
    carry: [[-.95, cy + .3, .1, .3, .3], [.95, cy + .3, .1, -.3, .3]], phone: [[-.86, cy - .06, .14, 1.0], [.84, cy + .16, .36, -.25]],
    out: [[-.98, cy + .0, .12, 1.6], [.98, cy + .0, .12, -1.6]],
    grip: [[-.93, cy + .45, .1, .27, .47], [.98, cy - .02, .14, -1.75, .22]], hold: [[-.93, cy + .45, .1, .27, .47], [.86, cy - .06, .14, -1.0]] };
  const LEGS = { stand: [[-.34, -1.0, .12, 0], [.34, -1.0, .12, 0]], stepL: [[-.36, -.88, .32, .3], [.34, -1.0, -.02, 0]],
    stepR: [[-.34, -1.0, -.02, 0], [.36, -.88, .32, -.3]], sit: [[-.3, -1.0, .46, 0], [.3, -1.0, .46, 0]],
    dangle: [[-.32, -1.07, .1, .4], [.32, -1.07, .1, -.4]], trail: [[-.52, -1.0, .08, .75], [.02, -1.08, .08, .6]],
    tuck: [[-.26, -1.0, .5, .1], [.34, -.94, .56, -.25]], kick: [[-.5, -.96, .1, .9], [.5, -.96, .1, -.9]] };
  const body = [E(F.c, F.R), ...bumps.map(b => E(b.c, b.r, 0, .2)),
    ...(ARMS[o.arms] || ARMS.down).map(a => E([a[0], a[1], a[2]], [.115, a[4] || .2, .115], a[3], .1)),
    ...(LEGS[o.legs] || LEGS.stand).map(l => E([l[0], l[1], l[2]], [.2, .115, .26], l[3], .07))];
  const solids = [...eyes(F, o, { sep: .27, y: cy + .08, ew: .102, eh: .148 }), ...mouth(F, o, cy - .15, .06, 'smile'),
    ...wear(o, { y: cy + .04, r: .78, band: [cy + .0, .93, 1.22], cup: [.8, cy + .0], ear: [.78, cy + .32, .42], lip: [.5, cy - .26, .52], mic: [.3, cy - .3, .66], shade: '#E2D9FF' })];
  // A bump dyed all over: the dye sits a little out from its middle and reaches past it, so the whole bump takes
  // it and it fades towards the face.
  const dyed = (i, col) => { const b = bumps[i], a = .7854 + 1.5708 * i + rot; return P([b.c[0] + Math.cos(a) * .16, b.c[1] + Math.sin(a) * .16, 0], b.r.map(v => v * 1.3), col, .25, 1); };
  const patches = [...stillPale.map(i => dyed(i, PALE2)), ...(pop ? [dyed(0, ORANGE3)] : []),
    ...[-1, 1].map(s => P([s * .47, cy - .1, F.z(s * .47, cy - .1)], [.13, .085, .3], '#FF9FCB', .8, .5))];
  return { body, solids, patches, A: VIOLET, C: '#4B22C8', gloss: .6, edge: .2 };
}

// Hanging by its left arm: the hand at the end of that arm (the arm of ARMS.grip).
const BLOOM_HAND = [-1.055, .82];
// w x h: the still in pixels (3x). Every pose uses the same camera. The rule of the notch's states holds: they stay
// inside the idle pose's outline box (make.py checks it).
const BLOOM = { w: 372, h: 360, zm: .82, cy: uvY(-.14), tb: { zm: .64, cy: uvY(-.04) }, poses: {
  idle: {}, idleAlt: { look: [.055, .03] },
  sleeping: { eyes: 'sleep' },
  music: { eyes: 'happy', phones: true },
  // While Claude works two of its bumps are filled and two are still pale.
  thinking: { look: [.045, .05], arms: 'chin', pale: 2 },
  approval: { eyes: 'wide', mouth: 'oh', arms: 'up', pop: .4 },
  finished: { eyes: 'happy', arms: 'up' },
  // The file lands on the left of the box, the watch is drawn top right: lean away from each a little.
  shelf: { eyes: 'happy', shift: 4 },
  meeting: { look: [.055, .035], shift: -4 },
  call: { look: [.04, .03], mouth: 'oh', arms: 'phone', phone: true },
  inMeeting: { arms: 'wave', headset: true } },
  // Out on the desktop (see DeskCharacter.swift): it gets along in cartwheels (the app turns the picture), arms and
  // legs flung out; so its two steps are one pose with two looks. These only have to fit the picture.
  desk: { walkA: { eyes: 'happy', arms: 'out', legs: 'kick' }, walkB: { look: [.05, 0], arms: 'out', legs: 'kick' }, drag: { eyes: 'wide', mouth: 'oh', legs: 'dangle' },
    perk: { eyes: 'wide' }, boop: { eyes: 'happy' }, sit: { legs: 'sit' }, lookLeft: { look: [-.07, .01] }, lookRight: { look: [.07, .01] },
    fall: { eyes: 'wide', mouth: 'oh', arms: 'up', legs: 'dangle' }, land: { eyes: 'sleep', arms: 'out' }, yawn: { eyes: 'sleep', mouth: 'yawn', arms: 'up' },
    slump: { eyes: 'half', look: [0, -.06] }, hello: { eyes: 'happy', arms: 'wave' }, carry: { eyes: 'happy', arms: 'carry' },
    // On its thread it holds it with one long arm, always the same one: thrown up for a new thread (reach), then
    // the whole figure is turned about that hand and hangs under it. Drawn on a larger picture (wide), at the same
    // size, as Wisp's are; where the thread ends in each is in the manifest ("grips").
    reach: { eyes: 'wide', mouth: 'oh', look: [.07, .05], arms: 'grip', legs: 'tuck', wide: 1 },
    swing: { look: [.07, .01], arms: 'grip', legs: 'trail', T: { g: -.42, pivot: BLOOM_HAND }, wide: 1 },
    lower: { look: [.02, -.06], arms: 'hold', legs: 'dangle', T: { g: -.25, pivot: BLOOM_HAND }, wide: 1 } } };
for (const [s, o] of Object.entries(BLOOM.poses)) JOBS.push([`bloom/${s}`, { ...bloom(o), zm: BLOOM.zm, cy: BLOOM.cy, ox: (o.shift || 0) * 2 * BLOOM.zm / (BLOOM.h / 3) }, BLOOM.w, BLOOM.h]);
for (const [s, o] of Object.entries(BLOOM.desk)) { const k = o.wide ? WIDE : 1; JOBS.push([`bloom/desk-${s}`, { ...bloom(o), zm: BLOOM.zm * k, cy: BLOOM.cy, T: o.T }, BLOOM.w * k, BLOOM.h * k]); }
for (const s of ['idle', 'thinking', 'approval', 'finished', 'sleeping']) JOBS.push([`bloom/tb-${s}`, { ...bloom({ ...BLOOM.poses[s], arms: 0 }), ...BLOOM.tb }, 180, 180]);
JOBS.push(['bloom/_ball', { body: [E([0, 0, 0], [.6, .6, .6])], patches: [], solids: [], A: '#8E6CFF', C: '#4B22C8', gloss: .6, edge: .2, zm: .48, cy: uvY(0) }, 120, 120]);
