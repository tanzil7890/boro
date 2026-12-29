// Tot, one of Boro's built-in characters: a mint gumdrop on two small feet, with two stubby arms. It walks, and it
// carries things. Drawn by figure-shader.js from the parts of figure-parts.js. Units as in wisp.js; the ground is at y = -1.
// Pose words: eyes (wide, half, happy, sleep, wink), look, mouth (smile, oh, yawn), arms (down, up, wave, chin, carry,
// phone, out), legs (stand, stepL, stepR, sit, dangle), phones, phone, headset.
function tot(o = {}) {
  const F = face([0, .05, 0], [.7, .7, .62], [[[0, -.42, 0], [.86, .56, .72]]], .03);
  const ARMS = { down: [[-.8, -.3, .12, 1.0], [.8, -.3, .12, -1.0]], up: [[-.78, .22, .1, 2.3], [.78, .22, .1, -2.3]],
    wave: [[-.8, -.3, .12, 1.0], [.78, .24, .1, -2.4]], chin: [[-.8, -.3, .12, 1.0], [.34, -.2, .62, -1.1]],
    carry: [[-.46, .68, .05, 2.95], [.46, .68, .05, -2.95]], phone: [[-.8, -.3, .12, 1.0], [.74, .06, .3, -.25]],
    out: [[-.9, -.08, .1, 1.6], [.9, -.08, .1, -1.6]],
    // On its thread (a fifth number is how long the arm is): one long arm up to the thread, the other out ahead of
    // it (grip) or at its side (hold).
    grip: [[-.71, .33, .1, -.25, .45], [.92, -.02, .14, -1.75, .22]], hold: [[-.71, .33, .1, -.25, .45], [.8, -.3, .12, -1.0]] };
  const LEGS = { stand: [[-.36, -.9, .16, 0], [.36, -.9, .16, 0]], stepL: [[-.38, -.78, .34, .3], [.36, -.9, .02, 0]],
    stepR: [[-.36, -.9, .02, 0], [.38, -.78, .34, -.3]], sit: [[-.3, -1.06, .46, 0], [.3, -1.06, .46, 0]],
    dangle: [[-.32, -1.03, .1, .4], [.32, -1.03, .1, -.4]],
    // Swept back behind it as it swings, and drawn up in front as it goes for the next thread.
    trail: [[-.52, -.95, .08, .75], [.04, -1.04, .08, .6]], tuck: [[-.26, -.96, .5, .1], [.34, -.88, .56, -.25]] };
  const body = [E(F.c, F.R), E([0, -.42, 0], [.86, .56, .72], 0, .35),
    ...(ARMS[o.arms] || ARMS.down).map(a => E([a[0], a[1], a[2]], [.115, a[4] || .2, .115], a[3], .1)),
    ...(LEGS[o.legs] || LEGS.stand).map(l => E([l[0], l[1], l[2]], [.2, .12, .27], l[3], .07))];
  const solids = [...eyes(F, o, { sep: .26, y: .1, ew: .085, eh: .125 }), ...mouth(F, o, -.13, .075, 'smile'),
    ...wear(o, { y: .05, r: .7, ear: [.68, .32, .45], lip: [.46, -.26, .45], mic: [.3, -.28, .62], shade: '#2F9C8A' })];
  return { body, solids, patches: [], A: '#8EE6B8', C: '#2F9C8A', gloss: .6, edge: .2 };
}

// Hanging by its left arm: the hand at the end of that arm (the arm of ARMS.grip).
const TOT_HAND = [-.6, .76];
// w x h: the still in pixels (3x). Every pose uses the same camera. The rule in wisp.js holds for the notch's states:
// they stay inside the idle pose's outline box.
const TOT = { w: 372, h: 360, zm: .78, cy: uvY(-.1), tb: { zm: .56, cy: uvY(.06) }, poses: {
  idle: {}, idleAlt: { look: [.055, .045] },
  sleeping: { eyes: 'sleep' },
  music: { eyes: 'happy', phones: true },
  thinking: { look: [.045, .05], arms: 'chin' },
  approval: { eyes: 'wide', mouth: 'oh', arms: 'up' },
  finished: { eyes: 'happy', arms: 'up' },
  // The file lands on the left of the box, the watch is drawn top right: lean away from each a little.
  shelf: { eyes: 'happy', shift: 5 },
  meeting: { look: [.055, .035], shift: -4 },
  call: { look: [.04, .03], mouth: 'oh', arms: 'phone', phone: true },
  inMeeting: { arms: 'wave', headset: true } },
  // Out on the desktop (see DeskCharacter.swift). These only have to fit the picture.
  desk: { walkA: { legs: 'stepL' }, walkB: { legs: 'stepR' }, drag: { eyes: 'wide', mouth: 'oh', legs: 'dangle' }, perk: { eyes: 'wide' }, boop: { eyes: 'happy' },
    sit: { legs: 'sit' }, lookLeft: { look: [-.09, .01] }, lookRight: { look: [.09, .01] }, fall: { eyes: 'wide', mouth: 'oh', arms: 'up', legs: 'dangle' },
    land: { eyes: 'sleep', arms: 'out' }, yawn: { eyes: 'sleep', mouth: 'yawn', arms: 'up' }, slump: { eyes: 'half', look: [0, -.07] },
    hello: { eyes: 'happy', arms: 'wave' }, carry: { eyes: 'happy', arms: 'carry' },
    // On its thread: it throws an arm out for the next thread, swings by one arm, and lets itself down by both.
    // On its thread it holds it with one long arm, always the same one: thrown up for a new thread (reach), then
    // the whole figure is turned about that hand and hangs under it. Drawn on a larger picture (wide), at the same
    // size, as Wisp's are; where the thread ends in each is in the manifest ("grips").
    reach: { eyes: 'wide', mouth: 'oh', look: [.08, .06], arms: 'grip', legs: 'tuck', wide: 1 },
    swing: { look: [.08, .01], arms: 'grip', legs: 'trail', T: { g: -.42, pivot: TOT_HAND }, wide: 1 },
    lower: { look: [.02, -.08], arms: 'hold', legs: 'dangle', T: { g: -.25, pivot: TOT_HAND }, wide: 1 } } };
for (const [s, o] of Object.entries(TOT.poses)) JOBS.push([`tot/${s}`, { ...tot(o), zm: TOT.zm, cy: TOT.cy, ox: (o.shift || 0) * 2 * TOT.zm / (TOT.h / 3) }, TOT.w, TOT.h]);
for (const [s, o] of Object.entries(TOT.desk)) { const k = o.wide ? WIDE : 1; JOBS.push([`tot/desk-${s}`, { ...tot(o), zm: TOT.zm * k, cy: TOT.cy, T: o.T }, TOT.w * k, TOT.h * k]); }
for (const s of ['idle', 'thinking', 'approval', 'finished', 'sleeping']) JOBS.push([`tot/tb-${s}`, { ...tot({ ...TOT.poses[s], arms: 0 }), ...TOT.tb }, 180, 180]);
JOBS.push(['tot/_ball', { body: [E([0, 0, 0], [.6, .6, .6])], patches: [], solids: [], A: '#8EE6B8', C: '#2F9C8A', gloss: .6, edge: .2, zm: .48, cy: uvY(0) }, 120, 120]);
