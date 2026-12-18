-- DEMO: columns production has that no migration creates (see HANDOFF.md)
alter table apps add column if not exists group_id text;
alter table apps add column if not exists group_label_es text;
update apps set group_id = 'faltantes_armador', group_label_es = 'Faltantes Armador'
 where id in ('faltantes_armador','faltantes_hub_general_pct','faltantes_hub_fyv_pct','faltantes_hub_carnes_pct','faltantes_hub_graneles_pct');
alter table peer_comparisons add column if not exists hub_id text;
notify pgrst, 'reload schema';
