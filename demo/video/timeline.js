// Timeline for the Calii Ops montage. All times in seconds; app coords are the 1440x900 page.
const M = window.META;
const ctr = (b) => [b.x + b.w / 2, b.y + b.h / 2];
const ZONES = M.upload.map((u) => u.zone);
const FILES = ['desempeno_operadores_mty.csv', 'resumen_operativo_mty.csv', 'mna_mh_contry.csv', 'faltantes_general.csv'];
const RING = [335, 323];
const CHART = M.histChart, HOVER = M.histHover, CHIP = M.chatChip, INPUT = M.chatInput;

const T = { introEnd: 3.4, lapIn: 3.3, d0: 5.0, dStep: 1.25, hist: 11.6, hub: 18.6, chat: 22.6, outro: 33.0, end: 36.0 };
const drops = ZONES.map((z, i) => T.d0 + i * T.dStep);
const dropAt = (i) => drops[i] + 0.75;

window.DURATION = T.end;
window.CAM = [
  [0, null], [T.lapIn + 0.8, null], [T.d0 - 0.4, 650, 620, 1.42], [dropAt(3) + 0.15, 650, 620, 1.42], [dropAt(3) + 0.8, RING[0] + 120, RING[1] + 10, 1.85],
  [T.hist - 0.3, RING[0] + 120, RING[1] + 10, 1.85], [T.hist + 0.4, null], [T.hist + 0.9, null],
  [T.hist + 1.7, ...ctr(CHART), 1.5], [T.hist + 3.9, ...ctr(CHART), 1.5], [T.hist + 4.6, null], [T.hub - 0.2, null],
  [T.hub + 0.6, 840, 470, 1.18], [T.chat - 0.3, 840, 470, 1.18], [T.chat + 0.3, null], [T.chat + 0.6, null],
  [T.chat + 1.3, 760, 690, 1.6], [T.chat + 3.4, 760, 690, 1.6], [T.chat + 4.2, 760, 440, 1.22], [T.chat + 7.6, 760, 440, 1.22],
  [T.chat + 8.6, 1100, 420, 1.42], [T.outro - 0.1, 1100, 420, 1.42], [T.outro + 0.8, null], [T.end, null],
];

const cursorPath = (t, a, b, t0, t1) => { const u = ease(seg(t, t0, t1)); return [lerp(a[0], b[0], u), lerp(a[1], b[1], u)]; };

window.RENDER = function (t) {
  const R = {};
  // ── intro ──
  if (t < T.introEnd + 0.4) {
    const w = (txt, t0, cls = '') => { const o = eOut(seg(t, t0, t0 + 0.45)) * (1 - seg(t, 2.55, 2.85)); return `<span class="${cls}" style="display:inline-block;opacity:${o};transform:translateY(${(1 - o) * 30}px);margin:0 18px">${txt}</span>`; };
    const fin = eOut(seg(t, 2.75, 3.15)) * (1 - seg(t, T.introEnd - 0.1, T.introEnd + 0.3));
    R.introHtml = t < 2.9
      ? `<div class="big" style="font-size:96px">${w('Cada viernes.', 0.25)}</div><div class="big" style="font-size:96px;margin-top:16px">${w('28 archivos.', 0.95)}${w('7 hubs.', 1.55, 'grad')}</div>`
      : `<div class="big" style="opacity:${fin};transform:scale(${lerp(0.94, 1, fin)})"><span class="grad">Un solo lugar.</span></div>`;
  }
  R.laptopIn = t < T.outro ? eOut(seg(t, T.lapIn, T.lapIn + 0.9)) : 1 - ease(seg(t, T.outro, T.outro + 0.8));
  R.outro = eOut(seg(t, T.outro + 0.5, T.outro + 1.3));
  R.glow = 1;

  // ── screens ──
  if (t < T.hist) {
    let k = 0; drops.forEach((d, i) => { if (t >= dropAt(i) + 0.1) k = i + 1; });
    const nextSwap = k < 4 ? dropAt(k) + 0.1 : 99;
    R.a = k === 0 ? 'up_0' : `up_${k}`;
    // crossfade into the new state right after each drop
    const prev = k === 0 ? null : (k === 1 ? 'up_0' : `up_${k - 1}`);
    const u = k > 0 ? seg(t, dropAt(k - 1) + 0.1, dropAt(k - 1) + 0.35) : 1;
    if (u < 1) { R.a = prev; R.b = `up_${k}`; R.mix = u; }
    if (t > T.hist - 0.5) { R.a = 'up_4'; R.b = 'hist_top'; R.mix = ease(seg(t, T.hist - 0.5, T.hist)); }
    // dragged files
    for (let i = 0; i < 4; i++) {
      const d = drops[i], z = ZONES[i], c = ctr(z);
      if (t >= d - 0.05 && t < dropAt(i) + 0.2) {
        const u = ease(seg(t, d, dropAt(i)));
        const from = [1560, c[1] + 140];
        const x = lerp(from[0], c[0] - 30, u), y = lerp(from[1], c[1] - 28, u) - Math.sin(u * Math.PI) * 60;
        const land = seg(t, dropAt(i), dropAt(i) + 0.18);
        R.file = { name: FILES[i], x, y, s: lerp(1.08, 0.95, u) * (1 - land * 0.5), r: lerp(6, 0, u), o: 1 - land };
        R.cursor = [x + 26, y + 34];
        if (u > 0.55) R.zone = { ...z, o: Math.min(seg(t, d + 0.45, d + 0.6), 1 - seg(t, dropAt(i) + 0.15, dropAt(i) + 0.45)) };
      }
      const rp = seg(t, dropAt(i), dropAt(i) + 0.5);
      if (rp > 0 && rp < 1) R.ripple = { x: c[0], y: c[1], r: 20 + rp * 120, o: (1 - rp) * 0.9 };
      if (t >= dropAt(i) + 0.15 && t < dropAt(i) + 0.45) R.zone = { ...z, o: 1 - seg(t, dropAt(i) + 0.15, dropAt(i) + 0.45) };
    }
    if (t >= T.d0 - 0.6 && t < dropAt(3) + 0.6) R.cap = { k: 'Subir archivos', t: 'Arrastra los CSV de Retool.', o: eOut(seg(t, T.d0 - 0.6, T.d0 - 0.1)) * (1 - seg(t, dropAt(3) + 0.3, dropAt(3) + 0.6)) };
    if (t >= dropAt(3) + 0.6) R.cap = { k: 'Validados al subir', t: '28 de 28. <span class="grad">Semana completa.</span>', o: eOut(seg(t, dropAt(3) + 0.6, dropAt(3) + 1.1)) * (1 - seg(t, T.hist - 0.4, T.hist)) };
  } else if (t < T.hub) {
    R.a = 'hist_top';
    const hv = seg(t, T.hist + 2.75, T.hist + 2.95);
    if (t < T.hist + 4.2 && hv > 0) { R.b = 'hist_hover'; R.mix = hv; }
    if (t >= T.hist + 4.2 && t < T.hist + 4.4) { R.a = 'hist_hover'; R.b = 'hist_top'; R.mix = seg(t, T.hist + 4.2, T.hist + 4.4); }
    const sc = seg(t, T.hist + 4.7, T.hist + 6.6);
    if (t >= T.hist + 4.7) { R.a = `hist_scroll_${pad(Math.round(sc * 60))}`; R.b = null; }
    if (t > T.hub - 0.4) { R.b = 'hub_top'; R.mix = ease(seg(t, T.hub - 0.4, T.hub)); }
    if (t >= T.hist + 1.9 && t < T.hist + 4.3) {
      const p = cursorPath(t, [1250, 860], [HOVER.x, HOVER.y], T.hist + 1.9, T.hist + 2.8);
      R.cursor = [...p, 1]; if (t > T.hist + 3.9) R.cursor = null;
    }
    R.cap = { k: 'Históricos', t: '12 semanas, 7 hubs, una sola vista.', o: eOut(seg(t, T.hist + 0.4, T.hist + 0.9)) * (1 - seg(t, T.hub - 0.5, T.hub - 0.1)) };
  } else if (t < T.chat) {
    const sc = seg(t, T.hub + 0.4, T.hub + 3.2);
    R.a = t < T.hub + 0.4 ? 'hub_top' : `hub_scroll_${pad(Math.round(sc * 90))}`;
    if (t > T.chat - 0.4) { R.b = 'chat_empty'; R.mix = ease(seg(t, T.chat - 0.4, T.chat)); }
    R.cap = { k: 'Por hub', t: 'Cada KPI contra su propio promedio.', o: eOut(seg(t, T.hub + 0.1, T.hub + 0.6)) * (1 - seg(t, T.chat - 0.5, T.chat - 0.1)) };
  } else {
    const c0 = T.chat;
    const typeA = c0 + 1.6, typeB = c0 + 3.0;
    R.a = 'chat_empty';
    if (t >= typeA) { const n = Math.round(lerp(1, 42, seg(t, typeA, typeB))); R.a = `chat_type_${pad(Math.min(84, n * 2))}`; }
    const send = [INPUT.x + INPUT.w + 40, INPUT.y + INPUT.h / 2];
    if (t >= c0 + 0.9 && t < c0 + 3.9) {
      R.cursor = t < typeA ? [...cursorPath(t, [1150, 860], [INPUT.x + 120, INPUT.y + 18], c0 + 0.9, c0 + 1.5), 1]
        : [...cursorPath(t, [INPUT.x + 120, INPUT.y + 18], send, typeB, typeB + 0.45), 1];
    }
    const clk = seg(t, typeB + 0.5, typeB + 0.95);
    if (clk > 0 && clk < 1) R.ripple = { x: send[0], y: send[1], r: 10 + clk * 50, o: 1 - clk };
    const tools = [['kpiTrend', '412ms'], ['peerRanking', '302ms'], ['peerRanking', '287ms'], ['kpiByHub', '309ms']];
    const ch0 = typeB + 0.6;
    if (t >= ch0 && t < c0 + 4.6) R.chips = { x: INPUT.x + 30, y: INPUT.y - 230, items: tools.map(([n, ms], i) => ({ n, ms, o: eOut(seg(t, ch0 + i * 0.22, ch0 + i * 0.22 + 0.25)) * (1 - seg(t, c0 + 4.3, c0 + 4.6)) })) };
    const ans = c0 + 4.3;
    if (t >= ans) { R.a = 'chat_scroll_000'; if (t < ans + 0.3) { R.a = 'chat_type_084'; R.b = 'chat_scroll_000'; R.mix = seg(t, ans, ans + 0.3); } }
    const sc = seg(t, ans + 0.6, ans + 3.1);
    if (t >= ans + 0.6) R.a = `chat_scroll_${pad(Math.round(sc * 75))}`;
    const cc = ctr(CHIP), cl = ans + 3.9;
    if (t >= ans + 3.1 && t < cl + 0.6) R.cursor = [...cursorPath(t, [cc[0] + 260, cc[1] + 200], [cc[0], cc[1]], ans + 3.1, cl - 0.05), 1];
    const ck = seg(t, cl, cl + 0.45); if (ck > 0 && ck < 1) R.ripple = { x: cc[0], y: cc[1], r: 8 + ck * 40, o: 1 - ck };
    if (t >= cl + 0.1) { R.a = 'chat_scroll_075'; R.b = 'chat_evidence'; R.mix = seg(t, cl + 0.1, cl + 0.3); }
    if (t < ans + 2.6) R.cap = { k: 'Investigar', t: 'Pregunta <i>por qué</i>, no solo qué.', o: eOut(seg(t, c0 + 0.3, c0 + 0.8)) * (1 - seg(t, ans + 2.2, ans + 2.6)) };
    else R.cap = { k: 'Con evidencia', t: 'Cada número, con su fuente.', o: eOut(seg(t, ans + 2.7, ans + 3.2)) * (1 - seg(t, T.outro - 0.3, T.outro + 0.2)) };
  }
  return R;
};
