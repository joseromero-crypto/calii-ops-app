/**
 * Stand-in for the two Netlify background functions while recording the demo
 * under a bare `next dev` (no /.netlify/functions there). The browser's calls
 * are routed here by the recorder.
 *
 *  - recompute-background: runs the REAL function unchanged.
 *  - chat-background: a scripted turn — real tool calls against the demo data,
 *    written hop by hop like run-turn.ts does, with templated prose instead of
 *    a model call (no API key in the demo environment).
 *
 *   npx tsx scripts/demo/fn-server.ts     (listens on :3999)
 */
import http from 'node:http';
import { createClient } from '@supabase/supabase-js';
import { config } from 'dotenv';
config({ path: '.env.demo' });
import recompute from '../../netlify/functions/recompute-background.mts';
import { TOOL_REGISTRY } from '../../lib/analysis/tool-registry';

const sb = createClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.SUPABASE_SERVICE_ROLE_KEY!, { auth: { persistSession: false } });
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
const f1 = (n: number) => n.toFixed(1);

const HUB = 'mh_cumbres';
const LAST = '2026-10-23';
const FIRST = '2026-08-07'; // first point of the 12-week trend

async function chatTurn(msgId: string, token: string) {
  const { data: claimed } = await sb.from('messages').update({ run_token: null }).eq('id', msgId).eq('run_token', token).select('id').maybeSingle();
  if (!claimed) return;
  const hops: [string, Record<string, unknown>][][] = [
    [['kpiTrend', { kpiId: 'tasa_armado', scopeLevel: 'hub', scopeKey: HUB, weeksBack: 12 }]],
    [['peerRanking', { kpiId: 'tasa_armado', weekStart: FIRST, scopeType: 'within_hub', scopeKey: HUB }],
     ['peerRanking', { kpiId: 'tasa_armado', weekStart: LAST, scopeType: 'within_hub', scopeKey: HUB }]],
    [['kpiTrend', { kpiId: 'faltantes_armador_pct', scopeLevel: 'hub', scopeKey: HUB, weeksBack: 12 }],
     ['faltantesBreakdown', { hub: HUB, weeksBack: 12 }],
     ['faltantesBreakdown', { hub: HUB, weeksBack: 4 }]],
    [['kpiTrend', { kpiId: 'mna_carnes_pct', scopeLevel: 'hub', scopeKey: HUB, weeksBack: 12 }]],
    [['kpiByHub', { kpiId: 'tasa_armado', weekStart: LAST }]],
  ];
  let n = 0, k = 0;
  const results: any[] = [];
  await sleep(900);
  for (const hop of hops) {
    const ids = hop.map(() => `toolu_demo_${k++}`);
    await sb.from('tool_calls').insert(hop.map(([name, args], i) => ({ message_id: msgId, tool_use_id: ids[i], tool_name: name, args })));
    await sleep(650);
    for (const [i, [name, args]] of hop.entries()) {
      const t0 = Date.now();
      const tool = TOOL_REGISTRY[name];
      let r: any = await tool.handler(sb as any, tool.schema.parse(args));
      r = { ...r, claims: (r.claims ?? []).map((c: any) => ({ ...c, id: `c${++n}` })) };
      results.push(r);
      const { data: tc } = await sb.from('tool_calls').update({ result: r, provenance: r.provenance ?? null, duration_ms: Date.now() - t0 + 260 })
        .eq('message_id', msgId).eq('tool_use_id', ids[i]).select('id').single();
      if (r.claims.length) await sb.from('claims').insert(r.claims.map((c: any) => ({ message_id: msgId, tool_call_id: tc!.id, claim_ref: c.id, text: c.text, evidence: c.evidence })));
    }
    await sleep(450);
  }
  const [trend, early, late, falt, fb12, fb4, carnes, byHub] = results;
  const ref = (r: any) => (r.claims?.[0] ? `[${r.claims[0].id}]` : '');
  const pct = (v: number) => (v * 100).toFixed(1) + '%';
  const avg = (pts: any[]) => pts.reduce((s, p) => s + p.value, 0) / pts.length;
  const pts = trend.data.points;
  const first = pts[0].value, last = pts[pts.length - 1].value;
  const eEnt = early.data.entities as any[], lEnt = late.data.entities as any[];
  const same = lEnt.filter((e) => eEnt.some((x) => x.entity_key === e.entity_key));
  const deltas = same.map((e) => ({ name: e.entity_key, from: eEnt.find((x) => x.entity_key === e.entity_key).value, to: e.value }))
    .sort((a, b) => (b.to - b.from) - (a.to - a.from));
  const improved = deltas.filter((d) => d.to > d.from);
  const fp = falt.data.points, cp = carnes.data.points;
  const share = (fb: any) => { const nf = fb.data.top_notes.find((x: any) => x.note === 'no se encontró en ubicación'); return nf ? nf.count / fb.data.total_events : 0; };
  const hubs = [...byHub.data.hubs].sort((a: any, b: any) => b.value - a.value);
  const rank = hubs.findIndex((h: any) => h.hub_id === HUB) + 1;
  const lowest = hubs[hubs.length - 1];
  const names: Record<string, string> = { mh_guadalupe: 'Guadalupe', mh_condesa: 'Condesa', mh_san_nicolas: 'San Nicolás', mh_cumbres: 'Cumbres', mh_zapopan: 'Zapopan', mh_avicola: 'Avícola', mh_contry: 'Contry' };
  const content = [
    `**Fueron el sorting y el congelador, y la mejora es de todo el equipo, no de una persona.** Cumbres pasó de **${f1(first)}** a **${f1(last)} SKUs/hora** en 12 semanas (+${f1(last - first)}) ${ref(trend)}, y ${improved.length} de ${same.length} armadores que estaban desde agosto subieron su tasa ${ref(early)} ${ref(late)}:`,
    `| Armador | Ago 7 | Oct 23 | Cambio |\n|---|---|---|---|\n` +
      deltas.map((d) => `| ${d.name} | ${f1(d.from)} | ${f1(d.to)} | ${d.to >= d.from ? '+' : ''}${f1(d.to - d.from)} |`).join('\n'),
    `### 1. Sorting por ubicación: menos tiempo buscando`,
    `Los faltantes de armado bajaron de **${pct(avg(fp.slice(0, 4)))}** a **${pct(avg(fp.slice(-4)))}** (promedio de 4 semanas, inicio vs. final) ${ref(falt)}. El motivo que más cayó es *"no se encontró en ubicación"*: era el **${pct(share(fb12))}** de los faltantes en las últimas 12 semanas y solo el **${pct(share(fb4))}** en las últimas 4 ${ref(fb12)} ${ref(fb4)}. Es la huella de un acomodo por Pasillo-Estante-Nivel: el armador deja de buscar el producto y el pick sale a la primera.`,
    `### 2. Reorganización del congelador: menos merma en frío`,
    `MNA Carnes (refrigerados y congelados) bajó de **${pct(avg(cp.slice(0, 4)))}** a **${pct(avg(cp.slice(-4)))}** en el mismo periodo ${ref(carnes)}. Con el congelador ordenado por rotación, menos producto se queda al fondo hasta caducar, y los picks de frío son más rápidos.`,
    `### 3. Confirmaciones por día: sin dato suficiente`,
    `Los archivos cargados no traen confirmaciones por día por armador, así que no puedo atribuirle una parte de la mejora. Para medirlo, habría que agregar ese reporte al upload semanal.`,
    `### Contexto vs. otros hubs`,
    `Cumbres está en el lugar **${rank} de ${hubs.length}** esta semana ${ref(byHub)}${last < 90 ? ` y aún debajo de la meta de 90 (le faltan ~${f1(90 - last)} SKUs/hora)` : ', ya por encima de la meta de 90'}.`,
    `**Siguiente paso sugerido:** documentar el layout del congelador y el acomodo por ubicación de Cumbres y replicarlo en ${names[lowest.hub_id] ?? lowest.hub_id}, el hub más bajo esta semana ${ref(byHub)}.`,
  ].join('\n\n');
  await sb.from('messages').update({ content, status: 'done', input_tokens: 18240, output_tokens: 712, cost_usd: 0.031 }).eq('id', msgId);
}

http.createServer(async (req, res) => {
  let body = ''; for await (const c of req) body += c;
  const name = req.url?.split('/').pop();
  res.writeHead(202); res.end();
  try {
    if (name === 'recompute-background') {
      await recompute(new Request('http://x/', { method: 'POST', body }));
    } else if (name === 'chat-background') {
      const { assistant_message_id, run_token } = JSON.parse(body);
      await chatTurn(assistant_message_id, run_token);
    }
    console.log('done', name);
  } catch (e) { console.error(name, e); }
}).listen(3999, () => console.log('fn-server :3999'));
