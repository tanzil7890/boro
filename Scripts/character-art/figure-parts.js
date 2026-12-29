// What Dot, Bloom, Tot, Pip and Kit are put together from, on top of the helpers of wisp.js (E, SE, SA, bow, handset,
// P): a face that knows where its front is, eyes, a mouth, and the things worn for a state.
const MOUTH = '#3A2030';
// A body part in a colour of its own; a body part with rings of darker fur around it ([how many to a unit of its
// length, where they start, how dark]).
const tint = (part, col) => ({ ...part, col });
const ring = (part, r) => ({ ...part, ring: r });
// The part of the body the face sits on: where its front is at (x, y), and how far it faces sideways there.
const face = (c, R, more = [], puff = 0) => ({ c, R,
  z(x, y) { return puff + Math.max(...[[c, R], ...more].map(([c, R]) => c[2] + R[2] * Math.sqrt(Math.max(.02, 1 - ((x - c[0]) / R[0]) ** 2 - ((y - c[1]) / R[1]) ** 2)))); },
  yaw(x, y) { return Math.atan2((x - c[0]) / R[0] ** 2, (this.z(x, y) - c[2]) / R[2] ** 2); } });

// Two eyes. e: sep (half the distance between them), y, ew, eh, ring (radius of a ring around each, Peek's).
// o.eyes: open, wide, half, happy, sleep, wink. o.look moves them.
function eyes(F, o, e) {
  const [lx, ly] = o.look || [0, 0], out = [], big = o.eyes == 'wide' ? 1.22 : 1;
  for (const s of [-1, 1]) {
    let m = o.eyes || 'open'; if (m == 'wink') m = s > 0 ? 'happy' : 'open';
    const ew = e.ew * big, eh = e.eh * big * (m == 'half' ? .55 : 1);
    if (e.ring) {
      const rx = F.c[0] + s * e.sep, rz = F.z(rx, e.y) + .04, ry = F.yaw(rx, e.y);
      out.push(SA([rx, e.y, rz + .016], e.ring * (big > 1 ? 1.08 : 1), PI, .03, INK, { ry }));
      const px = rx + lx * .7, py = e.y + ly * .7, pz = F.z(px, py) + .02;
      if (m == 'happy') out.push(SA([rx, e.y - .05, rz + .02], .07, 1.02, .026, INK, { ry }));
      else if (m == 'sleep') out.push(SA([rx, e.y + .05, rz + .02], .07, .95, .024, INK, { ry, rz: PI }));
      else out.push(SE([px, py, pz], [ew, eh, .04], INK, { ry, g: 1, f: 1 }));
      continue;
    }
    const x = F.c[0] + s * e.sep + lx, y = e.y + ly, z = F.z(x, y), ry = F.yaw(x, y) * .85;
    if (m == 'happy') out.push(SA([x, y - ew * .6, z + .012], ew * 1.2, 1.02, .03, INK, { ry }));
    else if (m == 'sleep') out.push(SA([x, y + ew * .55, z + .012], ew * 1.2, .95, .027, INK, { ry, rz: PI }));
    else out.push(SE([x, y, z], [ew, eh, .045], INK, { ry, g: 1, f: 1 }));
  }
  return out;
}
// A mouth at height y: smile (the default of some), oh, yawn, or none.
function mouth(F, o, y, w, def) {
  const m = o.mouth ?? def; if (!m || m == 'none') return [];
  const mx = F.c[0] + (o.look || [0, 0])[0] * .5;
  if (m == 'smile') return [SA([mx, y + w * .55, F.z(mx, y) + .014], w, 1.0, .023, MOUTH, { rz: PI })];
  const k = m == 'yawn' ? 1.9 : 1, yy = y - .03 * k;
  return [SE([mx, yy, F.z(mx, yy) + .012], [w * .6 * k, w * .8 * k, .03], MOUTH, { g: .3 })];
}
// What it wears or holds for a state. h: y and r (the head's middle and half width), ear, lip, mic (points),
// shade (the colour of the headphone cups), z (how far forward the head is), band ([centre height, radius, half angle], for a head that is not round).
function wear(o, h) {
  const out = [], [by, br, ba] = h.band || [h.y - .08, h.r + .065, 1.22], cup = h.cup || [h.r + .055, h.y - .04], z = h.z || 0;
  const set = col => [SA([0, by, z - .06], br, ba, .042, DARK, { g: .5 }), ...[-1, 1].map(s => SE([s * cup[0], cup[1], z - .02], [.105, .25, .23], col, { g: .45 }))];
  if (o.phones) out.push(...set(h.shade));
  if (o.phone) out.push(...handset(h.ear, h.lip));
  if (o.headset) out.push(...set(TALK), bow([cup[0] - .04, cup[1] - .16, z + .16], h.mic, -.09, .026, DARK, { g: .5 }), SE(h.mic, [.075, .075, .075], DARK, { g: .5 }));
  return out;
}

