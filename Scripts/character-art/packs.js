// The poses of Bud and Bloom, two of Boro's three built-in characters (Wisp, a small figure with
// arms, is drawn by wisp.js). Every pose of a pack uses the same camera, so the body keeps its
// size and its place from state to state.
//
// Per pose: look (where the eyes point), es (eye size), DONE (1 happy eyes, 2 sleeping eyes),
// bd (small balls: [x, y, z, radius]), shift (points to the right in the 124 pt box) and the
// shape controls described in shader.js.
//
// Rule: every pose stays inside the idle pose's outline box (make.py checks it, 5 pt leeway).
// On Home the idle pose is scaled to fill the character's column, so anything that sticks out
// of that box is cut off by the edge of the boro or lands on the cards.
// Where a point at height y (on the centre line) lands on the picture, in the shader's units.
const uvY = y => { const py = y - .95, pz = -6; return 4.15 * (py * .9872 + pz * -.1596) / (py * -.1596 + pz * -.9872); };
function bud(o = {}) {
  const sq = o.sq || 1;
  return { K: BUD, A: '#FFC62E', C: '#EE8A00', es: [.115, .165], ...o, eye: [0, -1 + .8 / sq + .04 + (o.dy || 0), .27, 0] };
}
function bloom(o = {}) {
  return { K: BLOOM, A: '#8E6CFF', B: '#DCD2FF', C: '#4B22C8', es: [.112, .16], ...o, eye: [0, .02, o.gap || .27, 0] };
}
const B1 = [.5, .72, .2, .25];   // Bud's small copy: top right, inside the ball's own width
const PACKS = {
  // w x h: the still in pixels (3x).
  bud: { w: 372, h: 335, zm: .775, cy: .05, tb: { zm: .47 }, make: bud, poses: {
    idle: { bd: [B1] }, idleAlt: { bd: [B1], look: [.055, .05] },
    sleeping: { sq: 1.06, DONE: 2 },
    music: { bd: [[-.5, .72, .2, .25]], DONE: 1 },
    thinking: { bd: [[.5, .7, .2, .24], [-.52, .68, .2, .22]], look: [.05, -.03] },
    approval: { bd: [[.25, .74, .22, .26]], BC: 1, look: [.03, .055], es: [.128, .185] },
    finished: { DONE: 1, sq: 1.05 },
    shelf: { DONE: 1, sq: .9, shift: 6.5 },
    meeting: { look: [.06, .06] },
    // On a call and in a meeting: props.js puts a handset at its side, and a headset on it.
    call: { bd: [[-.5, .72, .2, .25]], look: [.045, .035] },
    inMeeting: {} },
    // Out on the desktop (see DeskCharacter.swift): it bounces along, so two looks are enough for a step.
    desk: { walkA: { bd: [B1], look: [.05, 0] }, walkB: { bd: [B1], DONE: 1 }, drag: { bd: [B1], es: [.128, .185], look: [0, .04] }, perk: { bd: [B1], es: [.128, .185] },
      boop: { bd: [B1], DONE: 1 }, lookLeft: { bd: [B1], look: [-.06, .01] }, lookRight: { bd: [B1], look: [.06, .01] }, fall: { es: [.128, .185], look: [0, -.03] },
      land: { DONE: 2, sq: 1.12 }, slump: { es: [.115, .1], look: [0, -.05] }, hello: { bd: [[.5, .78, .2, .27]], DONE: 1 } } },
  bloom: { w: 372, h: 335, zm: .8, cy: .11, tb: { zm: .5 }, make: bloom, poses: {
    idle: {}, idleAlt: { rot: .14, look: [.055, .03] },
    sleeping: { rot: -.1, DONE: 2 },
    music: { rot: .3, DONE: 1 },
    thinking: { prog: .5, rot: .3, look: [.04, -.03] },
    approval: { pop: .4, BC: 1, es: [.126, .18], look: [.02, .03] },
    finished: { DONE: 1 },
    shelf: { DONE: 1, gap: .23, shift: 3.5 },
    meeting: { look: [.06, .055] },
    call: { look: [.045, .035] },
    inMeeting: {} },
    // Out on the desktop: it tumbles like a wheel, so the two steps are two turns of its bumps.
    desk: { walkA: { rot: .39, look: [.05, 0] }, walkB: { rot: .785, look: [.05, 0] }, drag: { es: [.126, .18], look: [0, .04] }, perk: { es: [.126, .18] },
      boop: { DONE: 1, rot: .14 }, lookLeft: { look: [-.06, .01] }, lookRight: { look: [.06, .01] }, fall: { es: [.126, .18], rot: .5 },
      land: { DONE: 2 }, slump: { es: [.112, .1], look: [0, -.05], rot: -.1 }, hello: { DONE: 1, rot: .3 } } } };
const TB = ['idle', 'thinking', 'approval', 'finished', 'sleeping'];
// Everything to render: [file, pose, width, height].
const JOBS = [];
for (const [id, p] of Object.entries(PACKS)) {
  for (const [s, o] of Object.entries(p.poses))
    JOBS.push([`${id}/${s}`, { ...p.make(o), zm: p.zm, cy: p.cy, ox: (o.shift || 0) * 2 * p.zm / (p.h / 3) }, p.w, p.h]);
  for (const [s, o] of Object.entries(p.desk)) JOBS.push([`${id}/desk-${s}`, { ...p.make(o), zm: p.zm, cy: p.cy }, p.w, p.h]);
  // Touch Bar stills: a close-up of the face. The manifest's "face" says where the eyes are,
  // for the round clone faces in the closed pill.
  for (const s of TB) {
    const o = p.make(p.poses[s]);
    JOBS.push([`${id}/tb-${s}`, { ...o, zm: p.tb.zm, cy: uvY(o.eye[1]) - .1 }, 180, 180]);
  }
  // One ball of the body's material, for the puff when a movie starts (make.py builds movie.png from it).
  JOBS.push([`${id}/_ball`, { ...p.make({}), K: BALL, zm: .48, cy: uvY(0), bd: [], es: [.0001, .0001], DONE: 0 }, 120, 120]);
}
