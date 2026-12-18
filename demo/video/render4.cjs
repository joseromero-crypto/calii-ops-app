// node render.cjs stills 4.9 6.0 …   → preview JPEGs
// node render.cjs video               → one mp4 per scene, then concat
const { chromium } = require('playwright');
const { spawn, execFileSync } = require('child_process');
const fs = require('fs');
const path = require('path');
const FPS = 30;
let SCENES;

(async () => {
  const [mode, ...args] = process.argv.slice(2);
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 1920, height: 1080 } });
  await p.addInitScript(`window.CLIPS=${fs.readFileSync(path.join(__dirname, 'cap4/clips.json'), 'utf8')}`);
  await p.goto('file://' + path.join(__dirname, 'stage4.html'));
  const D = await p.evaluate(() => window.DURATION);
  const cuts = [0, ...[1, 2, 3, 4, 5, 6, 7].map((k) => Math.round(D * k / 8 * 30) / 30), D];
  SCENES = cuts.slice(1).map((c, i) => [cuts[i], c]); console.log('duration', D.toFixed(2));
  await p.evaluate(() => document.fonts.ready);
  const frame = async (t) => { await p.evaluate((t) => window.render(t), t); return p.screenshot({ type: 'jpeg', quality: 92 }); };

  if (mode === 'stills') {
    fs.mkdirSync('preview', { recursive: true });
    for (const a of args) fs.writeFileSync(`preview/f_${a}.jpg`, await frame(Number(a)));
  } else {
    fs.mkdirSync('out', { recursive: true });
    const only = args.length ? args.map(Number) : SCENES.map((_, i) => i);
    for (const i of only) {
      const [t0, t1] = SCENES[i];
      const tmp = `out/scene_${i}.tmp.mp4`;
      const ff = spawn('ffmpeg', ['-y', '-loglevel', 'error', '-f', 'image2pipe', '-framerate', String(FPS), '-c:v', 'mjpeg', '-i', '-',
        '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '17', '-pix_fmt', 'yuv420p', '-r', String(FPS), tmp], { stdio: ['pipe', 'inherit', 'inherit'] });
      const n = Math.round((t1 - t0) * FPS);
      for (let f = 0; f < n; f++) {
        const buf = await frame(t0 + f / FPS);
        if (!ff.stdin.write(buf)) await new Promise((r) => ff.stdin.once('drain', r));
      }
      ff.stdin.end();
      const code = await new Promise((r) => ff.on('close', r));
      if (code !== 0) throw new Error(`ffmpeg scene ${i} exited ${code}`);
      fs.renameSync(tmp, `out/scene_${i}.mp4`);
      console.log(`scene ${i} done (${n} frames)`);
    }
    fs.writeFileSync('out/list.txt', SCENES.map((_, i) => `file 'scene_${i}.mp4'`).join('\n'));
    execFileSync('ffmpeg', ['-y', '-loglevel', 'error', '-f', 'concat', '-safe', '0', '-i', 'out/list.txt', '-c', 'copy', '-movflags', '+faststart', 'out/ops-kpi-tracker-v4-silent.mp4']);
    console.log('done');
  }
  await b.close();
})().catch((e) => { console.error(e); process.exit(1); });
