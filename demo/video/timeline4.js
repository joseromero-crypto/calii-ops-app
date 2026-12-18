const DIR = 'cap4/';
// V2 timeline: real-time screencast clips, re-timed into segments, with English captions.
const C = window.CLIPS;
for (const c of Object.values(C)) {
  c.frames.sort((a, b) => a[0] - b[0]);
  c.F0 = c.frames[0][0];
  c.ts = c.frames.map((f) => f[0] - c.F0);
  c.mt = c.mouse.map((m) => m[0] - c.F0);
  c.cl = c.clicks.map((k) => [k[0] - c.F0, k[1], k[2]]);
  c.m = {}; for (const [k, v] of Object.entries(c.marks)) if (typeof v === 'number') c.m[k] = v - c.F0;
}
const M = (clip, k) => C[clip].m[k];
const END = (clip) => C[clip].ts[C[clip].ts.length - 1];

// Segments: clip window [a,b] played over `dur` seconds of output. cam keys are [clipTime, cx, cy, scale] (null = full laptop).
const A = (k) => M('all', k);
const E = END('all');
const SEGS = [
  { a: 0.2, b: 10.6, dur: 8.2, cap: ['Upload', 'Gather your weekly data.'], cam: [[0.2, 700, 560, 1.28], [10.3, 700, 560, 1.28]] },
  { a: 10.6, b: 15.4, dur: 3.0, cap: ['Compute', 'Every KPI, computed in one click.'], cam: [[A('compute') - 0.4, 1060, 250, 1.5], [A('computed') + 0.4, 1060, 250, 1.5]] },
  { a: 15.4, b: A('3m') - 1.0, dur: 7.6, cap: ['Compare', 'Compare KPIs across every hub.'],
    cam: [[15.9, null], [A('nav_hist') + 1.6, null], [A('hover1') + 0.2, 830, 460, 1.2], [A('3m') - 1.0, 830, 460, 1.2]] },
  { a: A('3m') - 1.0, b: A('kpi_end') + 0.4, dur: 7.6, cap: ['Trends', 'From weeks to months of history.'], cam: [[A('6m') + 0.3, 840, 500, 1.2], [A('kpi_end'), 840, 500, 1.2]] },
  { a: A('kpi_end') + 0.4, b: A('hub_up2') + 1.4, dur: 13.6, cap: ['Hubs', 'Dive into each hub\u2019s KPIs.'],
    cam: [[A('tab') - 0.2, 760, 330, 1.25], [A('hub_scroll') + 0.8, 860, 420, 1.3], [A('hub_up') - 0.2, 860, 420, 1.3], [A('cumbres') + 0.2, 700, 420, 1.25], [A('flip2') + 2.0, 700, 460, 1.25], [A('hub_up2') + 1.4, 900, 300, 1.25]] },
  { a: A('hub_up2') + 1.4, b: A('hovered') + 0.2, dur: 9.4, cap: ['People', 'Down to every assembler and driver.'],
    cam: [[A('sannic'), 900, 300, 1.25], [A('scroll') + 1.3, 760, 430, 1.25], [A('hovered'), 760, 450, 1.25]] },
  { a: A('hovered') + 0.2, b: A('report'), dur: 1.6, cap: ['Reports', 'Generate the weekly report with AI.'], cam: [[A('scrollup') + 0.6, 1180, 260, 1.4]] },
  { a: A('report'), b: A('report_done'), dur: 1.3, cap: ['Reports', 'Generate the weekly report with AI.'], cam: [[A('report') + 0.4, 720, 450, 1.22]] },
  { a: A('report_done'), b: A('close') + 0.3, dur: 5.0, cap: ['Reports', 'Generate the weekly report with AI.'], cam: [[A('close'), 720, 450, 1.22]] },
  { a: A('close') + 0.3, b: A('send') + 0.3, dur: 6.6, cap: ['Investigate', 'Ask not only what, but <span class="grad">why</span>.'],
    cam: [[A('close') + 0.6, null], [A('nav_chat') + 1.0, null], [A('type') - 0.2, 760, 700, 1.5], [A('send') + 0.3, 760, 700, 1.5]] },
  { a: A('send') + 0.3, b: A('answer') + 1.0, dur: 3.2, cap: ['Investigate', 'Ask not only what, but <span class="grad">why</span>.'],
    cam: [[A('send') + 1.3, 760, 440, 1.2], [A('answer') + 1.0, 760, 440, 1.2]] },
  { a: A('answer') + 1.0, b: E + 2.2, dur: 8.6, cap: ['Evidence', 'Every number, traced to its source.'],
    cam: [[A('evidence') - 0.5, 760, 440, 1.2], [A('evidence') + 0.6, 1000, 430, 1.25], [E + 2.2, 1000, 430, 1.25]] },
].map((s) => ({ clip: 'all', ...s }));
const INTRO = 2.8, OUTRO = 3.6, XF = 0.3;
const sameCap = (x, y) => x && y && x.cap[1] === y.cap[1];
let t = INTRO;
for (const s of SEGS) { s.T0 = t; s.T1 = t + s.dur; t = s.T1; }
const OUT0 = t;
window.DURATION = OUT0 + OUTRO;

// global camera keys in output time
const toOut = (s, ct) => s.T0 + (ct - s.a) / (s.b - s.a) * s.dur;
window.CAM = [[0, null], [INTRO - 0.2, null]];
for (const s of SEGS) for (const k of s.cam) window.CAM.push([Math.max(s.T0 + 0.35, Math.min(s.T1, toOut(s, k[0]))), k[1], k[2], k[3]]);
window.CAM.push([OUT0 + 0.1, null], [window.DURATION, null]);
window.CAM.sort((a, b) => a[0] - b[0]);

const frameAt = (c, ct) => { let lo = 0, hi = c.ts.length - 1; if (ct <= c.ts[0]) return c.frames[0][1];
  while (lo < hi) { const mid = (lo + hi + 1) >> 1; if (c.ts[mid] <= ct) lo = mid; else hi = mid - 1; } return c.frames[lo][1]; };
const mouseAt = (c, ct) => { let i = c.mt.findIndex((x) => x > ct); if (i === -1) i = c.mt.length; if (i === 0) return c.mouse[0].slice(1);
  const a = c.mouse[i - 1]; if (i >= c.mt.length) return a.slice(1); const b = c.mouse[i];
  const u = cl((ct - c.mt[i - 1]) / Math.max(1e-6, c.mt[i] - c.mt[i - 1])); return [lerp(a[1], b[1], u), lerp(a[2], b[2], u)]; };

window.RENDER = function (T) {
  const R = {};
  if (T < INTRO + 0.3) {
    const o1 = eOut(seg(T, 0.2, 0.8)) * (1 - seg(T, INTRO - 0.4, INTRO));
    const o2 = eOut(seg(T, 0.8, 1.4)) * (1 - seg(T, INTRO - 0.4, INTRO));
    R.introHtml = `<div class="big" style="opacity:${o1};transform:translateY(${(1 - o1) * 26}px)"><span class="grad">Ops KPI Tracker</span></div>
      <div class="sub" style="opacity:${o2};transform:translateY(${(1 - o2) * 20}px)">Weekly operations, from raw exports to answers.</div>`;
  }
  R.laptopIn = T < OUT0 ? eOut(seg(T, INTRO - 0.4, INTRO + 0.5)) : 1 - ease(seg(T, OUT0, OUT0 + 0.8));
  R.outro = eOut(seg(T, OUT0 + 0.5, OUT0 + 1.3));
  let i = SEGS.findIndex((s) => T < s.T1); if (i === -1) i = SEGS.length - 1; if (T < INTRO) i = 0;
  const s = SEGS[i], c = C[s.clip];
  const ct = s.a + (cl(T, s.T0, s.T1) - s.T0) / s.dur * (s.b - s.a);
  R.a = DIR + frameAt(c, ct);
  if (i > 0 && T < s.T0 + XF && SEGS[i - 1].clip !== s.clip) { const p = SEGS[i - 1]; R.b = R.a; R.a = DIR + frameAt(C[p.clip], p.b); R.mix = ease(seg(T, s.T0, s.T0 + XF)); }
  // cursor + clicks
  const [mx, my] = mouseAt(c, ct);
  const press = c.cl.find((k) => ct >= k[0] && ct < k[0] + 0.18);
  if (mx < 1440 + 40 && T > INTRO + 0.4 && T < OUT0) R.cursor = [mx, my, press ? 0.85 : 1];
  const rk = c.cl.find((k) => ct >= k[0] && ct < k[0] + 0.5);
  if (rk) { const u = (ct - rk[0]) / 0.5; R.ripple = { x: rk[1], y: rk[2], r: 8 + u * 46, o: (1 - u) * 0.9 }; }
  // dragged CSV files (upload clip)
  if (c.files) c.files.forEach((f, k) => {
    const d0 = c.m['drag' + k], d1 = c.m['drop' + k];
    if (ct >= d0 && ct < d1 + 0.2) {
      const land = seg(ct, d1, d1 + 0.18), u = seg(ct, d0, d1);
      R.file = { name: f.name, x: mx - 24, y: my - 30, s: lerp(1.1, 0.95, u) * (1 - land * 0.5), r: lerp(5, 0, u), o: 1 - land };
      if (u > 0.5) R.zone = { ...f.zone, o: Math.min(seg(ct, d0 + 0.5, d0 + 0.7), 1 - seg(ct, d1 + 0.1, d1 + 0.4)) };
    }
    const rp = seg(ct, d1, d1 + 0.5);
    if (rp > 0 && rp < 1) R.ripple = { x: f.zone.x + f.zone.w / 2, y: f.zone.y + f.zone.h / 2, r: 20 + rp * 110, o: (1 - rp) * 0.9 };
  });
  // captions
  if (T >= INTRO && T < OUT0) {
    let j0 = i; while (j0 > 0 && sameCap(SEGS[j0 - 1], s)) j0--;
    let j1 = i; while (j1 < SEGS.length - 1 && sameCap(SEGS[j1 + 1], s)) j1++;
    const o = eOut(seg(T, SEGS[j0].T0 + 0.15, SEGS[j0].T0 + 0.6)) * (1 - seg(T, SEGS[j1].T1 - 0.35, SEGS[j1].T1 - 0.05));
    R.cap = { k: s.cap[0], t: s.cap[1], o };
  }
  return R;
};
