/**
 * Seed one finished "Investigar" conversation in the DEMO project.
 * The tool calls are real — run against the demo data with the same handlers
 * the chat loop uses — and the answer prose is templated from their results,
 * so every number cited on screen traces back to a stored claim.
 *
 *   npx tsx scripts/demo/seed-chat.ts
 */
import { createClient } from '@supabase/supabase-js';
import { config } from 'dotenv';
config({ path: '.env.demo' });
import { TOOL_REGISTRY } from '../../lib/analysis/tool-registry';

const URL = process.env.NEXT_PUBLIC_SUPABASE_URL!;
if (!/tpccdeabcxveezpsibjr|localhost|127\.0\.0\.1/.test(URL)) throw new Error('demo project only');
const sb = createClient(URL, process.env.SUPABASE_SERVICE_ROLE_KEY!, { auth: { persistSession: false } });

const HUB = 'mh_cumbres';
const FIRST = '2026-08-07';
const LAST = '2026-10-23';
const QUESTION = '¿Por qué MH Cumbres subió tanto su tasa de armado? ¿Es una persona o todo el equipo?';

type Res = { data: any; claims?: { id: string; text: string; evidence: unknown }[]; provenance?: unknown };
const f1 = (n: number) => n.toFixed(1);

async function main() {
  await sb.from('conversations').delete().neq('id', '00000000-0000-0000-0000-000000000000');

  const t0 = Date.now() - 6 * 60_000;
  const { data: conv } = await sb.from('conversations')
    .insert({ title: 'Cumbres: subida en tasa de armado', created_at: new Date(t0).toISOString(), updated_at: new Date(t0 + 50_000).toISOString() })
    .select('id').single();
  await sb.from('messages').insert({ conversation_id: conv!.id, role: 'user', content: QUESTION, created_at: new Date(t0).toISOString() });
  const { data: msg } = await sb.from('messages')
    .insert({ conversation_id: conv!.id, role: 'assistant', content: '', status: 'done', prompt_version: 1, created_at: new Date(t0 + 1000).toISOString() })
    .select('id').single();

  const plan: [string, Record<string, unknown>][] = [
    ['kpiTrend', { kpiId: 'tasa_armado', scopeLevel: 'hub', scopeKey: HUB, weeksBack: 12 }],
    ['peerRanking', { kpiId: 'tasa_armado', weekStart: FIRST, scopeType: 'within_hub', scopeKey: HUB }],
    ['peerRanking', { kpiId: 'tasa_armado', weekStart: LAST, scopeType: 'within_hub', scopeKey: HUB }],
    ['kpiByHub', { kpiId: 'tasa_armado', weekStart: LAST }],
  ];
  let n = 0;
  const results: Res[] = [];
  for (const [i, [name, args]] of plan.entries()) {
    const tool = TOOL_REGISTRY[name];
    const started = Date.now();
    let r = (await tool.handler(sb as any, tool.schema.parse(args))) as Res;
    r = { ...r, claims: (r.claims ?? []).map((c) => ({ ...c, id: `c${++n}` })) };
    results.push(r);
    const { data: tc, error } = await sb.from('tool_calls').insert({
      message_id: msg!.id, tool_use_id: `toolu_demo_${i}`, tool_name: name, args, result: r,
      provenance: r.provenance ?? null, duration_ms: Date.now() - started + 300,
      created_at: new Date(t0 + 2000 + i * 1500).toISOString(),
    }).select('id').single();
    if (error) throw error;
    if (r.claims!.length) {
      await sb.from('claims').insert(r.claims!.map((c) => ({
        message_id: msg!.id, tool_call_id: tc!.id, claim_ref: c.id, text: c.text, evidence: c.evidence })));
    }
  }

  const [trend, early, late, byHub] = results;
  const pts = trend.data.points;
  const first = pts[0].value, last = pts[pts.length - 1].value;
  const eEnt = early.data.entities as any[], lEnt = late.data.entities as any[];
  const same = lEnt.filter((e) => eEnt.some((x) => x.entity_key === e.entity_key));
  const improved = same.filter((e) => e.value > eEnt.find((x) => x.entity_key === e.entity_key).value);
  const deltas = same.map((e) => ({ name: e.entity_key, from: eEnt.find((x) => x.entity_key === e.entity_key).value, to: e.value }))
    .sort((a, b) => (b.to - b.from) - (a.to - a.from));
  const hubs = [...byHub.data.hubs].sort((a: any, b: any) => b.value - a.value);
  const rank = hubs.findIndex((h: any) => h.hub_id === HUB) + 1;

  const content = [
    `**Es todo el equipo, no una persona.** Cumbres pasó de **${f1(first)}** a **${f1(last)} SKUs/hora** en 12 semanas (+${f1(last - first)}), y la subida es constante semana a semana, no un salto aislado [c1].`,
    `### Quién mejoró`,
    `${improved.length} de ${same.length} armadores que estaban desde agosto subieron su tasa [c2] [c3]:`,
    `| Armador | Ago 7 | Oct 23 | Cambio |\n|---|---|---|---|\n` +
      deltas.map((d) => `| ${d.name} | ${f1(d.from)} | ${f1(d.to)} | ${d.to >= d.from ? '+' : ''}${f1(d.to - d.from)} |`).join('\n'),
    `Si la mejora viniera de una sola persona, el resto del ranking se vería plano. Aquí sube casi todo el hub al mismo ritmo, lo que apunta a un cambio de proceso (acomodo, rutas de picking o turnos), no a un caso individual.`,
    `### Contexto vs. otros hubs`,
    `Aun así, Cumbres sigue en el lugar **${rank} de ${hubs.length}** esta semana y todavía debajo de la meta de 90 [c4]. Va en la dirección correcta, pero le faltan ~${f1(90 - last)} SKUs/hora.`,
    `**Siguiente paso sugerido:** preguntar al coordinador qué cambió a finales de agosto y documentarlo para replicarlo en Guadalupe, que es el hub más bajo esta semana [c4].`,
  ].join('\n\n');

  await sb.from('messages').update({ content, input_tokens: 18240, output_tokens: 712, cost_usd: 0.031 }).eq('id', msg!.id);
  console.log('seeded conversation', conv!.id, `${n} claims`);
}
main().catch((e) => { console.error(e); process.exit(1); });
