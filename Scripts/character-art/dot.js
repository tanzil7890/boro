// Dot, one of Boro's built-in characters: the bot of the Bots window (a dome with an antenna and a light at its tip,
// big eyes, two paws), on two feet. The light says what Claude is doing, as a bot's light does in the chat: yellow
// at rest, blue while Claude works, orange when Claude needs you, green when the work is done. Drawn by
// figure-shader.js from the parts of figure-parts.js. Units as in wisp.js; the ground is at y = -1.
// Pose words: eyes (wide, half, happy, sleep, wink), look, mouth (smile, oh, yawn), arms (down, up, wave, chin, carry,
// phone, out, type, grip, hold), legs (stand, stepL, stepR, sit, dangle, trail, tuck), accent (the colour of its light),
// droop (its antenna hangs), short (a short antenna), phones, phone, headset.
function dot(o = {}) {
  const F = face([0, .12, 0], [.74, .78, .68], [[[0, -.46, 0], [.84, .62, .74]]], .012);
  const ARMS = { down: [[-.86, -.42, .14, .9], [.86, -.42, .14, -.9]], up: [[-.84, .1, .1, 2.3], [.84, .1, .1, -2.3]],
    wave: [[-.86, -.42, .14, .9], [.84, .14, .1, -2.4]], chin: [[-.86, -.42, .14, .9], [.36, -.28, .62, -1.1]],
    carry: [[-.5, .74, .04, 2.95], [.5, .74, .04, -2.95]], phone: [[-.86, -.42, .14, .9], [.8, -.02, .3, -.25]],
    out: [[-.94, -.18, .1, 1.6], [.94, -.18, .1, -1.6]], type: [[-.4, -.36, .7, -.9, .17], [.4, -.36, .7, .9, .17]],
    grip: [[-.72, .3, .08, -.22, .48], [.96, -.1, .14, -1.75, .22]], hold: [[-.72, .3, .08, -.22, .48], [.86, -.42, .14, -.9]] };
  const LEGS = { stand: [[-.36, -.98, .14, 0], [.36, -.98, .14, 0]], stepL: [[-.38, -.86, .32, .3], [.36, -.98, .0, 0]],
    stepR: [[-.36, -.98, .0, 0], [.38, -.86, .32, -.3]], sit: [[-.32, -1.0, .44, 0], [.32, -1.0, .44, 0]],
    dangle: [[-.34, -1.06, .1, .4], [.34, -1.06, .1, -.4]], trail: [[-.54, -1.0, .08, .75], [.02, -1.08, .08, .6]],
    tuck: [[-.28, -1.0, .5, .1], [.34, -.94, .56, -.25]] };
  // The antenna leans the way of its light; asleep (or droop) it hangs; for the Touch Bar it is short.
  const droop = o.droop ?? o.eyes == 'sleep', tip = o.short ? [-.2, 1.08, .02] : droop ? [-.5, .98, .02] : [-.34, 1.24, .02], mid = o.short ? [-.08, .98, .02] : droop ? [-.24, 1.08, .02] : [-.13, 1.11, .02];
  const body = [E(F.c, F.R), E([0, -.46, 0], [.84, .62, .74], 0, .35),
    ...(ARMS[o.arms] || ARMS.down).map(a => E([a[0], a[1], a[2]], [.125, a[4] || .19, .125], a[3], .1)),
    ...(LEGS[o.legs] || LEGS.stand).map(l => E([l[0], l[1], l[2]], [.2, .115, .26], l[3], .07)),
    C([0, .84, .02], mid, .055, .042, .06), C(mid, tip, .042, .036, .03)];
  const solids = [...eyes(F, o, { sep: .27, y: .1, ew: .135, eh: .175 }), ...mouth(F, o, -.2, .06, 'smile'),
    SE(tip, [.105, .105, .105], o.accent || '#FFD666', { f: 2 }),
    ...wear(o, { y: .1, r: .74, ear: [.72, .36, .42], lip: [.48, -.28, .5], mic: [.3, -.34, .64], shade: '#5632C9' })];
  // A paler front, like the plate of a small machine.
  const patches = [P([0, -.5, .62], [.46, .36, .3], '#D9CCFF', .5, .7)];
  return { body, solids, patches, A: '#9A7BFF', C: '#4E2BC4', gloss: .6, edge: .2 };
}

// Hanging by its left arm: the hand at the end of that arm (the arm of ARMS.grip).
const DOT_HAND = [-.615, .77];
// w x h: the still in pixels (3x). Every pose uses the same camera. The rule of the notch's states holds: they stay
// inside the idle pose's outline box (make.py checks it), which its antenna makes tall.
const DOT = { w: 372, h: 360, zm: .95, cy: uvY(.07), tb: { zm: .66, cy: uvY(.2) }, poses: {
  idle: {}, idleAlt: { look: [.055, .045] },
  sleeping: { eyes: 'sleep', accent: '#C9B8FF' },
  music: { eyes: 'happy', phones: true },
  // While Claude works it types, and its light is blue.
  thinking: { look: [0, -.05], arms: 'type', accent: BLUE },
  approval: { eyes: 'wide', mouth: 'oh', arms: 'up', accent: ORANGE },
  finished: { eyes: 'happy', arms: 'up', accent: GREEN },
  // The file lands on the left of the box, the watch is drawn top right: lean away from each a little.
  shelf: { eyes: 'happy', shift: 5 },
  meeting: { look: [.055, .035], shift: -4 },
  call: { look: [.04, .03], mouth: 'oh', arms: 'phone', phone: true },
  inMeeting: { arms: 'wave', headset: true } },
  // Out on the desktop (see DeskCharacter.swift). These only have to fit the picture.
  desk: { walkA: { legs: 'stepL' }, walkB: { legs: 'stepR' }, drag: { eyes: 'wide', mouth: 'oh', legs: 'dangle' }, perk: { eyes: 'wide' }, boop: { eyes: 'happy' },
    sit: { legs: 'sit' }, lookLeft: { look: [-.09, .01] }, lookRight: { look: [.09, .01] }, fall: { eyes: 'wide', mouth: 'oh', arms: 'up', legs: 'dangle' },
    land: { eyes: 'sleep', arms: 'out' }, yawn: { eyes: 'sleep', mouth: 'yawn', arms: 'up' }, slump: { eyes: 'half', look: [0, -.07], droop: true },
    hello: { eyes: 'happy', arms: 'wave' }, carry: { eyes: 'happy', arms: 'carry' },
    // On its thread it holds it with one long arm, always the same one: thrown up for a new thread (reach), then
    // the whole figure is turned about that hand and hangs under it. Drawn on a larger picture (wide), at the same
    // size, as Wisp's are; where the thread ends in each is in the manifest ("grips").
    reach: { eyes: 'wide', mouth: 'oh', look: [.07, .05], arms: 'grip', legs: 'tuck', wide: 1 },
    swing: { look: [.07, .01], arms: 'grip', legs: 'trail', T: { g: -.42, pivot: DOT_HAND }, wide: 1 },
    lower: { look: [.02, -.06], arms: 'hold', legs: 'dangle', T: { g: -.25, pivot: DOT_HAND }, wide: 1 } } };
for (const [s, o] of Object.entries(DOT.poses)) JOBS.push([`dot/${s}`, { ...dot(o), zm: DOT.zm, cy: DOT.cy, ox: (o.shift || 0) * 2 * DOT.zm / (DOT.h / 3) }, DOT.w, DOT.h]);
for (const [s, o] of Object.entries(DOT.desk)) { const k = o.wide ? WIDE : 1; JOBS.push([`dot/desk-${s}`, { ...dot(o), zm: DOT.zm * k, cy: DOT.cy, T: o.T }, DOT.w * k, DOT.h * k]); }
// Touch Bar stills: the face, with a short antenna so that its light is in the picture.
for (const s of ['idle', 'thinking', 'approval', 'finished', 'sleeping']) JOBS.push([`dot/tb-${s}`, { ...dot({ ...DOT.poses[s], arms: 0, short: true }), ...DOT.tb }, 180, 180]);
JOBS.push(['dot/_ball', { body: [E([0, 0, 0], [.6, .6, .6])], patches: [], solids: [], A: '#9A7BFF', C: '#4E2BC4', gloss: .6, edge: .2, zm: .48, cy: uvY(0) }, 120, 120]);
