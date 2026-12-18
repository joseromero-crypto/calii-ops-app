// V2 recorder: real-time screencast clips of the app + a log of every mouse
// position/click and named marks, for the stage renderer to re-time and overlay.
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');
const OUT = path.join(__dirname, 'cap5');
const DATA = '/home/claude/demo-stack/data/2026-10-23';
const FONT = (f) => path.join(__dirname, 'node_modules/@fontsource', f);
const FONT_CSS = [400, 500, 600, 700].map((w) => `@font-face{font-family:'Inter';font-weight:${w};src:url(https://fonts.gstatic.com/inter-${w}.woff2) format('woff2')}`).join('')
  + `@font-face{font-family:'Lobster';font-weight:400;src:url(https://fonts.gstatic.com/lobster.woff2) format('woff2')}`;
const now = () => Date.now() / 1000;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function reportText(b) {
  const pct = (v) => (v == null ? '—' : (v * 100).toFixed(1) + '%');
  const k = (id) => b.kpiSummary.find((x) => x.id === id);
  const g = (arr, id) => arr.find((x) => x.kpiId === id);
  const lines = [`Qué tal Mariana, te paso comentarios de los puntos importantes de la semana.`, ``, `Armado`];
  const inc = k('incidentes_manuales_pct'); if (inc) lines.push(`Incidentes armado: ${pct(inc.value)} — ${inc.value < inc.rollingMean4w ? 'por debajo' : 'por encima'} del promedio de las últimas 4 semanas`);
  const tasa = g(b.armadoresPorKpi, 'tasa_armado');
  if (tasa) { const slow = tasa.entities.filter((e) => e.value != null && e.value < 90).sort((a, c) => a.value - c.value);
    if (slow.length) lines.push(`Tasas: ${slow.map((e) => `${e.name} (${e.value.toFixed(1)})`).join(', ')}`); }
  const fa = g(b.armadoresPorKpi, 'faltantes_armador_pct');
  if (fa) { const fl = fa.entities.filter((e) => e.flagged); if (fl.length) { lines.push('FA'); fl.forEach((e) => lines.push(`- ${e.name} (${pct(e.value)}, ${(e.value / fa.hubMean).toFixed(1)}x el promedio)`)); } }
  const late = g(b.repartidoresPorKpi, 'pct_tardias_reparto');
  if (late) { lines.push('', 'Reparto'); const fl = late.entities.filter((e) => e.flagged);
    const rows = (fl.length ? fl : [...late.entities].sort((a, c) => c.value - a.value).slice(0, 2));
    lines.push('Reparto tardío'); rows.forEach((e) => lines.push(`- ${e.name}: ${pct(e.value)} (promedio: ${pct(late.hubMean)})`)); }
  const mna = k('mna_pct'); if (mna) { lines.push('', 'MNA', `MNA: ${pct(mna.value)} — ${mna.value < mna.rollingMean4w ? 'por debajo' : 'por encima'} del promedio de las últimas 4 semanas`);
    (b.mnaProductos || []).slice(0, 5).forEach((p) => lines.push(`- ${p.producto} — $${Math.round(p.amount).toLocaleString('en-US')} (${(p.pct * 100).toFixed(1)}%) [${p.category}]`)); }
  const fal = k('faltantes_armador_pct'); if (fal) { lines.push('', 'Faltantes armador', `Faltantes armador: ${pct(fal.value)} — ${fal.value < fal.rollingMean4w ? 'por debajo' : 'por encima'} del promedio de las últimas 4 semanas`);
    (b.faltantesSkus || []).slice(0, 5).forEach((x) => lines.push(`- ${x.producto} — ${x.count} eventos [${x.category}]`)); }
  const und = g(b.repartidoresPorKpi, 'pct_undelivered');
  if (und) { const top = [...und.entities].filter((e) => e.value > 0).sort((a, c) => c.value - a.value).slice(0, 2); if (top.length) { lines.push('', 'Entregas fallidas'); top.forEach((e) => lines.push(`- ${e.name}: ${pct(e.value)} (promedio: ${pct(und.hubMean)})`)); } }
  if ((b.incidentesErroneas || []).length) { lines.push('', 'Entregas erróneas'); b.incidentesErroneas.slice(0, 3).forEach((e) => lines.push(`- ${e.driver} — ${e.fecha} — ${e.notas}`)); }
  lines.push('', 'Cualquier duda me dices. Saludos.');
  return lines.join('\n');
}

(async () => {
  fs.rmSync(OUT, { recursive: true, force: true }); fs.mkdirSync(OUT, { recursive: true });
  const b = await chromium.launch();
  const ctx = await b.newContext({ viewport: { width: 1440, height: 900 }, deviceScaleFactor: 2, storageState: 'state.json' });
  await ctx.route('https://fonts.googleapis.com/**', (r) => r.fulfill({ contentType: 'text/css', body: FONT_CSS }));
  await ctx.route('https://fonts.gstatic.com/**', (r) => { const u = r.request().url();
    const file = u.includes('lobster') ? FONT('lobster/files/lobster-latin-400-normal.woff2') : FONT(`inter/files/inter-latin-${u.match(/inter-(\d+)/)[1]}-normal.woff2`);
    r.fulfill({ contentType: 'font/woff2', body: fs.readFileSync(file) }); });
  await ctx.route('**/.netlify/functions/**', async (r) => {
    await fetch('http://127.0.0.1:3999/' + r.request().url().split('/').pop(), { method: 'POST', body: r.request().postData() });
    r.fulfill({ status: 202, body: '' });
  });
  await ctx.route('**/api/generar-reporte', async (r) => {
    const text = reportText(r.request().postDataJSON());
    await sleep(2600);
    r.fulfill({ contentType: 'application/json', body: JSON.stringify({ ok: true, text }) });
  });
  await ctx.addInitScript(() => { const s = document.createElement('style'); s.textContent = '*{scrollbar-width:none} html{scroll-behavior:auto!important}'; document.addEventListener('DOMContentLoaded', () => document.head.appendChild(s));
    new MutationObserver(() => { for (const b of document.querySelectorAll('button')) if (/Copiar para Slack|Copiado/.test(b.textContent) && b.style.visibility !== 'hidden') b.style.visibility = 'hidden'; }).observe(document, { subtree: true, childList: true }); });

  await ctx.addInitScript(() => {
    const MAP = [['MH San Nicolás','MH Burnley'],['San Nicolás','Burnley'],['mh_san_nicolas','mh_burnley'],['MH Contry','MH Arkham'],['Contry','Arkham'],['mh_contry','mh_arkham'],
      ['MH Cumbres','MH Narrows'],['Cumbres','Narrows'],['mh_cumbres','mh_narrows'],['MH Guadalupe','MH Otisburg'],['Guadalupe','Otisburg'],['mh_guadalupe','mh_otisburg'],
      ['MH Avícola','MH Evergreen'],['Avícola','Evergreen'],['mh_avicola','mh_evergreen'],['MH Zapopan','MH Starcourt'],['Zapopan','Starcourt'],['mh_zapopan','mh_starcourt'],
      ['MH Condesa','MH Eagleton'],['Condesa','Eagleton'],['mh_condesa','mh_eagleton'],['Monterrey','Gotham'],['Saltillo','Springfield'],['Guadalajara','Hawkins'],['CDMX','Pawnee']];
    const fix = (t) => { let v = t.nodeValue, o = v; for (const [a, b] of MAP) if (v.includes(a)) v = v.split(a).join(b); if (v !== o) t.nodeValue = v; };
    const walk = (root) => { if (root.nodeType === 3) return fix(root); const w = document.createTreeWalker(root, NodeFilter.SHOW_TEXT); let n; while ((n = w.nextNode())) fix(n); };
    const logo = () => { for (const el of document.querySelectorAll('.wordmark')) if (el.textContent !== 'Ops dashboard') {
      el.textContent = 'Ops dashboard'; Object.assign(el.style, { fontFamily: 'Inter, sans-serif', fontWeight: '700', fontSize: '23px', letterSpacing: '-0.6px' });
      const sib = el.nextElementSibling; if (sib && /ops/i.test(sib.textContent)) sib.style.display = 'none'; } };
    const run = () => { walk(document.body); logo(); };
    document.addEventListener('DOMContentLoaded', () => { run(); new MutationObserver((ms) => { for (const m of ms) { if (m.type === 'characterData') fix(m.target); else m.addedNodes.forEach(walk); } logo(); })
      .observe(document.body, { subtree: true, childList: true, characterData: true }); });
  });
  const p = await ctx.newPage();
  const cdp = await ctx.newCDPSession(p);

  // ── clip + log machinery ──
  let clip = null; const clips = {};
  cdp.on('Page.screencastFrame', async (f) => {
    cdp.send('Page.screencastFrameAck', { sessionId: f.sessionId }).catch(() => {});
    if (!clip) return;
    const name = `${clip.name}_${String(clip.frames.length).padStart(5, '0')}.jpg`;
    clip.frames.push([f.metadata.timestamp, name]);
    fs.writeFile(path.join(OUT, name), Buffer.from(f.data, 'base64'), () => {});
  });
  const start = async (name) => { clip = { name, t0: now(), frames: [], mouse: [], clicks: [], marks: {} }; clips[name] = clip;
    await cdp.send('Page.startScreencast', { format: 'jpeg', quality: 92, everyNthFrame: 1 }); await sleep(300); };
  const stop = async () => { await sleep(300); await cdp.send('Page.stopScreencast'); clip = null; };
  const mark = (k) => { clip.marks[k] = now(); };
  let mx = 1500, my = 700;
  const moveTo = async (x, y, dur = 0.7, arc = true) => {
    const x0 = mx, y0 = my, n = Math.max(2, Math.round(dur * 60)); const t0 = now();
    for (let i = 1; i <= n; i++) {
      const u = i / n, e = u < 0.5 ? 4 * u * u * u : 1 - Math.pow(-2 * u + 2, 3) / 2;
      mx = x0 + (x - x0) * e; my = y0 + (y - y0) * e - (arc ? Math.sin(u * Math.PI) * Math.min(40, Math.hypot(x - x0, y - y0) * 0.08) : 0);
      if (mx < 1440 && my < 900 && mx >= 0) await p.mouse.move(mx, my);
      clip.mouse.push([now(), mx, my]);
      const wait = t0 + (i / n) * dur - now(); if (wait > 0) await sleep(wait * 1000);
    }
  };
  const click = async (x, y, dur) => { await moveTo(x, y, dur); clip.clicks.push([now(), x, y]); await p.mouse.down(); await sleep(70); await p.mouse.up(); };
  const center = async (loc) => { const bb = await loc.boundingBox(); return [bb.x + bb.width / 2, bb.y + bb.height / 2, bb]; };
  const idle = async (s) => { const t = now() + s; while (now() < t) { clip.mouse.push([now(), mx, my]); await sleep(50); } };
  const sweep = async (bb, y, s, from = 0.06, to = 0.97) => { await moveTo(bb.x + bb.width * from, y, 0.5); await moveTo(bb.x + bb.width * to, y, s, false); };
  const settle = async (ms = 1200) => { await p.waitForLoadState('networkidle').catch(() => {}); await sleep(ms); };


  // smooth scroll of the nearest scrollable ancestor (or window)
  const scrollWithin = async (loc, to = 'max', d = 1400) => loc.evaluate(async (el, [to, d]) => {
    let s = el; while (s && !(s.scrollHeight > s.clientHeight + 4 && /(auto|scroll)/.test(getComputedStyle(s).overflowY))) s = s.parentElement;
    if (!s) return false;
    const y0 = s.scrollTop, y1 = to === 'max' ? s.scrollHeight - s.clientHeight : to, t0 = performance.now();
    await new Promise((res) => { const f = (t) => { const u = Math.min(1, (t - t0) / d), e = u < .5 ? 4*u*u*u : 1 - Math.pow(-2*u+2,3)/2; s.scrollTop = y0 + (y1 - y0) * e; u < 1 ? requestAnimationFrame(f) : res(); }; requestAnimationFrame(f); });
    return true; }, [to, d]);
  const scrollPage = async (y, d = 1100) => p.evaluate(async ([y, d]) => { const y0 = scrollY, t0 = performance.now();
    await new Promise((res) => { const f = (t) => { const u = Math.min(1, (t - t0) / d), e = u < .5 ? 4*u*u*u : 1 - Math.pow(-2*u+2,3)/2; scrollTo(0, y0 + (y - y0) * e); u < 1 ? requestAnimationFrame(f) : res(); }; requestAnimationFrame(f); }); }, [y, d]);
  const nav = async (label, mk) => { const l = p.locator('aside a, nav a', { hasText: label }).first(); const [x, y] = await center(l); await click(x, y, 0.9); mark(mk); await settle(1800); };

  // fake open <select>: headless Chromium never paints the native popup
  const pickFromSelect = async (sel, wanted, mk) => {
    const [sx, sy] = await center(sel);
    await click(sx, sy, 0.8); mark(mk + '_open');
    const label = await sel.evaluate((el, wanted) => {
      const r = el.getBoundingClientRect(); const opts = [...el.options];
      const box = document.createElement('div'); box.id = 'fake-select';
      Object.assign(box.style, { position: 'fixed', left: r.left + 'px', top: r.bottom + 4 + 'px', width: Math.max(r.width, 300) + 'px', maxHeight: '430px', overflowY: 'auto',
        background: '#fff', border: '1px solid #e2e8f0', borderRadius: '10px', boxShadow: '0 16px 40px rgba(15,23,42,.18)', zIndex: 9999, padding: '5px', font: '13px Inter, sans-serif', color: '#0f172a' });
      let target = null;
      for (const o of opts) { const row = document.createElement('div'); row.textContent = o.textContent; row.dataset.v = o.value;
        Object.assign(row.style, { padding: '6px 10px', borderRadius: '6px', whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' });
        if (o.selected) Object.assign(row.style, { background: '#f1f5f9', fontWeight: 600 });
        row.onmouseenter = () => { if (!o.selected) row.style.background = '#0f172a'; if (!o.selected) row.style.color = '#fff'; };
        row.onmouseleave = () => { if (!o.selected) { row.style.background = ''; row.style.color = ''; } };
        box.appendChild(row); if (o.textContent.trim().startsWith(wanted)) target = row; }
      document.body.appendChild(box);
      target.id = 'fake-target'; box.scrollTop = Math.max(0, target.offsetTop - 130);
      return target.textContent; }, wanted);
    await idle(0.5);
    const [ox, oy] = await center(p.locator('#fake-target'));
    await click(ox, oy, 0.9);
    await p.evaluate(() => document.getElementById('fake-select').remove());
    await sel.selectOption({ label }); mark(mk); clip.marks[mk + '_label'] = label;
  };

  await p.goto('http://localhost:3000/upload'); await settle(2000);
  await start('all'); await idle(0.8);

  // ── Upload ──
  const drops = [['Desempeño operadores', 'Gotham', 'desempeno_operadores__Monterrey.csv'],
                 ['MNA · Mercancía no apta', 'MH Arkham', 'mna__mh_contry.csv'],
                 ['Resumen operativo semanal', 'Gotham', 'resumen_operativo__Monterrey.csv']];
  clip.files = [];
  for (const [i, [card, label, file]] of drops.entries()) {
    if (i === 1) { mark('upscroll'); await scrollPage(300, 1000); await idle(0.3); }
    const cardEl = p.getByText(card, { exact: true }).first().locator('xpath=ancestor::div[.//input[@type="file"]][1]');
    const z = cardEl.locator('div.rounded-md', { has: p.locator('span.font-semibold', { hasText: new RegExp(`^${label}$`) }) }).first();
    const [cx, cy, bb] = await center(z);
    mx = 1500; my = cy + 160; clip.mouse.push([now(), mx, my]);
    mark(`drag${i}`); await moveTo(cx - 10, cy, 1.0); mark(`drop${i}`);
    clip.files.push({ name: file.replace('__', '_').replace('Monterrey', 'gotham').replace('mh_contry', 'mh_arkham'), zone: { x: bb.x, y: bb.y, w: bb.width, h: bb.height } });
    const resp = p.waitForResponse((r) => r.url().includes('/api/upload'), { timeout: 60000 });
    await z.locator('input[type=file]').setInputFiles(path.join(DATA, file));
    await moveTo(cx + 60, cy + 50, 0.4);
    console.log('upload', file, (await resp).status());
    await idle(1.0);
  }
  // ── Compute ──
  mark('upscroll_back'); await scrollPage(0, 900); await idle(0.2);
  const rb = p.getByRole('button', { name: 'Recomputar snapshots' });
  const [rx, ry] = await center(rb);
  await click(rx, ry, 0.9); mark('compute');
  await p.getByText(/OK · \d+ snapshots/).waitFor({ timeout: 120000 }); mark('computed');
  await idle(1.6);

  // ── Históricos · Por KPI ──
  await nav('Históricos', 'nav_hist'); await idle(0.4);
  const chart = await p.locator('.recharts-wrapper').first().boundingBox();
  const sel = p.locator('select').first();
  mark('hover1'); await sweep(chart, chart.y + chart.height * 0.45, 2.0);
  await pickFromSelect(sel, 'Faltantes armador', 'kpi2'); await idle(0.7);
  { const [x, y] = await center(p.getByRole('button', { name: '3 m', exact: true })); await click(x, y, 0.9); mark('3m'); await idle(1.5); }
  await pickFromSelect(sel, '% entregas tard', 'kpi3'); await idle(0.7);
  { const [x, y] = await center(p.getByRole('button', { name: '6 m', exact: true })); await click(x, y, 0.9); mark('6m'); await idle(1.0); }
  await sweep(chart, chart.y + chart.height * 0.42, 2.4); mark('kpi_end'); await idle(0.3);

  // ── Por hub ──
  const [hx, hy] = await center(p.getByText('Por hub', { exact: false }).first());
  await click(hx, hy, 0.8); mark('tab'); await settle(1500);
  const hubBtn = (n) => p.locator('button', { hasText: n }).first();
  const tile = (n) => p.locator('div.cursor-pointer', { hasText: n }).first();
  // scroll a bit and hover a tile's sparkline (WoW numbers)
  mark('hub_scroll'); await scrollPage(260, 1000); await idle(0.3);
  { const sp = await tile('MNA Carnes').locator('.recharts-wrapper').first().boundingBox();
    mark('spark'); await moveTo(sp.x + sp.width * 0.05, sp.y + sp.height / 2, 0.8); await moveTo(sp.x + sp.width * 0.97, sp.y + sp.height / 2, 2.2, false); await idle(0.4); }
  mark('hub_up'); await moveTo(900, 300, 0.5); await scrollPage(0, 900); await idle(0.2);
  let [bx, by] = await center(hubBtn('MH Narrows'));
  await click(bx, by, 0.8); mark('cumbres'); await settle(1600);
  for (const [n, mk] of [['Tasa de armado', 'flip1'], ['Faltantes armador (%)', 'flip2']]) {
    const t = tile(n); const bb0 = await t.boundingBox();
    if (bb0.y + bb0.height > 860) { mark(mk + '_scroll'); await scrollPage(bb0.y + bb0.height - 760 + (await p.evaluate(() => scrollY)), 900); await idle(0.2); }
    const [tx, ty] = await center(t);
    await click(tx, ty, 0.8); mark(mk); await idle(0.8);
    await scrollWithin(t.locator('div.overflow-y-auto').last(), 'max', 1500); await idle(0.6);
  }
  mark('hub_up2'); await moveTo(1000, 260, 0.5); await scrollPage(0, 900); await idle(0.2);
  [bx, by] = await center(hubBtn('MH Burnley'));
  await click(bx, by, 0.9); mark('sannic'); await settle(1400); await idle(0.4);
  const sec = p.getByText('Armadores · tendencia WoW', { exact: false }).first();
  const target = await sec.evaluate((el) => el.getBoundingClientRect().top + window.scrollY - 70);
  mark('scroll'); await scrollPage(target, 1200); await idle(0.4);
  const dd = p.getByRole('button', { name: /Armadores:/ }).first();
  const [dx, dy] = await center(dd);
  await click(dx, dy, 0.8); mark('filter'); await idle(0.5);
  const [nx, ny] = await center(p.getByRole('button', { name: 'Ninguno', exact: true }).first());
  await click(nx, ny, 0.6); await idle(0.4);
  const names = await p.locator('label:has(input[type=checkbox]) span.truncate').allTextContents();
  const pick = [names[0], names[2], names[4]];
  for (const n of pick) { const [cx, cy] = await center(p.locator('label', { hasText: n }).first()); await click(cx, cy, 0.5); await idle(0.3); }
  mark('picked');
  await click(dx + 420, dy - 10, 0.6); await idle(0.5);
  const secTop = await sec.evaluate((el) => el.getBoundingClientRect().top);
  const charts = await p.locator('.recharts-wrapper').evaluateAll((els) => els.map((e) => { const r = e.getBoundingClientRect(); return [r.x, r.y, r.width, r.height]; }));
  const vis = charts.filter((c) => c[1] > secTop).sort((a, b) => a[1] - b[1] || a[0] - b[0])[0];
  clip.marks.wow_chart = vis;
  await sweep({ x: vis[0], width: vis[2] }, vis[1] + vis[3] * 0.45, 2.2);
  mark('hovered'); await idle(0.2);
  mark('scrollup'); await scrollPage(0, 900); await idle(0.3);
  const [gx, gy] = await center(p.getByRole('button', { name: 'Generar reporte' }));
  await click(gx, gy, 0.9); mark('report');
  const rep = p.getByText('Qué tal Mariana', { exact: false });
  await rep.waitFor({ timeout: 20000 }); mark('report_done');
  await moveTo(gx - 420, gy + 300, 0.7); await idle(0.6);
  mark('report_scroll'); await scrollWithin(rep, 'max', 2200); await idle(1.0);
  const xb = p.getByRole('button', { name: 'Cerrar' }).first(); const [xx, xy] = await center(xb);
  await click(xx, xy, 0.8); mark('close'); await idle(0.5);

  // ── Investigar ──
  await nav('Investigar', 'nav_chat'); await idle(0.4);
  const q = '¿Qué cambió en MH Narrows para subir tanto su tasa de armado? ¿Fue el sorting por ubicación, la reorganización del congelador o más confirmaciones por día?';
  const input = p.locator('input[placeholder^="Pregunta"], textarea[placeholder^="Pregunta"]').first();
  const [ix, iy] = await center(input);
  await click(ix - 120, iy, 0.9); mark('type');
  for (const ch of q) { await p.keyboard.type(ch); clip.mouse.push([now(), mx, my]); await sleep(30); }
  mark('typed'); await idle(0.3);
  const [ex, ey] = await center(p.getByRole('button', { name: 'Enviar' }));
  await click(ex, ey, 0.6); mark('send');
  await moveTo(ex + 200, ey - 260, 0.8);
  await p.locator('.chat-markdown').first().waitFor({ timeout: 60000 }); mark('answer');
  await idle(1.2);
  mark('ascroll'); await scrollWithin(p.locator('.chat-markdown').first(), 'max', 2600); await idle(0.5);
  const cites = await p.evaluate(() => { const md = document.querySelector('.chat-markdown'); let s = md; while (s && !(s.scrollHeight > s.clientHeight + 4 && /(auto|scroll)/.test(getComputedStyle(s).overflowY))) s = s.parentElement;
    const pr = s.getBoundingClientRect();
    return [...md.querySelectorAll('button')].map((b) => { const r = b.getBoundingClientRect(); return [b.textContent, r.x + r.width / 2, r.y + r.height / 2]; }).filter((x) => x[2] > pr.top + 20 && x[2] < pr.bottom - 20); });
  console.log("visible cites", cites.map((v) => v[0]).join(','));
  const c1 = cites.find((v) => v[0] === "c5") ?? cites[1], c2 = cites.find((v) => v[0] === "c8") ?? cites[Math.min(3, cites.length - 1)];
  await click(c1[1], c1[2], 1.0); mark('evidence'); await idle(2.2);
  await click(c2[1], c2[2], 0.9); mark('evidence2'); await idle(2.4);
  await stop();

  await sleep(500);
  fs.writeFileSync(path.join(OUT, 'clips.json'), JSON.stringify(clips));
  for (const [k, c] of Object.entries(clips)) console.log(k, c.frames.length, 'frames', (c.frames.at(-1)[0] - c.frames[0][0]).toFixed(1) + 's', Object.keys(c.marks).join(','));
  await b.close();
})().catch((e) => { console.error(e); process.exit(1); });
