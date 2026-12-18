// Films the real app (demo data) as JPEG stills + metadata for the stage renderer.
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');
const OUT = path.join(__dirname, 'cap');
const DATA = '/home/claude/demo-stack/data/2026-10-23';
fs.mkdirSync(OUT, { recursive: true });
const FONT = (f) => path.join(__dirname, 'node_modules/@fontsource', f);
const FONT_CSS = [400, 500, 600, 700].map((w) => `@font-face{font-family:'Inter';font-weight:${w};font-style:normal;src:url(https://fonts.gstatic.com/inter-${w}.woff2) format('woff2')}`).join('')
  + `@font-face{font-family:'Lobster';font-weight:400;src:url(https://fonts.gstatic.com/lobster.woff2) format('woff2')}`;
const meta = {};

(async () => {
  const b = await chromium.launch();
  const ctx = await b.newContext({ viewport: { width: 1440, height: 900 }, deviceScaleFactor: 2, storageState: 'state.json' });
  await ctx.route('https://fonts.googleapis.com/**', (r) => r.fulfill({ contentType: 'text/css', body: FONT_CSS }));
  await ctx.route('https://fonts.gstatic.com/**', (r) => {
    const u = r.request().url();
    const file = u.includes('lobster') ? FONT('lobster/files/lobster-latin-400-normal.woff2') : FONT(`inter/files/inter-latin-${u.match(/inter-(\d+)/)[1]}-normal.woff2`);
    r.fulfill({ contentType: 'font/woff2', body: fs.readFileSync(file) });
  });
  const p = await ctx.newPage();
  const shot = async (name, opts = {}) => { await p.screenshot({ path: path.join(OUT, name + '.jpg'), type: 'jpeg', quality: 92, ...opts }); };
  const settle = async (ms = 1500) => { await p.waitForLoadState('networkidle').catch(() => {}); await p.waitForTimeout(ms); };
  const box = async (loc) => { const bb = await loc.boundingBox(); return bb && { x: bb.x, y: bb.y, w: bb.width, h: bb.height }; };
  await p.addStyleTag?.({ content: '' }).catch(() => {});

  const S = (process.env.SCENES || 'upload,hist,chat').split(',');
  if (fs.existsSync(path.join(OUT, 'meta.json'))) Object.assign(meta, JSON.parse(fs.readFileSync(path.join(OUT, 'meta.json'))));
  if (S.includes('upload')) {
  // ── Upload ────────────────────────────────────────────────────────────────
  await p.goto('http://localhost:3000/upload'); await settle(2500);
  await p.addStyleTag({ content: '*{scrollbar-width:none}' });
  await shot('up_0');
  const drops = [
    ['Desempeño operadores', 'Monterrey', 'desempeno_operadores__Monterrey.csv'],
    ['Resumen operativo semanal', 'Monterrey', 'resumen_operativo__Monterrey.csv'],
    ['MNA · Mercancía no apta', 'MH Contry', 'mna__mh_contry.csv'],
    ['Faltantes Armador', '% General', 'faltantes_hub_general_pct.csv'],
  ];
  meta.upload = [];
  for (const [i, [card, label, file]] of drops.entries()) {
    const cardEl = p.getByText(card, { exact: true }).first().locator('xpath=ancestor::div[.//input[@type="file"]][1]');
    const z = cardEl.locator('div.rounded-md', { has: p.locator('span.font-semibold', { hasText: new RegExp(`^${label}$`) }) }).first();
    await z.scrollIntoViewIfNeeded();
    const bb = await box(z);
    const resp = p.waitForResponse((r) => r.url().includes('/api/upload'), { timeout: 60000 });
    await z.locator('input[type=file]').setInputFiles(path.join(DATA, file));
    await p.waitForTimeout(120); await shot(`up_${i + 1}_busy`);
    const r = await resp; console.log('upload', file, r.status());
    await settle(1800); await shot(`up_${i + 1}`);
    meta.upload.push({ file, zone: bb, status: r.status() });
  }
  meta.uploadRing = await box(p.locator('text=ARCHIVOS').first().locator('xpath=..'));

  }
  if (S.includes('hist')) {
  // ── Históricos ───────────────────────────────────────────────────────────
  const scrollFrames = async (prefix, to, N) => {
    const max = Math.min(to, await p.evaluate(() => document.documentElement.scrollHeight - innerHeight));
    for (let i = 0; i <= N; i++) {
      const t = i / N, e = t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2;
      await p.evaluate((y) => window.scrollTo(0, y), Math.round(max * e));
      await p.waitForTimeout(30);
      await shot(`${prefix}_${String(i).padStart(3, '0')}`);
    }
  };
  await p.goto('http://localhost:3000/historicos'); await settle(3000);
  await p.addStyleTag({ content: '*{scrollbar-width:none} html{scroll-behavior:auto!important}' });
  await shot('hist_top');
  meta.histChart = await box(p.locator('.recharts-wrapper').first());
  const sb = meta.histChart;
  await p.mouse.move(sb.x + sb.w * 0.985, sb.y + sb.h * 0.42); await p.waitForTimeout(900);
  await shot('hist_hover'); meta.histHover = { x: sb.x + sb.w * 0.985, y: sb.y + sb.h * 0.42 };
  await p.mouse.move(5, 5); await p.waitForTimeout(400);
  await scrollFrames('hist_scroll', 400, 60);
  await p.evaluate(() => window.scrollTo(0, 0));
  await p.getByText('Por hub', { exact: false }).first().click(); await settle(3500);
  await p.evaluate(() => window.scrollTo(0, 0));
  await shot('hub_top');
  await scrollFrames('hub_scroll', 1500, 90);
  await p.evaluate(() => window.scrollTo(0, 0));
  await p.getByText('Comparativa entre MHs', { exact: false }).first().click(); await settle(3500);
  await p.evaluate(() => window.scrollTo(0, 0));
  await shot('comp_top');
  }
  if (S.includes('chat')) {
  // ── Investigar ───────────────────────────────────────────────────────────
  await p.goto('http://localhost:3000/chat'); await settle(2500);
  await p.addStyleTag({ content: '*{scrollbar-width:none}' });
  const q = '¿Por qué MH Cumbres subió tanto su tasa de armado? ¿Es una persona o todo el equipo?';
  const input = p.locator('input[placeholder^="Pregunta"], textarea[placeholder^="Pregunta"]').first();
  meta.chatInput = await box(input);
  await shot('chat_empty');
  await input.click();
  for (let i = 1; i <= q.length; i++) {
    await input.fill(q.slice(0, i));
    if (i % 2 === 0 || i === q.length) await shot(`chat_type_${String(i).padStart(3, '0')}`);
  }
  await input.fill('');
  await p.getByText('Cumbres: subida', { exact: false }).first().click(); await settle(3000);
  await p.mouse.move(5, 5);
  const pane = p.locator('.chat-markdown').first().locator('xpath=ancestor::*[contains(@class,"overflow-y-auto") or contains(@class,"overflow-auto")][1]');
  const max = await pane.evaluate((el) => el.scrollHeight - el.clientHeight);
  await pane.evaluate((el) => (el.scrollTop = 0)); await p.waitForTimeout(300);
  const N = 75;
  for (let i = 0; i <= N; i++) {
    const t = i / N, e = t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2;
    await pane.evaluate((el, y) => (el.scrollTop = y), Math.round(max * e));
    await shot(`chat_scroll_${String(i).padStart(3, '0')}`);
  }
  const chip = p.locator('.chat-markdown button', { hasText: /^c2$/ }).first();
  meta.chatChip = await box(chip);
  await chip.click(); await settle(3000);
  await shot('chat_evidence');
  meta.chatEvidence = await box(p.getByText('Haz clic', { exact: false }).first()).catch(() => null);

  }
  fs.writeFileSync(path.join(OUT, 'meta.json'), JSON.stringify(meta, null, 1));
  await b.close();
})().catch((e) => { console.error(e); process.exit(1); });
