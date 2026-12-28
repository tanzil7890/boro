// Everything to render: [file, pose, width, height]. ?set=fuzzy or smooth; ?only=tuft or tuft/idle picks a part.
const CHARS = SETS[QS.get('set') || 'smooth'];
const ONLY = (QS.get('only') || '').split(',').filter(Boolean), SIZE = +(QS.get('size') || 372);
const JOBS = [];
for (const [id, c] of Object.entries(CHARS)) {
  for (const [s, o] of Object.entries(c.poses)) JOBS.push([`${id}/${s}`, { ...c.make(o), ss: 4 }, SIZE, SIZE]);
  JOBS.push([`${id}/hero`, { ...c.make({}), ss: 4 }, 744, 744]);
  // The face alone, for the closed notch: idle and the three states.
  for (const s of ['idle', 'thinking', 'approval', 'finished']) JOBS.push([`${id}/face-${s}`, { ...c.make({ ...c.poses[s], arms: 'down' }), zm: c.face[1], cy: c.face[0], fade: [-1.0, .5], ss: 4 }, 180, 180]);
}
const PICK = JOBS.filter(j => !ONLY.length || ONLY.some(p => j[0] == p || j[0].startsWith(p + '/')));
