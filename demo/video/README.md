# Demo video pipeline (calii-ops-app)

Fake data only — nothing here touches the real Supabase project.

1. `supabase/demo/01_schema.sql` then `02_drift.sql` → demo project's SQL editor
   (02 adds `apps.group_id/group_label_es` and `peer_comparisons.hub_id`, which prod has but no migration creates).
2. `python3 demo/video/gen_data.py` → 12 weeks of fake Retool CSVs in `demo/video/data/` (+ manifest.json).
3. `DEMO_DATA_DIR=demo/video/data npx tsx scripts/demo/seed-demo.ts` → uploads + snapshots (real ingest/compute code).
4. `npx tsx scripts/demo/seed-chat.ts` → one finished "Investigar" conversation built from real tool calls.
5. Run the app against `.env.demo`, then `node capture.cjs` (films the app as JPEGs),
   `node render.cjs stills 5.5 …` (preview frames), `node render.cjs video` (one mp4 per scene → concat).
   `stage.html` + `timeline.js` hold the laptop frame, camera moves, drag-and-drop, cursor and captions.

Demo login: demo@joseromero.co (create it in the demo project's Auth → Users).
