/**
 * Seed the DEMO Supabase project with fake weekly uploads, then compute
 * snapshots exactly as production does. Never point this at the real project.
 *
 *   DEMO_DATA_DIR=./demo-data npx tsx scripts/demo/seed-demo.ts
 *
 * Reads NEXT_PUBLIC_SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY from .env.demo
 * (or the process env). Mirrors app/api/upload/route.ts minus auth, storage
 * and the Haiku classifier.
 */
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { createClient } from '@supabase/supabase-js';
import { config } from 'dotenv';
config({ path: '.env.demo' });

import { parseCsv, coerceRows } from '../../lib/parse';
import { validateUpload } from '../../lib/validate';
import { computeSnapshotsForWeek } from '../../lib/kpi-compute';
import { refreshTenureLedger } from '../../lib/tenure';
import { flattenOrderDeliveries } from '../../lib/etl/order-deliveries';
import type { AppColumn } from '../../lib/types';

const URL = process.env.NEXT_PUBLIC_SUPABASE_URL!;
if (!/tpccdeabcxveezpsibjr|localhost|127\.0\.0\.1/.test(URL)) {
  throw new Error(`Refusing to seed ${URL} — this script only runs against the demo project.`);
}
const sb = createClient(URL, process.env.SUPABASE_SERVICE_ROLE_KEY!, { auth: { persistSession: false } });
const DIR = process.env.DEMO_DATA_DIR ?? './demo-data';

type Slot = { path: string; app_id: string; week_start: string; city: string | null; hub_id: string | null };

async function main() {
  const manifest: Slot[] = JSON.parse(readFileSync(join(DIR, 'manifest.json'), 'utf8'));
  const { data: cols } = await sb.from('app_columns').select('*').order('position');
  const colsByApp = new Map<string, AppColumn[]>();
  for (const c of (cols ?? []) as AppColumn[]) colsByApp.set(c.app_id, [...(colsByApp.get(c.app_id) ?? []), c]);

  const repartidorUploads: string[] = [];
  if (process.env.SKIP_UPLOADS) {
    const { data } = await sb.from('uploads').select('id').eq('app_id', 'desempeno_repartidores');
    repartidorUploads.push(...(data ?? []).map((u) => u.id));
  }
  for (const [i, s] of (process.env.SKIP_UPLOADS ? [] : manifest).entries()) {
    const text = readFileSync(join(DIR, s.path), 'utf8');
    const csv = parseCsv(text);
    const columns = colsByApp.get(s.app_id)!;
    const report = validateUpload({ appId: s.app_id, expectedColumns: columns, csvHeaders: csv.headers, rows: csv.rows });
    if (report.errors.length || report.schema_match === 'mismatch') {
      throw new Error(`${s.path}: ${JSON.stringify(report.errors.slice(0, 3))}`);
    }
    const { data: up, error } = await sb.from('uploads').insert({
      app_id: s.app_id, week_start: s.week_start, city: s.city, hub_id: s.hub_id,
      uploaded_by: 'demo@joseromero.co', file_storage_path: `demo/${s.path}`,
      file_size_bytes: text.length, row_count: csv.rows.length, status: 'validated',
      validation_report: report, prompt_version: 1,
    }).select('id').single();
    if (error || !up) throw new Error(`${s.path}: ${error?.message}`);
    const coerced = coerceRows(csv.rows as Record<string, string>[], columns);
    for (let j = 0; j < coerced.length; j += 200) {
      const { error: e } = await sb.from('upload_rows').insert(
        coerced.slice(j, j + 200).map((data, k) => ({ upload_id: up.id, row_index: j + k, data })));
      if (e) throw new Error(`${s.path} rows: ${e.message}`);
    }
    if (s.app_id === 'desempeno_repartidores') repartidorUploads.push(up.id);
    if (i % 25 === 0) console.log(`uploaded ${i + 1}/${manifest.length}`);
  }

  console.log('flattening order deliveries…');
  for (const id of repartidorUploads) {
    const r = await flattenOrderDeliveries(sb as any, id);
    if ((r as any)?.error) throw new Error(`flatten ${id}: ${JSON.stringify(r)}`);
  }
  console.log('tenure…');
  await refreshTenureLedger(sb as any, { role: 'armador' });
  await refreshTenureLedger(sb as any, { role: 'repartidor' });

  const weeks = [...new Set(manifest.map((m) => m.week_start))].sort(); // oldest first — history enrichment
  for (const w of weeks) {
    const r = await computeSnapshotsForWeek(w, sb as any);
    console.log(`recomputed ${w}`, JSON.stringify(r).slice(0, 120));
  }
}

main().catch((e) => { console.error(e, JSON.stringify(e)); process.exit(1); });
