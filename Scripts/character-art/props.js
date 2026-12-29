// What Bud and Bloom hold and wear on a call and in a meeting: a telephone handset and a headset.
// The two are one shape each, drawn by shader.js, which has no parts to put on them. So the
// props are drawn here on their own, with figure-shader.js (same camera, same light), and make.py
// lays each "<id>/+<still>" over "<id>/<still>". The body is given too, so it hides what is
// behind it, but it is not drawn (hold).
//
// Keep in step with shader.js (the shapes) and packs.js (the cameras, and where the poses put
// Bud's small ball).
const BODY = {
  // Bud: a ball that stands on y = -1, and its small ball top left.
  bud: [E([0, -.2, 0], [.8, .8, .78]), E([-.5, .72, .2], [.25, .25, .25], 0, .3)],
  // Bloom: a ball with four bumps.
  bloom: [E([0, 0, 0], [.72, .72, .68]), ...[0, 1, 2, 3].map(i => E([Math.cos(.7854 + 1.5708 * i) * .52, Math.sin(.7854 + 1.5708 * i) * .52, 0], [.52, .52, .52], 0, .2))] };
const CAMERA = { bud: { w: 372, h: 335, zm: .775, cy: .05 }, bloom: { w: 372, h: 335, zm: .8, cy: .11 } };
const PROPS = {
  // The cups are thin and sit in the body's side: the idle outline (see packs.js) has no room beside it.
  // Bloom's band goes over the dip between its two upper bumps, and its boom starts in front of the lower right one.
  bud: { call: handset([.72, .12, .52], [.50, -.50, .62]), inMeeting: headset(-.2, .815, [.30, -.56, .78], { cup: .075, band: [-.2, .845] }) },
  bloom: { call: handset([.76, .34, .62], [.53, -.30, .70]), inMeeting: headset(0, .88, [.27, -.40, .86], { cup: .11, band: [.03, .86], z0: .5 }) } };
for (const [id, props] of Object.entries(PROPS)) {
  const c = CAMERA[id];
  for (const [s, solids] of Object.entries(props)) {
    const o = { body: s == 'inMeeting' && id == 'bud' ? BODY.bud.slice(0, 1) : BODY[id], patches: [], solids, A: '#000000', C: '#000000', hold: true };
    JOBS.push([`${id}/+${s}`, { ...o, zm: c.zm, cy: c.cy }, c.w, c.h]);
  }
}
