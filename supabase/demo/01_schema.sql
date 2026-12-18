-- DEMO PROJECT SCHEMA — all calii-ops-app migrations in order. Paste into the SQL editor of the *demos* project only.

-- ===== 20260427000001_registry_schema.sql =====
begin;
-- ============================================================================
-- Migration 001: Registry schema
-- The "what exists" tables — apps, hubs, KPIs, rules. Edited via the
-- Configuración page; rarely change unless Jose adds an app or rule.
-- ============================================================================

create extension if not exists "pgcrypto";

-- ----------------------------------------------------------------------------
-- Cities & subdivisions (controlled vocabularies)
-- ----------------------------------------------------------------------------
create type city as enum ('Monterrey', 'Saltillo', 'Guadalajara', 'CDMX');

create table subdivisions (
  id           text primary key,            -- 'graneles_abarrotes' | 'carnes' | 'frutas_verduras'
  name_es      text not null,
  description  text,
  active       boolean not null default true
);

-- ----------------------------------------------------------------------------
-- Hubs — 7 micro-hubs across 4 cities (CH Guadalupe excluded)
-- ----------------------------------------------------------------------------
create table hubs (
  id           text primary key,            -- 'mh_contry', 'mh_cumbres', etc.
  display_name text not null,
  city         city not null,
  active       boolean not null default true,
  created_at   timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- Hub roles — drives ownership routing for AI recommendations
-- ----------------------------------------------------------------------------
create table hub_roles (
  id              text primary key,         -- 'coordinador', 'aux_inventarios', ...
  name_es         text not null,
  scope           text not null,            -- 'per_hub' | 'per_hub_per_subdivision' | 'per_shift'
  responsibilities text,
  active          boolean not null default true
);

-- ----------------------------------------------------------------------------
-- Cross-team scope — Operaciones vs Compras vs Comercial vs Tecnología
-- Drives "Flag a [equipo]" routing.
-- ----------------------------------------------------------------------------
create table teams (
  id          text primary key,             -- 'operaciones' | 'compras' | 'comercial' | 'tecnologia'
  name_es     text not null,
  decides     text,                          -- what this team owns
  active      boolean not null default true
);

-- ----------------------------------------------------------------------------
-- Apps — Retool apps that produce CSVs
-- ----------------------------------------------------------------------------
create type app_scope as enum ('total', 'per_city', 'per_hub');

create table apps (
  id                       text primary key,    -- 'desempeno_operadores', 'mna', ...
  name_es                  text not null,
  scope                    app_scope not null,
  expected_files_per_week  int not null,        -- 1 (total) | 4 (cities) | 7 (hubs)
  description              text,
  active                   boolean not null default true,
  created_at               timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- App columns — the schema each CSV must conform to
-- ----------------------------------------------------------------------------
create type column_type as enum ('string', 'int', 'float', 'bool', 'datetime', 'json', 'list');
create type column_role as enum ('dimension', 'metric', 'free_text', 'id', 'ignored');

create table app_columns (
  id          uuid primary key default gen_random_uuid(),
  app_id      text not null references apps(id) on delete cascade,
  position    int not null,                -- column order in the CSV (0-indexed)
  name        text not null,                -- header string from CSV
  type        column_type not null,
  role        column_role not null default 'metric',
  required    boolean not null default true,
  notes       text,
  unique (app_id, position),
  unique (app_id, name)
);

create index app_columns_app_idx on app_columns(app_id);

-- ----------------------------------------------------------------------------
-- KPI catalog — every KPI the system knows about
-- ----------------------------------------------------------------------------
create type kpi_unit as enum ('pct', 'count', 'currency', 'rate', 'minutes', 'days');
create type kpi_direction as enum ('lower_is_better', 'higher_is_better');

create table kpis (
  id                 text primary key,           -- 'mna_pct', 'tasa_armado', ...
  name_es            text not null,
  source_app_id      text references apps(id) on delete restrict,
  parent_kpi_id      text references kpis(id),    -- for breakdown KPIs (Calidad → Inc Manuales)
  formula_sql        text,                         -- SQL expression evaluated against upload_rows JSONB
  numerator_field    text,                         -- shorthand: numerator column for ratio KPIs
  denominator_field  text,                         -- shorthand: denominator column
  unit               kpi_unit not null,
  direction          kpi_direction not null,
  category           text not null,                -- 'calidad' | 'inventario' | 'logistica' | ...
  owner_role_id      text references hub_roles(id),
  watched_globally   boolean not null default false,
  weight             int not null default 3 check (weight between 1 and 5),
  active             boolean not null default true,
  display_order      int not null default 100,
  created_at         timestamptz not null default now()
);

create index kpis_app_idx on kpis(source_app_id);
create index kpis_parent_idx on kpis(parent_kpi_id);

-- ----------------------------------------------------------------------------
-- KPI targets — optional thresholds per scope
-- ----------------------------------------------------------------------------
create type target_scope as enum ('global', 'city', 'hub');

create table kpi_targets (
  id              uuid primary key default gen_random_uuid(),
  kpi_id          text not null references kpis(id) on delete cascade,
  scope           target_scope not null,
  scope_value     text,                       -- null when scope=global; city or hub_id otherwise
  target          numeric,
  warn_threshold  numeric,
  alert_threshold numeric,
  notes           text,
  updated_at      timestamptz not null default now(),
  unique (kpi_id, scope, scope_value)
);

-- ----------------------------------------------------------------------------
-- Behavior rules — go into the AI's system prompt as standing instructions
-- ----------------------------------------------------------------------------
create table behavior_rules (
  id           uuid primary key default gen_random_uuid(),
  rule_text    text not null,
  rationale    text,
  active       boolean not null default true,
  display_order int not null default 100,
  prompt_version_added int not null,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- Scope rules — what to flag-to-team rather than recommend as Ops action
-- ----------------------------------------------------------------------------
create table scope_rules (
  id              uuid primary key default gen_random_uuid(),
  trigger_text    text not null,              -- "supplier negotiations", "tier change", ...
  target_team_id  text not null references teams(id),
  flag_label_es   text not null,              -- "Flag a Compras"
  example_good    text,                        -- "Flag a Compras: SKU X candidato a..."
  example_bad     text,                        -- "Negociar con SKU X..."
  active          boolean not null default true,
  prompt_version_added int not null,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- Headline examples — few-shot good/bad examples for the AI
-- ----------------------------------------------------------------------------
create type headline_kind as enum ('good', 'bad');

create table headline_examples (
  id          uuid primary key default gen_random_uuid(),
  kind        headline_kind not null,
  text_es     text not null,
  reasoning   text,                            -- why it's good/bad
  active      boolean not null default true,
  prompt_version_added int not null,
  created_at  timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- Operating context — the §11 prose, editable in 6 sections
-- ----------------------------------------------------------------------------
create table context_sections (
  id            text primary key,             -- 'overview', 'supply_chain', 'roles', ...
  display_order int not null,
  title_es      text not null,
  body_md       text not null,
  updated_at    timestamptz not null default now(),
  updated_by    text                            -- email
);

-- ----------------------------------------------------------------------------
-- Prompt version registry — each save bumps the version
-- ----------------------------------------------------------------------------
create table prompt_versions (
  id          int primary key,
  notes       text,
  created_at  timestamptz not null default now(),
  created_by  text
);

-- ----------------------------------------------------------------------------
-- Driver exclusion patterns — test/pickup names to filter at ingest
-- ----------------------------------------------------------------------------
create table driver_exclusion_patterns (
  id          uuid primary key default gen_random_uuid(),
  pattern     text not null,                  -- regex or substring (case-insensitive)
  reason      text,
  active      boolean not null default true
);

-- ----------------------------------------------------------------------------
-- Audit log — every change to the registry (who/when/what/before/after)
-- ----------------------------------------------------------------------------
create table audit_log (
  id          uuid primary key default gen_random_uuid(),
  table_name  text not null,
  row_id      text not null,
  action      text not null,                  -- 'insert' | 'update' | 'delete'
  who         text not null,
  before      jsonb,
  after       jsonb,
  occurred_at timestamptz not null default now()
);

create index audit_log_table_row_idx on audit_log(table_name, row_id);
create index audit_log_when_idx on audit_log(occurred_at desc);

commit;

-- ===== 20260427000002_data_schema.sql =====
begin;
-- ============================================================================
-- Migration 002: Data schema
-- The "what happened" tables — uploads, raw rows, snapshots, AI insights.
-- Grow with every weekly upload.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- Uploads — one row per uploaded CSV
-- week_start is the FRIDAY of the Fri–Thu operative week (§11.4b)
-- ----------------------------------------------------------------------------
create type upload_status as enum ('pending', 'validated', 'rejected');

create table uploads (
  id                uuid primary key default gen_random_uuid(),
  app_id            text not null references apps(id),
  week_start        date not null,                -- always a Friday
  city              city,                          -- nullable when scope='total'/'per_hub'
  hub_id            text references hubs(id),     -- nullable unless scope='per_hub'
  uploaded_at       timestamptz not null default now(),
  uploaded_by       text not null,
  file_storage_path text not null,                -- path in Supabase Storage bucket
  file_size_bytes   bigint,
  row_count         int,
  status            upload_status not null default 'pending',
  validation_report jsonb,                         -- {warnings: [...], errors: [...]}
  prompt_version    int,                           -- captured at ingest for AI traceability
  created_at        timestamptz not null default now(),

  -- One slot per (app, week, city, hub). Re-uploads supersede.
  unique (app_id, week_start, city, hub_id)
);

create index uploads_week_idx on uploads(week_start desc);
create index uploads_app_week_idx on uploads(app_id, week_start desc);

-- ----------------------------------------------------------------------------
-- Upload rows — generic JSONB store of every CSV row
-- The shape is the row keyed by column name, so adding a new app needs no
-- schema change. JSONB GIN index makes filtering fast.
-- ----------------------------------------------------------------------------
create table upload_rows (
  id            bigserial primary key,
  upload_id     uuid not null references uploads(id) on delete cascade,
  row_index     int not null,                  -- 0-based position in the source CSV
  data          jsonb not null,                -- the full row
  labels        jsonb,                          -- AI classification labels (Haiku output)
  is_excluded   boolean not null default false, -- e.g., test driver pattern matched
  exclusion_reason text,
  created_at    timestamptz not null default now(),
  unique (upload_id, row_index)
);

create index upload_rows_upload_idx on upload_rows(upload_id);
create index upload_rows_data_gin_idx on upload_rows using gin (data);
create index upload_rows_labels_gin_idx on upload_rows using gin (labels);

-- ----------------------------------------------------------------------------
-- KPI snapshots — materialized weekly KPI values per slice
-- Read by charts and the AI. Recomputed when uploads finalize.
-- ----------------------------------------------------------------------------
create type snapshot_scope as enum ('global', 'city', 'hub', 'operator', 'driver', 'sku');

create table kpi_snapshots (
  id                uuid primary key default gen_random_uuid(),
  kpi_id            text not null references kpis(id) on delete cascade,
  week_start        date not null,                -- Friday
  scope_level       snapshot_scope not null,
  scope_key         text,                          -- null for global; hub_id, 'driver:4756', 'sku:SSQ938', etc.
  value             numeric,
  numerator         numeric,                       -- raw numerator (for ratio KPIs)
  denominator       numeric,                       -- raw denominator
  prev_week_value   numeric,                       -- for WoW deltas
  rolling_mean_4w   numeric,
  rolling_std_4w    numeric,
  computed_at       timestamptz not null default now(),

  unique (kpi_id, week_start, scope_level, scope_key)
);

create index kpi_snapshots_week_idx on kpi_snapshots(week_start desc);
create index kpi_snapshots_kpi_week_idx on kpi_snapshots(kpi_id, week_start desc);
create index kpi_snapshots_scope_idx on kpi_snapshots(scope_level, scope_key);

-- ----------------------------------------------------------------------------
-- Peer comparisons — pre-computed peer rankings & z-scores per entity per KPI
-- ----------------------------------------------------------------------------
create type entity_type as enum ('operator', 'driver', 'hub', 'sku', 'city');
create type peer_scope as enum ('within_hub', 'within_city', 'within_subdivision', 'global');

create table peer_comparisons (
  id            bigserial primary key,
  kpi_id        text not null references kpis(id) on delete cascade,
  week_start    date not null,
  entity_type   entity_type not null,
  entity_key    text not null,                  -- operator_id, driver_id, hub_id, sku, city
  scope_type    peer_scope not null,
  scope_key     text,                            -- e.g., 'mh_contry' for within_hub
  value         numeric,
  peer_mean     numeric,
  peer_p50      numeric,
  peer_p90      numeric,
  z_score       numeric,
  rank          int,
  rank_total    int,
  computed_at   timestamptz not null default now(),

  unique (kpi_id, week_start, entity_type, entity_key, scope_type, scope_key)
);

create index peer_comparisons_kpi_week_idx on peer_comparisons(kpi_id, week_start desc);
create index peer_comparisons_entity_idx on peer_comparisons(entity_type, entity_key);

-- ----------------------------------------------------------------------------
-- AI insights — persisted LLM output (weekly priorities + focus plans)
-- ----------------------------------------------------------------------------
create type insight_mode as enum ('weekly_priorities', 'focus_plan', 'reformulation');
create type insight_view as enum ('global', 'per_hub', 'per_category');

create table ai_insights (
  id                  uuid primary key default gen_random_uuid(),
  week_start          date not null,
  generated_at        timestamptz not null default now(),
  mode                insight_mode not null,
  focus_areas         text[],                   -- null for weekly_priorities; ['mna', 'faltantes', ...] for focus
  view                insight_view,             -- only for weekly_priorities mode
  view_key            text,                      -- hub_id or category
  rank                int,                       -- 1..N within (mode, view, view_key)
  kpi_id              text references kpis(id),  -- null for cross-KPI focus plans
  scope_type          peer_scope,
  scope_key           text,
  headline_es         text not null,
  evidence_md         text not null,
  recommended_actions_md text,
  flag_actions_md     text,                      -- separate from ops actions; routed to other teams
  linked_entities     jsonb,                     -- {operators:[...], skus:[...], drivers:[...], hubs:[...]}
  why_now_es          text,
  source_files        jsonb,                     -- [{file:'MNA_zapopan.csv', rows:'sem 17 (4891)', ...}]
  model_used          text not null,             -- 'claude-sonnet-4-6' | 'claude-haiku-4-5-20251001'
  prompt_version      int not null,
  cost_usd            numeric,
  user_feedback       text                        -- 'thumbs_up' | 'thumbs_down' | null
);

create index ai_insights_week_idx on ai_insights(week_start desc);
create index ai_insights_mode_idx on ai_insights(mode, week_start desc);

-- ----------------------------------------------------------------------------
-- Insight feedback — granular per-insight user feedback (thumbs, fuera-de-scope, edits)
-- ----------------------------------------------------------------------------
create type feedback_action as enum ('thumbs_up', 'thumbs_down', 'fuera_de_scope', 'reformular', 'editar', 'ya_resuelto');

create table insight_feedback (
  id           uuid primary key default gen_random_uuid(),
  insight_id   uuid not null references ai_insights(id) on delete cascade,
  action       feedback_action not null,
  who          text not null,
  notes        text,                              -- e.g., the new rule text proposed via "fuera de scope"
  created_at   timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- Annotations — Jose's notes on the timeline (📌 events, protocol changes, etc.)
-- ----------------------------------------------------------------------------
create table annotations (
  id          uuid primary key default gen_random_uuid(),
  week_start  date not null,                      -- Friday of the affected week
  pin_emoji   text default '📌',
  body_es     text not null,
  linked_kpis text[],                              -- KPIs this annotation contextualizes
  linked_hubs text[],                              -- subset of hub_ids
  who         text not null,
  created_at  timestamptz not null default now()
);

create index annotations_week_idx on annotations(week_start desc);

-- ----------------------------------------------------------------------------
-- Saved views — Jose's preferred filter combinations on Históricos
-- ----------------------------------------------------------------------------
create table saved_views (
  id           uuid primary key default gen_random_uuid(),
  name         text not null,
  filters      jsonb not null,                   -- {kpi:'tasa_armado', city:'MTY', range:'12w', ...}
  is_default   boolean not null default false,
  display_order int not null default 100,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- Helper view — current week (most recently uploaded Fri–Thu)
-- ----------------------------------------------------------------------------
create or replace view current_week as
  select max(week_start) as week_start from uploads where status = 'validated';

-- ----------------------------------------------------------------------------
-- Helper function — Friday of the week containing a given date
-- ----------------------------------------------------------------------------
create or replace function week_start_friday(d date) returns date language sql immutable as $$
  -- ISO weekday: Monday=1 ... Friday=5 ... Sunday=7
  -- Want: shift back to most recent Friday on or before d.
  select d - (((extract(isodow from d)::int - 5 + 7) % 7))::int
$$;

comment on function week_start_friday is
  'Returns the Friday of the operative Calii week (Fri–Thu) containing date d. If d is a Friday, returns d itself.';

commit;

-- ===== 20260427000003_seed_registry.sql =====
begin;
-- ============================================================================
-- Migration 003: Seed registry data
-- All seed values come from proposal §10, §11.4–11.7, §12.3.
-- Idempotent — safe to re-run via `supabase db reset`.
-- ============================================================================

-- Initial prompt version
insert into prompt_versions (id, notes, created_by) values
  (1, 'Initial seed', 'jose.romero@calii.com')
on conflict (id) do nothing;

-- Subdivisions (apply to SKUs and auxiliar focus, NOT to armadores — §11.4)
insert into subdivisions (id, name_es, description) values
  ('graneles_abarrotes', 'Graneles y abarrotes', 'Producto seco — abarrotes en general'),
  ('carnes',             'Carnes',                'Refrigerados y congelados — carnes, lácteos, embutidos'),
  ('frutas_verduras',    'Frutas y verduras',     'Producto fresco — FyV')
on conflict (id) do nothing;

-- Hubs (7 MHs across 4 cities — CH Guadalupe excluded entirely)
insert into hubs (id, display_name, city) values
  ('mh_contry',     'MH Contry',      'Monterrey'),
  ('mh_cumbres',    'MH Cumbres',     'Monterrey'),
  ('mh_san_nicolas','MH San Nicolás', 'Monterrey'),
  ('mh_guadalupe',  'MH Guadalupe',   'Monterrey'),
  ('mh_avicola',    'MH Avícola',     'Saltillo'),
  ('mh_zapopan',    'MH Zapopan',     'Guadalajara'),
  ('mh_condesa',    'MH Condesa',     'CDMX')
on conflict (id) do nothing;

-- Hub roles
insert into hub_roles (id, name_es, scope, responsibilities) values
  ('coordinador',         'Coordinador',                'per_hub',   'Estrategia del MH, escalamientos, ownership de KPIs hub-wide'),
  ('aux_inventarios',     'Auxiliar de inventarios',    'per_hub',   'Recepciones, inventarios, MNA abarrotes & carnes'),
  ('aux_calidad',         'Auxiliar de calidad',        'per_hub',   'Recepción y MNA de FyV, abastecimiento del cuarto de armado, calidad inbound'),
  ('aux_turno_matutino',  'Auxiliar de turno (AM)',     'per_shift', 'Liderar armadores y repartidores del turno matutino'),
  ('aux_turno_vespertino','Auxiliar de turno (PM)',     'per_shift', 'Liderar armadores y repartidores del turno vespertino'),
  ('armador',             'Armador',                    'per_hub',   'Armado de pedidos (todas las subdivisiones)'),
  ('repartidor',          'Repartidor',                 'per_hub',   'Entregas en ventana de 2h')
on conflict (id) do nothing;

-- Cross-team scope
insert into teams (id, name_es, decides) values
  ('operaciones', 'Operaciones', 'Recepciones, armado, entrega, depuración MNA, asistencia, calidad inbound del MH'),
  ('compras',     'Compras',     'Solicitudes al CH, cantidades, tiers, negociación con proveedores, devoluciones, deshabilitar compra'),
  ('comercial',   'Comercial',   'Catálogo en app, precios, promociones, ventana de disponibilidad por SKU'),
  ('tecnologia',  'Tecnología',  'App de armado, integraciones, infraestructura')
on conflict (id) do nothing;

-- Driver exclusion patterns (test/pickup accounts — §11.6)
insert into driver_exclusion_patterns (pattern, reason) values
  ('pickup',      'Self-pickup placeholder driver'),
  ('prueba',      'Test/QA driver'),
  ('mcc android', 'QA mobile-app test driver'),
  ('test',        'Generic test driver')
on conflict do nothing;

-- ----------------------------------------------------------------------------
-- Apps + their column schemas
-- ----------------------------------------------------------------------------
insert into apps (id, name_es, scope, expected_files_per_week, description) values
  ('desempeno_operadores', 'Desempeño operadores',  'per_city', 4, 'Métricas semanales por armador'),
  ('faltantes_armador',    'Faltantes armador',     'total',    1, 'Eventos de faltante reportados por armadores'),
  ('mna',                  'MNA · Mercancía no apta','per_hub', 7, 'Snapshot semanal por SKU por hub'),
  ('incidentes',           'Incidentes',            'per_city', 4, 'Incidentes reportados (manuales + automáticos)'),
  ('desempeno_repartidores','Desempeño repartidores','per_city',4, 'Métricas semanales por repartidor')
on conflict (id) do nothing;

-- desempeno_operadores columns (41 columns from sample)
insert into app_columns (app_id, position, name, type, role, required) values
  ('desempeno_operadores',  0, 'operator_id',                              'string',   'id',         true),
  ('desempeno_operadores',  1, 'city',                                     'string',   'dimension',  true),
  ('desempeno_operadores',  2, 'geofence',                                 'string',   'dimension',  true),
  ('desempeno_operadores',  3, 'assembler',                                'string',   'dimension',  true),
  ('desempeno_operadores',  4, 'subdivision',                              'string',   'dimension',  false),
  ('desempeno_operadores',  5, 'num_assembled',                            'int',      'metric',     true),
  ('desempeno_operadores',  6, 'num_orders_with_missing_items',            'int',      'metric',     true),
  ('desempeno_operadores',  7, 'num_orders_with_partial_missing',          'int',      'metric',     true),
  ('desempeno_operadores',  8, 'num_orders_with_full_missing',             'int',      'metric',     true),
  ('desempeno_operadores',  9, 'num_orders_with_bad_quality',              'int',      'metric',     true),
  ('desempeno_operadores', 10, 'num_orders_with_incidents',                'int',      'metric',     true),
  ('desempeno_operadores', 11, 'num_absences_including_justified',         'int',      'metric',     true),
  ('desempeno_operadores', 12, 'num_idle_days',                            'int',      'metric',     true),
  ('desempeno_operadores', 13, 'num_tardy',                                'int',      'metric',     true),
  ('desempeno_operadores', 14, 'num_tardy_including_justified',            'int',      'metric',     true),
  ('desempeno_operadores', 15, 'issues_comments',                          'list',     'free_text',  false),
  ('desempeno_operadores', 16, 'issues_order_ids',                         'list',     'ignored',    false),
  ('desempeno_operadores', 17, 'order_issue_ids',                          'list',     'ignored',    false),
  ('desempeno_operadores', 18, 'entries_with_missing_assembly_ids',        'list',     'ignored',    false),
  ('desempeno_operadores', 19, 'order_total_multiplier',                   'float',    'metric',     false),
  ('desempeno_operadores', 20, 'entries_with_missing_barcode_ids',         'list',     'ignored',    false),
  ('desempeno_operadores', 21, 'entries_with_missing_expiration_date_ids', 'list',     'ignored',    false),
  ('desempeno_operadores', 22, 'num_orders_with_missing_barcode',          'int',      'metric',     true),
  ('desempeno_operadores', 23, 'num_orders_with_missing_expiration_date',  'int',      'metric',     true),
  ('desempeno_operadores', 24, 'num_orders_with_pending_confirmation',     'int',      'metric',     true),
  ('desempeno_operadores', 25, 'num_orders_with_faltante_armador',         'int',      'metric',     true),
  ('desempeno_operadores', 26, 'last_acknowledgement_at',                  'datetime', 'ignored',    false),
  ('desempeno_operadores', 27, 'total_num_min_of_assembly',                'float',    'metric',     true),
  ('desempeno_operadores', 28, 'total_idle_time_min',                      'float',    'metric',     true),
  ('desempeno_operadores', 29, 'avg_finish_time',                          'string',   'dimension',  false),
  ('desempeno_operadores', 30, 'avg_start_time',                           'string',   'dimension',  false),
  ('desempeno_operadores', 31, 'avg_min_per_assembly',                     'float',    'metric',     true),
  ('desempeno_operadores', 32, 'backcompat_avg_min_per_assembly',          'float',    'metric',     false),
  ('desempeno_operadores', 33, 'num_assembled_late',                       'int',      'metric',     true),
  ('desempeno_operadores', 34, 'percent_assembled_late',                   'float',    'metric',     true),
  ('desempeno_operadores', 35, 'num_skus_per_hour_assembly_rate',          'float',    'metric',     true),
  ('desempeno_operadores', 36, 'num_skus_assembled',                       'int',      'metric',     true),
  ('desempeno_operadores', 37, 'normalized_num_assembly_minutes',          'float',    'metric',     true),
  ('desempeno_operadores', 38, 'num_absences',                             'int',      'metric',     true),
  ('desempeno_operadores', 39, 'receives_bonus',                           'bool',     'metric',     false),
  ('desempeno_operadores', 40, 'performance_alerts',                       'string',   'free_text',  false)
on conflict do nothing;

-- faltantes_armador columns (11)
insert into app_columns (app_id, position, name, type, role, required) values
  ('faltantes_armador',  0, 'Geofence ID',           'int',      'ignored',   false),
  ('faltantes_armador',  1, 'Hub',                   'string',   'dimension', true),
  ('faltantes_armador',  2, 'Ciudad',                'string',   'dimension', true),
  ('faltantes_armador',  3, 'Item ID',               'string',   'id',        true),
  ('faltantes_armador',  4, 'Producto',              'string',   'dimension', true),
  ('faltantes_armador',  5, 'Operator ID',           'string',   'id',        true),
  ('faltantes_armador',  6, 'Armador',               'string',   'dimension', true),
  ('faltantes_armador',  7, 'Fecha',                 'datetime', 'dimension', true),
  ('faltantes_armador',  8, 'Inventario disponible', 'int',      'metric',    false),
  ('faltantes_armador',  9, 'Notas armador',         'string',   'free_text', false),
  ('faltantes_armador', 10, 'Anulado',               'string',   'ignored',   false)
on conflict do nothing;

-- mna columns (22)
insert into app_columns (app_id, position, name, type, role, required) values
  ('mna',  0, 'Producto',                       'string',   'dimension', true),
  ('mna',  1, 'SKU Calii',                      'string',   'id',        true),
  ('mna',  2, 'SKU Proveedor',                  'string',   'id',        false),
  ('mna',  3, 'Código de barras',               'string',   'id',        false),
  ('mna',  4, 'Tiers',                          'string',   'dimension', false),
  ('mna',  5, 'Proveedor',                      'string',   'dimension', true),
  ('mna',  6, 'Kg/Pz',                          'string',   'dimension', true),
  ('mna',  7, 'Source price',                   'float',    'metric',    false),
  ('mna',  8, 'Recibido',                       'float',    'metric',    false),
  ('mna',  9, 'MNA (kg/pz)',                    'float',    'metric',    false),
  ('mna', 10, 'MNA ($)',                        'float',    'metric',    true),
  ('mna', 11, 'MNA (%)',                        'float',    'metric',    true),
  ('mna', 12, 'Inventario',                     'float',    'metric',    true),
  ('mna', 13, '1 en N pedidos',                 'float',    'metric',    false),
  ('mna', 14, 'Out-of-stock (%)',               'float',    'metric',    true),
  ('mna', 15, 'Consumo / día',                  'float',    'metric',    false),
  ('mna', 16, 'Compra deshabilitada',           'bool',     'metric',    false),
  ('mna', 17, 'Disponible en app',              'bool',     'metric',    false),
  ('mna', 18, 'Hubs out of stock',              'int',      'metric',    false),
  ('mna', 19, 'city',                           'string',   'dimension', true),
  ('mna', 20, 'Días de inventario',             'string',   'metric',    false),
  ('mna', 21, 'Represanta X% de merma total',   'float',    'metric',    false)
on conflict do nothing;

-- incidentes columns (5)
insert into app_columns (app_id, position, name, type, role, required) values
  ('incidentes', 0, 'Notas',             'string',   'free_text', false),
  ('incidentes', 1, 'Fecha',             'datetime', 'dimension', true),
  ('incidentes', 2, 'Responsable',       'string',   'dimension', true),
  ('incidentes', 3, 'Operador',          'string',   'dimension', true),
  ('incidentes', 4, 'Tipo de incidente', 'string',   'dimension', true)
on conflict do nothing;

-- desempeno_repartidores columns (30)
insert into app_columns (app_id, position, name, type, role, required) values
  ('desempeno_repartidores',  0, 'driver_id',                      'string',   'id',        true),
  ('desempeno_repartidores',  1, 'driver_name',                    'string',   'dimension', true),
  ('desempeno_repartidores',  2, 'driver_nickname',                'string',   'dimension', false),
  ('desempeno_repartidores',  3, 'hub',                            'string',   'dimension', true),
  ('desempeno_repartidores',  4, 'orders_for_driver_ids',          'list',     'ignored',   false),
  ('desempeno_repartidores',  5, 'orders_data',                    'json',     'ignored',   false),
  ('desempeno_repartidores',  6, 'num_orders',                     'int',      'metric',    true),
  ('desempeno_repartidores',  7, 'num_undelivered_orders',         'int',      'metric',    true),
  ('desempeno_repartidores',  8, 'num_assigned_orders',            'int',      'metric',    true),
  ('desempeno_repartidores',  9, 'num_late_orders',                'int',      'metric',    true),
  ('desempeno_repartidores', 10, 'num_early_orders',               'int',      'metric',    false),
  ('desempeno_repartidores', 11, 'num_admin_incidents',            'int',      'metric',    true),
  ('desempeno_repartidores', 12, 'num_absences',                   'int',      'metric',    true),
  ('desempeno_repartidores', 13, 'num_tardy',                      'int',      'metric',    true),
  ('desempeno_repartidores', 14, 'admin_incidents',                'list',     'ignored',   false),
  ('desempeno_repartidores', 15, 'client_issues_for_driver',       'list',     'free_text', false),
  ('desempeno_repartidores', 16, 'num_orders_with_missing_items',  'int',      'metric',    true),
  ('desempeno_repartidores', 17, 'num_orders_with_partial_missing','int',      'metric',    true),
  ('desempeno_repartidores', 18, 'num_orders_with_full_missing',   'int',      'metric',    true),
  ('desempeno_repartidores', 19, 'num_orders_with_bad_quality',    'int',      'metric',    true),
  ('desempeno_repartidores', 20, 'num_orders_with_incidents',      'int',      'metric',    true),
  ('desempeno_repartidores', 21, 'num_orders_with_three_or_more_wrong','int',  'metric',    false),
  ('desempeno_repartidores', 22, 'total_num_missing_items',        'int',      'metric',    false),
  ('desempeno_repartidores', 23, 'issues_comments',                'list',     'free_text', false),
  ('desempeno_repartidores', 24, 'order_issue_ids',                'list',     'ignored',   false),
  ('desempeno_repartidores', 25, 'num_driver_orders_with_eggs',    'int',      'metric',    false),
  ('desempeno_repartidores', 26, 'num_issues_with_eggs',           'int',      'metric',    false),
  ('desempeno_repartidores', 27, 'km_per_hr',                      'float',    'metric',    false),
  ('desempeno_repartidores', 28, 'total_driving_distance_km',      'float',    'metric',    false),
  ('desempeno_repartidores', 29, 'delivery_rate_computed_at',      'datetime', 'ignored',   false)
on conflict do nothing;

-- ----------------------------------------------------------------------------
-- KPIs — the catalog (parent + breakdown structure from proposal §10.3a)
-- ----------------------------------------------------------------------------
insert into kpis (id, name_es, source_app_id, parent_kpi_id, numerator_field, denominator_field,
                  unit, direction, category, owner_role_id, watched_globally, weight, display_order) values

  -- Productividad
  ('tasa_armado',         'Tasa de armado',          'desempeno_operadores', null,
   'num_skus_per_hour_assembly_rate', null, 'rate',  'higher_is_better', 'productividad',
   'aux_turno_matutino', true, 5, 10),

  ('pct_armado_tardio',   '% armado tardío',         'desempeno_operadores', null,
   'percent_assembled_late', null, 'pct',  'lower_is_better', 'productividad',
   'aux_turno_matutino', false, 3, 20),

  -- Inventario / MNA
  ('mna_pct',             'MNA (%)',                 'mna', null,
   'MNA ($)', 'Recibido', 'pct', 'lower_is_better', 'inventario',
   'aux_inventarios', true, 5, 30),

  ('mna_graneles_pct',    'MNA Graneles (%)',        'mna', 'mna_pct',
   null, null, 'pct', 'lower_is_better', 'inventario',
   'aux_inventarios', false, 4, 31),

  ('mna_carnes_pct',      'MNA Carnes (%)',          'mna', 'mna_pct',
   null, null, 'pct', 'lower_is_better', 'inventario',
   'aux_inventarios', false, 4, 32),

  ('mna_fyv_pct',         'MNA FyV (%)',             'mna', 'mna_pct',
   null, null, 'pct', 'lower_is_better', 'inventario',
   'aux_calidad', false, 4, 33),

  -- Faltantes armador (pre-entrega)
  ('faltantes_armador_pct','Faltantes armador (%)', 'faltantes_armador', null,
   null, 'num_assembled', 'pct', 'lower_is_better', 'calidad',
   'aux_turno_matutino', true, 5, 40),

  -- Incidentes manuales (de cliente) — parent + breakdown
  ('incidentes_manuales_pct', 'Incidentes manuales (%)', 'desempeno_operadores', null,
   'num_orders_with_incidents', 'num_assembled', 'pct', 'lower_is_better', 'calidad',
   'aux_turno_matutino', true, 5, 50),

  ('incidentes_calidad_pct',  'Calidad (%)',          'desempeno_operadores', 'incidentes_manuales_pct',
   'num_orders_with_bad_quality', 'num_assembled', 'pct', 'lower_is_better', 'calidad',
   'aux_calidad', false, 4, 51),

  ('incidentes_faltantes_pct','Faltantes incidentes (%)','desempeno_operadores', 'incidentes_manuales_pct',
   'num_orders_with_missing_items', 'num_assembled', 'pct', 'lower_is_better', 'calidad',
   'aux_inventarios', false, 4, 52),

  ('incidentes_faltantes_completos_pct','Faltantes completos (%)','desempeno_operadores', 'incidentes_faltantes_pct',
   'num_orders_with_full_missing', 'num_assembled', 'pct', 'lower_is_better', 'calidad',
   'aux_inventarios', false, 3, 53),

  ('incidentes_faltantes_parciales_pct','Faltantes parciales (%)','desempeno_operadores', 'incidentes_faltantes_pct',
   'num_orders_with_partial_missing', 'num_assembled', 'pct', 'lower_is_better', 'calidad',
   'aux_turno_matutino', false, 3, 54),

  -- Logística reparto
  ('pct_tardias_reparto', '% entregas tardías',      'desempeno_repartidores', null,
   'num_late_orders', 'num_orders', 'pct', 'lower_is_better', 'logistica',
   'aux_turno_matutino', true, 5, 60),

  ('pct_undelivered',     '% entregas no realizadas','desempeno_repartidores', null,
   'num_undelivered_orders', 'num_assigned_orders', 'pct', 'lower_is_better', 'logistica',
   'aux_turno_matutino', false, 3, 61),

  ('eggs_issue_rate',     'Issues con huevos (%)',   'desempeno_repartidores', null,
   'num_issues_with_eggs', 'num_driver_orders_with_eggs', 'pct', 'lower_is_better', 'calidad',
   'aux_turno_matutino', false, 2, 62),

  -- Calidad — derived "entregas erróneas" KPI (count, classified from Notas)
  ('entregas_erroneas',   'Entregas erróneas (count)','incidentes', null,
   null, null, 'count', 'lower_is_better', 'calidad',
   'aux_turno_matutino', true, 5, 70)
on conflict (id) do nothing;

-- ----------------------------------------------------------------------------
-- Behavior rules (§11.7) — into the AI's system prompt
-- ----------------------------------------------------------------------------
insert into behavior_rules (rule_text, rationale, display_order, prompt_version_added) values
  ('No actuar sobre operadores con <3 semanas de tenencia salvo z-score ≥ 5σ.',
   'Gente nueva tiene ruido alto; recomendar acción puede ser injusto.',
   10, 1),

  ('No repetir el mismo top-3 dos semanas seguidas — si persiste, escalar como "3ª semana consecutiva — escalamiento estructural".',
   'Evita repetición sin valor; promueve cuando el patrón se vuelve crónico.',
   20, 1),

  ('Headlines auto-contenidos: nombrar KPI, sujeto, magnitud y peer group con scope explícito.',
   'Headlines ambiguos no son accionables.',
   30, 1),

  ('Comparaciones de hubs ponderar más same-city que cross-city. MTY vs GDL no son peers naturales (diferente cadena de suministro).',
   'GDL/CDMX se reabastecen 1× por semana; MTY 2× por día.',
   40, 1),

  ('Armadores no se segmentan por subdivisión. Peer-grouping por hub → ciudad → global.',
   'Cada picker arma pedidos de las 3 categorías; subdivisión no es peer key.',
   50, 1),

  ('Lenguaje: español neutro, terminología interna (MH, armador, repartidor, MNA, FyV, MA, ventana, faltante, depuración).',
   'Coincide con el vocabulario operacional.',
   60, 1),

  ('Respeta scope cross-team. Recomendaciones primarias sólo para roles de Operaciones. Hallazgos cross-team se rotulan "Flag a [equipo]".',
   'Operaciones no negocia con proveedores ni construye solicitudes al CH.',
   70, 1),

  ('Citar la fuente de datos en cada insight (archivo CSV, semanas/filas, paso de procesamiento).',
   'El usuario debe poder verificar sin pedir permiso.',
   80, 1),

  ('Semana operativa: viernes a jueves. "Esta semana" = semana vie-jue más recientemente subida.',
   'Lunes-domingo no es la semana operativa de Calii.',
   90, 1)
on conflict do nothing;

-- ----------------------------------------------------------------------------
-- Scope rules (§12.3) — flag-to-team rules
-- ----------------------------------------------------------------------------
insert into scope_rules (trigger_text, target_team_id, flag_label_es, example_good, example_bad, prompt_version_added) values
  ('supplier negotiations / renegotiate tier / vendor returns',
   'compras', 'Flag a Compras',
   'Flag a Compras: SSQ938 (Salsa Pa'' Todo) lleva 4 sem concentrando 11% de la MNA Zapopan; candidato a renegociar tier o devolución.',
   'Negociar con Salsa Pa'' Todo cambio de tier.',
   1),

  ('build / adjust solicitud al CH / next supply order',
   'compras', 'Flag a Compras',
   'Flag a Compras: Reducir Crackers Susalia 144g en próximo abasto del jue 30 abr (30 días de inventario actual + 38% MNA contribución).',
   'Ajustar la solicitud al CH para reducir Crackers Susalia.',
   1),

  ('tier changes / disable purchase / sku activation',
   'compras', 'Flag a Compras',
   'Flag a Compras: 8 SKUs de Carnes con >30 días de inventario — candidatos a ajuste de tier.',
   'Bajar tier de 8 SKUs de Carnes.',
   1),

  ('catalog changes / enable-disable SKU in app / pricing',
   'comercial', 'Flag a Comercial',
   'Flag a Comercial: SKU X candidato a desactivar en catálogo por baja rotación.',
   'Desactivar SKU X en la app.',
   1),

  ('app changes / integrations / scanner issues',
   'tecnologia', 'Flag a Tecnología',
   'Flag a Tecnología: 12% de armadores reportan errores de escaneo en codes de Crackers Susalia — revisar barcode parsing.',
   'Arreglar el bug de escaneo.',
   1)
on conflict do nothing;

-- ----------------------------------------------------------------------------
-- Headline examples — few-shot good/bad for the AI
-- ----------------------------------------------------------------------------
insert into headline_examples (kind, text_es, reasoning, prompt_version_added) values
  ('good',
   'Tasa de armado de Miguel A. Escobedo (MH Guadalupe): 78 SKUs/hr — 26% debajo del promedio de armadores en MTY (105 SKUs/hr), 3ª semana consecutiva',
   'Nombra KPI, sujeto, magnitud absoluta y peer group con scope explícito. Adicionalmente nota la recurrencia (3ª sem).',
   1),

  ('bad',
   'Miguel sigue 26% por debajo del promedio de Graneles',
   'No nombra el KPI. Peer group inválido (los pickers no se segmentan por subdivisión). Magnitud ambigua sin valor absoluto.',
   1),

  ('good',
   'MNA de abarrotes en MH Zapopan creció 38% WoW; sólo 5 días hasta el siguiente abasto desde CH',
   'Nombra KPI con subdivisión, scope, magnitud relativa, y contexto urgente (cadencia de reabasto).',
   1),

  ('bad',
   'MNA subió mucho en GDL',
   'Sin magnitud, sin subdivisión, sin contexto temporal.',
   1)
on conflict do nothing;

-- ----------------------------------------------------------------------------
-- Operating context sections (§11) — markdown editable in Configuración
-- ----------------------------------------------------------------------------
insert into context_sections (id, display_order, title_es, body_md, updated_by) values
  ('overview', 10, 'Calii — qué hace',
'Calii es una empresa de entrega de supermercado a domicilio en México, operando en 4 ciudades: Monterrey (4 MHs + 1 CH), Saltillo (1 MH), Guadalajara (1 MH), CDMX (1 MH). El modelo central es entrega rápida — ventana de 2 horas — con armado y last-mile entregado por personal propio.

Tres categorías: Graneles y abarrotes (seco), Carnes (refrigerados/congelados), Frutas y verduras (fresco).',
   'jose.romero@calii.com'),

  ('supply_chain', 20, 'Cadena de suministro por ciudad',
'MTY (4 MHs): 2 abastos diarios desde CH — AM abarrotes, PM FyV (comprada en MA) + carnes.
Saltillo (1 MH): 1 abasto diario desde CH (las 3 categorías consolidadas).
GDL (1 MH) y CDMX (1 MH): 1 abasto semanal desde CH (sólo abarrotes y carnes); FyV se compra diaria en MA local.

**Implicación:** OOS o MNA en abarrotes/carnes en GDL/CDMX es mucho más urgente que en MTY — no hay reabasto rápido.',
   'jose.romero@calii.com'),

  ('roles', 30, 'Estructura del MH y roles',
'Coordinador (1) · Aux. inventarios (Graneles + Carnes) · Aux. calidad (FyV) · Aux. turno matutino · Aux. turno vespertino · Armadores · Repartidores.

**Armadores: NO se segmentan por subdivisión.** Cada picker arma pedidos que incluyen las 3 categorías. Subdivisión sí aplica a SKUs en MNA y al área de enfoque de cada auxiliar.

3PL: introducido hace ~3 sem, <10% de entregas. No aparece en `desempeno_repartidores`.',
   'jose.romero@calii.com'),

  ('cross_team', 40, 'Estructura cross-team — Ops vs Compras vs Comercial',
'**Operaciones (esta app):** recepciones, armado, entrega, depuración MNA, asistencia, calidad inbound del MH, inventario del MH.
**Compras (CH):** construcción de solicitud al CH, cantidades, tiers, negociación con proveedores, devoluciones, deshabilitar compra.
**Comercial:** catálogo en app, precios, promociones, ventana de disponibilidad por SKU.
**Tecnología:** app de armado, integraciones, infraestructura.

Recomendaciones primarias deben ser ejecutables por Operaciones. Hallazgos cross-team se rotulan **"Flag a [equipo]"**, no como acciones de Ops.',
   'jose.romero@calii.com'),

  ('metric_nuances', 50, 'Métricas con matices',
'**Tasa de armado:** cuenta desde asignación, no desde el inicio físico del armado. Idle alto + tasa baja = problema de arranque, no de velocidad.

**Tardías reparto:** contrastar con km/hr y % armado tardío para diagnosticar fault.

**Undelivered:** reprogramado/cancelado al EOD. Outlier vs peers usualmente = protocolo no cumplido (10 min + 3 llamadas).

**Faltantes:** tres causas — error de inventario, mala calidad, no localizado. Cada causa rutea a un rol distinto.',
   'jose.romero@calii.com'),

  ('week_definition', 60, 'Definición de semana operativa',
'La semana corre de **viernes a jueves** (no lunes a domingo).

Cadencia de uploads: cada viernes en la mañana, Jose descarga de Retool los datos cubriendo el viernes-anterior hasta el jueves-de-ayer. El `week_start` en la base es ese viernes; el label "Sem del vie DD MMM — jue DD MMM".

"Esta semana" siempre se refiere a la semana vie-jue más recientemente subida. La regeneración automática de insights se programa los viernes después del último upload del día.',
   'jose.romero@calii.com')
on conflict (id) do nothing;

commit;

-- ===== 20260427000004_storage_bucket.sql =====
begin;
-- ============================================================================
-- Migration 004: Storage bucket for raw CSV uploads
-- Files are stored as: <app_id>/<week_start>/<city|hub|'total'>-<timestamp>.csv
-- Private bucket — only the service role key can read; UI never reads files
-- directly, only the parsed rows from upload_rows.
-- ============================================================================

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'uploads',
  'uploads',
  false,
  20 * 1024 * 1024,                            -- 20 MB cap matches Next bodySizeLimit
  array['text/csv', 'text/plain', 'application/vnd.ms-excel']
)
on conflict (id) do nothing;

-- RLS: only authenticated users can upload (auth = single user for now).
-- Reading raw files goes through the service role; UI never needs direct access.
-- Note: Postgres does NOT support `CREATE POLICY IF NOT EXISTS`, so we drop-then-create
-- to keep the migration idempotent.
drop policy if exists "Authenticated upload" on storage.objects;
create policy "Authenticated upload"
  on storage.objects for insert
  to authenticated
  with check (bucket_id = 'uploads');

drop policy if exists "Owner reads own files" on storage.objects;
create policy "Owner reads own files"
  on storage.objects for select
  to authenticated
  using (bucket_id = 'uploads' and owner = auth.uid());

commit;

-- ===== 20260427000005_rls.sql =====
begin;
-- ============================================================================
-- Migration 005: Row Level Security
-- Single-user app: all authenticated users can read everything; writes
-- happen via service role (which bypasses RLS) from server-side route handlers.
-- ============================================================================

-- Enable RLS on every table
alter table subdivisions             enable row level security;
alter table hubs                     enable row level security;
alter table hub_roles                enable row level security;
alter table teams                    enable row level security;
alter table apps                     enable row level security;
alter table app_columns              enable row level security;
alter table kpis                     enable row level security;
alter table kpi_targets              enable row level security;
alter table behavior_rules           enable row level security;
alter table scope_rules              enable row level security;
alter table headline_examples        enable row level security;
alter table context_sections         enable row level security;
alter table prompt_versions          enable row level security;
alter table driver_exclusion_patterns enable row level security;
alter table audit_log                enable row level security;
alter table uploads                  enable row level security;
alter table upload_rows              enable row level security;
alter table kpi_snapshots            enable row level security;
alter table peer_comparisons         enable row level security;
alter table ai_insights              enable row level security;
alter table insight_feedback         enable row level security;
alter table annotations              enable row level security;
alter table saved_views              enable row level security;

-- Authenticated read policies on every table
do $$
declare
  t text;
begin
  for t in
    select unnest(array[
      'subdivisions','hubs','hub_roles','teams','apps','app_columns',
      'kpis','kpi_targets','behavior_rules','scope_rules','headline_examples',
      'context_sections','prompt_versions','driver_exclusion_patterns','audit_log',
      'uploads','upload_rows','kpi_snapshots','peer_comparisons',
      'ai_insights','insight_feedback','annotations','saved_views'
    ])
  loop
    execute format(
      'create policy "auth_read_%s" on %I for select to authenticated using (true)',
      t, t
    );
  end loop;
end $$;

-- Authenticated users can insert insight feedback (the only client-side write path)
create policy "auth_insert_insight_feedback"
  on insight_feedback for insert
  to authenticated
  with check (true);

-- Note: All other writes (uploads, snapshots, ai_insights, audit_log, registry edits)
-- go through createAdminSupabase() which uses the service-role key and bypasses RLS.
-- This is intentional: server-side validation gates every mutation.

commit;

-- ===== 20260506000001_faltantes_armador_hub_pct.sql =====
begin;
-- ============================================================================
-- Migration: Faltantes armador hub % upload types + subcategory KPIs
--
-- Replaces the computed hub-level faltantes % with direct Retool exports.
-- Adds 3 subcategory KPIs (FyV / Carnes / Graneles) whose tile flips show
-- top SKUs by count from the existing breakdown upload.
-- ============================================================================

-- Rename existing breakdown app so the upload page label is clear
UPDATE apps SET name_es = 'Faltantes Armador · Todos (breakdown)' WHERE id = 'faltantes_armador';

-- 4 new apps — one per hub % export from Retool (all identical column schema)
INSERT INTO apps (id, name_es, scope, expected_files_per_week, description) VALUES
  ('faltantes_hub_general_pct',  'Faltantes Armador · % General',             'total', 1, 'Hub-level % general exportado de Retool'),
  ('faltantes_hub_fyv_pct',      'Faltantes Armador · % FyV',                 'total', 1, 'Hub-level % FyV exportado de Retool'),
  ('faltantes_hub_carnes_pct',   'Faltantes Armador · % Carnes',              'total', 1, 'Hub-level % Carnes exportado de Retool'),
  ('faltantes_hub_graneles_pct', 'Faltantes Armador · % Graneles y Abarrotes','total', 1, 'Hub-level % Graneles exportado de Retool')
ON CONFLICT (id) DO NOTHING;

-- Column schemas — same format for all 4 hub % apps
INSERT INTO app_columns (app_id, position, name, type, role, required) VALUES
  ('faltantes_hub_general_pct',  0, 'Geofence ID',          'int',   'ignored',   false),
  ('faltantes_hub_general_pct',  1, 'Hub',                  'string','dimension', true),
  ('faltantes_hub_general_pct',  2, 'Ciudad',               'string','dimension', true),
  ('faltantes_hub_general_pct',  3, 'Faltante armador (%)', 'float', 'metric',    true),

  ('faltantes_hub_fyv_pct',      0, 'Geofence ID',          'int',   'ignored',   false),
  ('faltantes_hub_fyv_pct',      1, 'Hub',                  'string','dimension', true),
  ('faltantes_hub_fyv_pct',      2, 'Ciudad',               'string','dimension', true),
  ('faltantes_hub_fyv_pct',      3, 'Faltante armador (%)', 'float', 'metric',    true),

  ('faltantes_hub_carnes_pct',   0, 'Geofence ID',          'int',   'ignored',   false),
  ('faltantes_hub_carnes_pct',   1, 'Hub',                  'string','dimension', true),
  ('faltantes_hub_carnes_pct',   2, 'Ciudad',               'string','dimension', true),
  ('faltantes_hub_carnes_pct',   3, 'Faltante armador (%)', 'float', 'metric',    true),

  ('faltantes_hub_graneles_pct', 0, 'Geofence ID',          'int',   'ignored',   false),
  ('faltantes_hub_graneles_pct', 1, 'Hub',                  'string','dimension', true),
  ('faltantes_hub_graneles_pct', 2, 'Ciudad',               'string','dimension', true),
  ('faltantes_hub_graneles_pct', 3, 'Faltante armador (%)', 'float', 'metric',    true)
ON CONFLICT DO NOTHING;

-- Update existing KPI: source is now the hub % file, not the event log
UPDATE kpis
SET source_app_id    = 'faltantes_hub_general_pct',
    denominator_field = null
WHERE id = 'faltantes_armador_pct';

-- 3 new subcategory KPIs — hub % read directly, tile flip shows SKU ranking
INSERT INTO kpis (id, name_es, source_app_id, parent_kpi_id, numerator_field, denominator_field,
                  unit, direction, category, owner_role_id, watched_globally, weight, display_order)
VALUES
  ('faltantes_fyv_pct',      'Faltantes FyV (%)',             'faltantes_hub_fyv_pct',      'faltantes_armador_pct', null, null, 'pct', 'lower_is_better', 'calidad', 'aux_turno_matutino', false, 4, 41),
  ('faltantes_carnes_pct',   'Faltantes Carnes (%)',          'faltantes_hub_carnes_pct',   'faltantes_armador_pct', null, null, 'pct', 'lower_is_better', 'calidad', 'aux_turno_matutino', false, 4, 42),
  ('faltantes_graneles_pct', 'Faltantes Graneles y Aba. (%)', 'faltantes_hub_graneles_pct', 'faltantes_armador_pct', null, null, 'pct', 'lower_is_better', 'calidad', 'aux_turno_matutino', false, 4, 43)
ON CONFLICT (id) DO NOTHING;

commit;

-- ===== 20260511000001_count_kpis.sql =====
begin;
-- ============================================================================
-- Migration 006: Count KPIs for the report generator
--
-- pedidos_armados : raw order count per assembler — provides denominator
--                   context so the report can say "X% en Y pedidos".
--
-- retardos_count  : count of times a repartidor arrived late to work
--                   (num_tardy). Distinct from entregas tardías (pct_tardias_reparto),
--                   which measures delivery-window performance. Shown as count
--                   in the Retardos section of the weekly report.
-- ============================================================================

insert into kpis (
  id, name_es, source_app_id, parent_kpi_id,
  numerator_field, denominator_field,
  unit, direction, category,
  owner_role_id, watched_globally, weight, display_order
) values
  -- Order count per assembler (context for incidentes % interpretation)
  (
    'pedidos_armados', 'Pedidos armados',
    'desempeno_operadores', null,
    'num_assembled', null,
    'count', 'higher_is_better', 'productividad',
    'aux_turno_matutino', false, 1, 9
  ),

  -- Times late to work per driver (NOT late deliveries — that is pct_tardias_reparto)
  (
    'retardos_count', 'Retardos (conteo)',
    'desempeno_repartidores', null,
    'num_tardy', null,
    'count', 'lower_is_better', 'logistica',
    'aux_turno_matutino', false, 1, 59
  )
on conflict (id) do nothing;

commit;

-- ===== 20260717000001_kpi_targets.sql =====
begin;
-- ============================================================================
-- Migration: Configurable KPI targets (global + per-hub)
--
-- Adds the real kpi_targets table so umbrales (report flagging + dashboard
-- reference lines) become editable from /config instead of hardcoded in
-- components/GenerarReporte.tsx (ASSEMBLER_KPI_DEFS / DRIVER_KPI_DEFS).
--
-- Precedence when resolving a target for (kpi_id, hub_id):
--   hub-specific row  >  global row  >  code default (row absent entirely)
--
-- Values are stored in DISPLAY units (e.g. 90 for tasa_armado, 6 for a 6%
-- threshold) — NOT the 0-1 fraction used in kpi_snapshots/peer_comparisons.
-- Conversion happens in exactly one place (resolveTarget / isBelowTarget /
-- meetsTarget helpers, added to app/(app)/historicos/_shared.ts in a
-- follow-up step) — do not store fractions here.
--
-- Optional targets: KPIs that today flag on "outlier > 2x hub mean"
-- (faltantes_armador_pct, pct_tardias_reparto, pct_undelivered) are NOT
-- seeded below. Absence of a row means "keep the existing outlier
-- behavior" — this is also why a cleared /config input DELETEs the row
-- rather than writing a null value into it.
--
-- See CONFIGURABLE_KPI_TARGETS.md §2-3 for the full design rationale.
--
-- ----------------------------------------------------------------------------
-- Replaces the original kpi_targets table (registry_schema migration,
-- 20260427000001). That table was created speculatively and never wired up
-- anywhere — grepped the whole app, zero references outside migrations, no
-- seeded rows. Its shape doesn't match this design (no `comparator`, no
-- `unit` snapshot, no `active`/`updated_by`, and its plain
-- `unique(kpi_id, scope, scope_value)` has the exact NULL-in-UNIQUE footgun
-- (HANDOFF §5/§12) this migration's partial indexes fix). Safe to drop and
-- recreate since it holds no data.
-- ----------------------------------------------------------------------------
drop table if exists kpi_targets;
drop type if exists target_scope;

create table kpi_targets (
  id           uuid primary key default gen_random_uuid(),
  kpi_id       text not null references kpis(id) on delete cascade,
  scope_level  text not null check (scope_level in ('global', 'hub')),
  scope_key    text,                       -- null when global; hub_id when hub-scoped
  target_value numeric not null,           -- DISPLAY units (see header note)
  comparator   text not null check (comparator in ('gte', 'lte', 'gt', 'lt')),
  unit         text not null,              -- snapshot of kpis.unit at write time
  active       boolean not null default true,
  updated_by   text,                       -- email
  updated_at   timestamptz not null default now(),
  unique (kpi_id, scope_level, scope_key)
);

-- The unique() above does NOT stop duplicate global rows — Postgres treats
-- NULL as distinct from NULL in a UNIQUE constraint, and scope_key is NULL
-- for every global row (same NULL-in-UNIQUE class as the upload dedup bug,
-- HANDOFF §5/§12). Partial unique indexes close the gap; the write API
-- (Step 4) must upsert against these, not a plain onConflict tuple.
create unique index kpi_targets_global_uniq
  on kpi_targets (kpi_id) where scope_level = 'global';

create unique index kpi_targets_hub_uniq
  on kpi_targets (kpi_id, scope_key) where scope_level = 'hub';

create index kpi_targets_kpi_id_idx on kpi_targets (kpi_id);

-- ----------------------------------------------------------------------------
-- RLS — same pattern as every other registry table (20260427000005_rls.sql):
-- authenticated read-all, writes go through the service-role key server-side.
-- ----------------------------------------------------------------------------
alter table kpi_targets enable row level security;

create policy "auth_read_kpi_targets"
  on kpi_targets for select
  to authenticated
  using (true);

-- ----------------------------------------------------------------------------
-- Seed: one global row per KPI that currently has a hardcoded numeric
-- threshold in components/GenerarReporte.tsx (ASSEMBLER_KPI_DEFS). Values
-- and comparator direction match existing behavior exactly so nothing
-- changes on day one — this is what makes Step 1 a no-op until the resolver
-- (Step 2) and its call sites (Steps 5-6) are wired in.
--
-- KPIs that flag on "outlier > 2x hub mean" today (faltantes_armador_pct,
-- pct_tardias_reparto, pct_undelivered) are intentionally left unseeded —
-- see header note.
--
-- comparator = the "meets target" (good) condition, defaulted from each
-- KPI's *effective* direction (the code override for tasa_armado, per
-- HANDOFF §12 — not raw kpis.direction, which may say lower_is_better).
--   higher_is_better -> gte   (meets target when value >= target_value)
--   lower_is_better  -> lte   (meets target when value <= target_value)
--
-- tasa_armado: effectiveHigherIsBetter override (GenerarReporte.tsx) — NOT
-- raw kpis.direction, which may still say lower_is_better (HANDOFF §12).
-- Current hardcoded threshold: 90, flagged when value <= 90.
--
-- incidentes_manuales_pct + 4 sub-metrics: lower_is_better. Current
-- hardcoded thresholds: 0.06 / 0.04 stored as 0-1 fractions in
-- ASSEMBLER_KPI_DEFS — here expressed as display-unit percentages (6 / 4).
-- ----------------------------------------------------------------------------
insert into kpi_targets (kpi_id, scope_level, scope_key, target_value, comparator, unit, updated_by)
values
  ('tasa_armado',                        'global', null, 90, 'gte', 'rate', 'jose.romero@calii.com'),
  ('incidentes_manuales_pct',            'global', null, 6,  'lte', 'pct',  'jose.romero@calii.com'),
  ('incidentes_calidad_pct',             'global', null, 4,  'lte', 'pct',  'jose.romero@calii.com'),
  ('incidentes_faltantes_pct',           'global', null, 4,  'lte', 'pct',  'jose.romero@calii.com'),
  ('incidentes_faltantes_parciales_pct', 'global', null, 4,  'lte', 'pct',  'jose.romero@calii.com'),
  ('incidentes_faltantes_completos_pct', 'global', null, 4,  'lte', 'pct',  'jose.romero@calii.com')
on conflict (kpi_id) where (scope_level = 'global') do nothing;

commit;

-- ===== 20260731000001_kpi_unit_currency_avg.sql =====
begin;
-- ============================================================================
-- Migration: add 'currency_avg' to kpi_unit
--
-- AOV-style KPIs are an average, not a total — 'currency' would make city/
-- global scope SUM the hub averages (wrong); 'rate' computes correctly but
-- formatValue renders it unformatted. currency_avg gets its own migration
-- file because Postgres refuses to use a new enum value inside the same
-- transaction that adds it.
-- ============================================================================

ALTER TYPE kpi_unit ADD VALUE IF NOT EXISTS 'currency_avg';

commit;

-- ===== 20260731000002_resumen_operativo.sql =====
begin;
-- ============================================================================
-- Migration: "Resumen operativo" — hub-level weekly Retool rollup
--
-- New app (resumen_operativo, per_city, 4 files/week), its 20-column schema,
-- and 8 new KPIs (category = 'operacion' — the routing key the frontend uses
-- to keep these out of Por Hub tiles / Comparativa / the coordinator report
-- until the filter-only commit + this migration have both landed — see
-- PLAN_RESUMEN_OPERATIVO.md §5 / §9a).
--
-- Explicit column lists throughout: production `apps` has group_id /
-- group_label_es columns that exist in no local migration file (the
-- migrations folder has drifted from production) — do not use `insert into
-- apps default values` or a bare column-less insert here.
--
-- Depends on 20260731000001_kpi_unit_currency_avg.sql having been run first
-- (own transaction) so 'currency_avg' is a committed enum value before this
-- file's kpis insert can use it.
-- ============================================================================

INSERT INTO apps (id, name_es, scope, expected_files_per_week, description) VALUES
  ('resumen_operativo', 'Resumen operativo semanal', 'per_city', 4, 'Rollup hub-level semanal exportado de Retool')
ON CONFLICT (id) DO NOTHING;

-- app_columns — all 20 CSV columns, exact header strings (accents + spaces
-- matter — coerceRows matches on literal header string). Every metric is
-- required:false — MH San Pedro ships the literal string 'NaN' in several
-- columns, and validate.ts only counts NaN as a type_mismatch for required
-- numeric columns (>5% hard-fails the whole upload). Only Hub is required.
INSERT INTO app_columns (app_id, position, name, type, role, required) VALUES
  ('resumen_operativo',  0, 'Hub',                                       'string',   'dimension', true),
  ('resumen_operativo',  1, 'Pedidos (#)',                                'int',      'metric',    false),
  ('resumen_operativo',  2, 'Pendiente entrega (#)',                      'int',      'metric',    false),
  ('resumen_operativo',  3, 'Armadores (#)',                              'int',      'metric',    false),
  ('resumen_operativo',  4, 'Pedidos con faltantes armador (%)',          'float',    'metric',    false),
  ('resumen_operativo',  5, 'Retrasos armado (%)',                        'float',    'metric',    false),
  ('resumen_operativo',  6, 'Nro. de pedidos / armador / día',            'float',    'metric',    false),
  ('resumen_operativo',  7, 'Comienzo armado',                            'datetime', 'ignored',   false),
  ('resumen_operativo',  8, 'Finalización armado',                        'datetime', 'ignored',   false),
  ('resumen_operativo',  9, 'Pendiente armado (#)',                       'int',      'metric',    false),
  ('resumen_operativo', 10, 'Repartidores (#)',                           'int',      'metric',    false),
  ('resumen_operativo', 11, 'Retrasos entrega (%)',                       'float',    'metric',    false),
  ('resumen_operativo', 12, 'Nro. de entregas / repartidor / día',        'float',    'metric',    false),
  ('resumen_operativo', 13, 'Comienzo entregas',                          'datetime', 'ignored',   false),
  ('resumen_operativo', 14, 'Finalización entregas',                      'datetime', 'ignored',   false),
  ('resumen_operativo', 15, 'Pedidos con incidentes clientes (%)',        'float',    'metric',    false),
  ('resumen_operativo', 16, 'Pedidos con mala calidad (%)',                'float',    'metric',    false),
  ('resumen_operativo', 17, 'Pedidos con faltantes cliente (%)',          'float',    'metric',    false),
  ('resumen_operativo', 18, 'AOV',                                        'float',    'metric',    false),
  ('resumen_operativo', 19, 'Entregas fallidas (%)',                      'float',    'metric',    false)
ON CONFLICT DO NOTHING;

-- kpis — 8 rows, all category='operacion' (the isResumenKpi routing key).
-- numerator_field/denominator_field are null: values are computed by the
-- dedicated extractResumenOperativoValues extractor (lib/kpi-compute.ts),
-- not the generic numerator_field/denominator_field CSV-lookup path used by
-- desempeno_operadores/desempeno_repartidores KPIs. Same pattern as
-- faltantes_armador_pct (direct-read KPI, no CSV field shorthand).
-- owner_role_id left null — these are hub-wide volume/staffing facts, not
-- owned by a single role. weight=3 (kpis_weight_check requires 1-5).
INSERT INTO kpis (id, name_es, source_app_id, parent_kpi_id, numerator_field, denominator_field,
                  unit, direction, category, owner_role_id, watched_globally, weight, active, display_order) VALUES
  ('pedidos_hub',                 'Pedidos (#)',                   'resumen_operativo', null, null, null, 'count',        'higher_is_better', 'operacion', null, false, 3, true, 200),
  ('pedidos_entregados',          'Pedidos entregados (#)',        'resumen_operativo', null, null, null, 'count',        'higher_is_better', 'operacion', null, false, 3, true, 201),
  ('aov_mxn',                     'AOV',                           'resumen_operativo', null, null, null, 'currency_avg', 'higher_is_better', 'operacion', null, false, 3, true, 202),
  ('ingresos_hub',                'Ingresos estimados',            'resumen_operativo', null, null, null, 'currency',     'higher_is_better', 'operacion', null, false, 3, true, 203),
  ('pedidos_por_armador_dia',     'Pedidos / armador / día',       'resumen_operativo', null, null, null, 'rate',         'higher_is_better', 'operacion', null, false, 3, true, 204),
  ('entregas_por_repartidor_dia', 'Entregas / repartidor / día',   'resumen_operativo', null, null, null, 'rate',         'higher_is_better', 'operacion', null, false, 3, true, 205),
  ('armadores_activos',           'Armadores (#)',                 'resumen_operativo', null, null, null, 'count',        'higher_is_better', 'operacion', null, false, 3, true, 206),
  ('repartidores_activos',        'Repartidores (#)',              'resumen_operativo', null, null, null, 'count',        'higher_is_better', 'operacion', null, false, 3, true, 207)
ON CONFLICT (id) DO NOTHING;

commit;

-- ===== 20260819000001_person_tenure.sql =====
begin;
-- Modo Entrenamiento — session 14, slice 2.
-- Derived tenure ledger. See PLAN_MODO_ENTRENAMIENTO.md §2.1 for full design.
--
-- No nullable column participates in the primary key, so a plain
-- upsert(onConflict: 'person_key,role') from lib/tenure.ts is safe here —
-- unlike kpi_targets (see HANDOFF §12's NULL-in-UNIQUE footgun).
create table if not exists person_tenure (
  person_key        text not null,          -- operator_id / driver_id — the stable identity
  role              text not null check (role in ('armador','repartidor')),
  first_seen_week   date not null,          -- Friday week_start of first appearance
  last_seen_week    date not null,
  weeks_seen        int  not null default 1,-- distinct weeks they actually appear (diagnostic)
  seen_weeks        date[] not null default '{}',  -- every week they appear — drives re-entry detection
  display_names     text[] not null default '{}',  -- every distinct name seen for this id, most recent first
  hub_id_first      text,
  hub_id_last       text,
  city_last         text,
  confidence        text not null default 'high'
                    check (confidence in ('high','low')),
  confidence_reason text,                   -- 'data_horizon' | 'missing_prior_week' | null
  source            text not null default 'derived'
                    check (source in ('derived','manual')),
  updated_at        timestamptz not null default now(),
  primary key (person_key, role)
);

create index if not exists person_tenure_role_first_seen
  on person_tenure (role, first_seen_week desc);

commit;

-- ===== 20260819000002_kpi_ramp_targets.sql =====
begin;
-- Modo Entrenamiento — session 14, slice 3.
-- Ramp targets for trainees. See PLAN_MODO_ENTRENAMIENTO.md §2.2/§2.3.
--
-- unique (kpi_id, role, week_number) is safe here — no nullable column
-- participates, so a plain upsert(onConflict: 'kpi_id,role,week_number')
-- from /api/ramp-targets is fine. Do NOT cargo-cult the delete-then-insert
-- pattern from /api/kpi-targets — that one exists because kpi_targets'
-- unique key includes a nullable scope_key (NULL != NULL in Postgres
-- unique indexes, see HANDOFF §12). This table has no such column.
create table if not exists kpi_ramp_targets (
  id            uuid primary key default gen_random_uuid(),
  kpi_id        text not null references kpis(id) on delete cascade,
  role          text not null check (role in ('armador','repartidor')),
  week_number   int  not null check (week_number between 1 and 52),
  target_value  numeric not null,      -- "mínimo" — DISPLAY units. THIS is what flags.
  stretch_value numeric,               -- "esperado" — DISPLAY units. Display only, never flags.
  comparator    text not null check (comparator in ('gte','lte','gt','lt')),
  unit          text not null,          -- snapshot of kpis.unit
  active        boolean not null default true,
  updated_by    text,
  updated_at    timestamptz not null default now(),
  unique (kpi_id, role, week_number)
);

-- Seed — armador / tasa_armado only. No repartidor rows: drivers are
-- label-only in this build (resolvePersonTarget finding no ramp row for a
-- role is a normal, expected path, not an error).
--
-- Week 10's mínimo (100) equals the veteran target, so week 10 is
-- functionally graduation — the row exists so the (S10) badge and the
-- "meta S10: 100" line still render. Esperado for week 10 is displayed as
-- "100+" by the UI, not stored as a value above 100.
insert into kpi_ramp_targets (kpi_id, role, week_number, target_value, stretch_value, comparator, unit)
values
  ('tasa_armado','armador', 1,  50,  55, 'gte', 'rate'),
  ('tasa_armado','armador', 2,  60,  65, 'gte', 'rate'),
  ('tasa_armado','armador', 3,  65,  70, 'gte', 'rate'),
  ('tasa_armado','armador', 4,  70,  75, 'gte', 'rate'),
  ('tasa_armado','armador', 5,  75,  80, 'gte', 'rate'),
  ('tasa_armado','armador', 6,  80,  85, 'gte', 'rate'),
  ('tasa_armado','armador', 7,  85,  90, 'gte', 'rate'),
  ('tasa_armado','armador', 8,  90,  95, 'gte', 'rate'),
  ('tasa_armado','armador', 9,  95, 100, 'gte', 'rate'),
  ('tasa_armado','armador',10, 100, 100, 'gte', 'rate')
on conflict (kpi_id, role, week_number) do nothing;

commit;

-- ===== 20260819000003_kpi_ramp_targets_rls.sql =====
begin;
-- Modo Entrenamiento — session 14, slice 3 fix.
--
-- 20260819000002_kpi_ramp_targets.sql forgot RLS — same pattern as every
-- other registry table (20260427000005_rls.sql, and kpi_targets' own
-- auth_read_kpi_targets policy in 20260717000001_kpi_targets.sql):
-- authenticated read-all, writes go through the service-role key
-- server-side. Without this, the browser's session-authenticated client
-- (createServerClient(), subject to RLS) silently gets zero rows back from
-- kpi_ramp_targets even though a service-role script sees all of them —
-- every /config ramp input falls back to its placeholder.
alter table kpi_ramp_targets enable row level security;

create policy "auth_read_kpi_ramp_targets"
  on kpi_ramp_targets for select
  to authenticated
  using (true);

commit;

-- ===== 20260819000004_person_tenure_rls.sql =====
begin;
-- Modo Entrenamiento — session 14, slice 5 fix.
--
-- 20260819000001_person_tenure.sql forgot RLS too — same class of bug as
-- 20260819000003_kpi_ramp_targets_rls.sql. Every other registry table gets
-- this (20260427000005_rls.sql, kpi_targets' auth_read_kpi_targets policy):
-- authenticated read-all, writes go through the service-role key
-- server-side. Without it, /historicos's browser-session-authenticated
-- client silently gets zero person_tenure rows back — every badge in
-- PorHubTab renders empty even though the ledger is fully populated.
alter table person_tenure enable row level security;

create policy "auth_read_person_tenure"
  on person_tenure for select
  to authenticated
  using (true);

commit;

-- ===== 20260909000001_order_deliveries.sql =====
begin;
-- BUILD.md Phase 1 — order_deliveries.
--
-- desempeno_repartidores.orders_data is a JSON array (~57 entries per
-- driver-week, ~100k records across the history) marked role='ignored' in
-- app_columns and read by nothing. This table is the flattened, queryable
-- form: one row per delivered order, per DATA_DICTIONARY.md's field spec.
--
-- RLS goes in this migration, not a follow-up — HANDOFF §12 already hit this
-- twice (person_tenure, kpi_ramp_targets): forgetting it makes /historicos's
-- browser-session client silently see zero rows with no error.
create table order_deliveries (
  id            bigserial primary key,
  upload_id     uuid not null references uploads(id) on delete cascade,
  week_start    date not null,                 -- Friday, from the parent upload
  hub_id        text not null references hubs(id),  -- from the parent row's `hub` via resolveHubId, never the blob
  driver_name   text not null,                 -- from the parent row, not the blob (which only has `user_name`)
  user_name     text,                          -- orders_data[].user_name — 100% filled per audit, nullable defensively
  delivered_at  timestamptz,                   -- orders_data[].delivered_at — 98% filled, 2% null; never assume presence
  window_start  timestamptz not null,          -- orders_data[].delivery_window_start_date_time
  window_label  text not null,                 -- orders_data[].delivery_window_time, e.g. "4pm - 6pm"
  minutes_late  int,                           -- orders_data[].minutes_delivered_late_or_early — signed, negative = early
  created_at    timestamptz not null default now()
);

-- (hub_id, week_start) and (week_start) per BUILD.md's spec — the two
-- filters every Phase 2 analysis function will query on.
create index order_deliveries_hub_week_idx on order_deliveries(hub_id, week_start);
create index order_deliveries_week_idx on order_deliveries(week_start);
-- Not requested by BUILD.md's spec table, but required for the ETL's own
-- delete-then-insert-per-upload step (see lib/etl/order-deliveries.ts) to
-- stay a fast indexed scan rather than a sequential scan of a 100k-row table.
create index order_deliveries_upload_idx on order_deliveries(upload_id);

alter table order_deliveries enable row level security;

create policy "auth_read_order_deliveries"
  on order_deliveries for select
  to authenticated
  using (true);

commit;

-- ===== 20260909000002_order_deliveries_minutes_late_numeric.sql =====
begin;
-- BUILD.md Phase 1 follow-up — 20260909000001 typed minutes_late as `int`,
-- going only off the single example value in BUILD.md/DATA_DICTIONARY.md's
-- orders_data spec (`0`). The real field is NOT integer minutes — every one
-- of the 92 validated desempeno_repartidores uploads failed the backfill
-- with `invalid input syntax for type integer` on values like
-- "6.198328833350001" (sub-minute precision, presumably a day-fraction
-- multiplied out with float residue). Table is empty (backfill never wrote
-- a row), so this is a plain ALTER, no data migration needed.
alter table order_deliveries
  alter column minutes_late type numeric using minutes_late::numeric;

commit;

-- ===== 20260910000001_chat_persistence.sql =====
begin;
-- BUILD.md Phase 3 — chat persistence. ARCHITECTURE.md §6.
--
-- The Messages API only has 'user'/'assistant' roles — a tool_result is sent
-- back to Claude as a 'user'-role message containing a tool_result block,
-- not a separate role. We don't persist that hand-back as its own message
-- row (it would just duplicate tool_calls.result); `messages` holds only
-- what José typed (role='user') and the assistant's final synthesised prose
-- per turn (role='assistant') — everything that happened in between a turn's
-- tool_use/tool_result hops lives in `tool_calls`, keyed to that one
-- assistant message so "show me the query behind that number" is answerable
-- by looking at one row's children.
--
-- RLS in this migration, not a follow-up — HANDOFF §12 already hit the
-- forgot-RLS footgun twice. Read-only for authenticated (browser session);
-- all writes go through the service-role client in the API routes, same
-- pattern as every other table here.

create table conversations (
  id          uuid primary key default gen_random_uuid(),
  title       text,                          -- ARCHITECTURE.md §9: model-generated or first message, open question — nullable until set
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  archived    boolean not null default false
);

create index conversations_updated_idx on conversations(updated_at desc);

create type message_role as enum ('user', 'assistant');

create table messages (
  id              uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references conversations(id) on delete cascade,
  role            message_role not null,
  content         text not null default '',   -- prose; '' while an assistant turn is still mid tool-loop
  prompt_version  int,                          -- ASSISTANT_DESIGN.md §8: which knowledge produced this
  input_tokens    int,
  output_tokens   int,
  cost_usd        numeric,
  created_at      timestamptz not null default now()
);

create index messages_conversation_idx on messages(conversation_id, created_at);

-- One row per tool_use block Claude emits. Created (result=null) the moment
-- Claude asks for a tool call; updated with result/duration_ms once the
-- client has executed it and reports back on the next /api/chat hop.
-- tool_use_id is Claude's own id for the block — required to build the
-- tool_result reply when continuing the turn.
create table tool_calls (
  id           uuid primary key default gen_random_uuid(),
  message_id   uuid not null references messages(id) on delete cascade,
  tool_use_id  text not null,
  tool_name    text not null,
  args         jsonb not null,
  result       jsonb,           -- the full {data, confidence, caveats, provenance, claims} envelope, or {error}
  provenance   jsonb,           -- duplicated from result.provenance for quick access without unpacking result
  duration_ms  int,
  error        text,
  created_at   timestamptz not null default now(),

  unique (message_id, tool_use_id)
);

create index tool_calls_message_idx on tool_calls(message_id);

-- One row per claim a tool result carried, scoped under the tool_call that
-- produced it. claim_ref is the short id the model cites inline in its
-- prose (e.g. 'c1') — the UI resolves a citation to this row via
-- (tool_call_id, claim_ref), then to evidence via resolveEvidence(evidence.refetch).
create table claims (
  id           uuid primary key default gen_random_uuid(),
  message_id   uuid not null references messages(id) on delete cascade,
  tool_call_id uuid not null references tool_calls(id) on delete cascade,
  claim_ref    text not null,
  text         text not null,
  evidence     jsonb not null,   -- { kind, refetch: {tool, args, predicate}, highlight }

  unique (tool_call_id, claim_ref)
);

create index claims_message_idx on claims(message_id);

create table artifacts (
  id          uuid primary key default gen_random_uuid(),
  message_id  uuid not null references messages(id) on delete cascade,
  kind        text not null check (kind in ('chart', 'table', 'document')),
  spec        jsonb not null,
  created_at  timestamptz not null default now()
);

create index artifacts_message_idx on artifacts(message_id);

alter table conversations enable row level security;
create policy "auth_read_conversations" on conversations for select to authenticated using (true);

alter table messages enable row level security;
create policy "auth_read_messages" on messages for select to authenticated using (true);

alter table tool_calls enable row level security;
create policy "auth_read_tool_calls" on tool_calls for select to authenticated using (true);

alter table claims enable row level security;
create policy "auth_read_claims" on claims for select to authenticated using (true);

alter table artifacts enable row level security;
create policy "auth_read_artifacts" on artifacts for select to authenticated using (true);

commit;

-- ===== 20260911000001_chat_background.sql =====
begin;
-- Session 16 (2026-09-11) — chat turns move to a Netlify background function.
--
-- Why: Netlify kills a synchronous function at a hard 26 s wall clock
-- (`maxDuration` is a Vercel convention and does nothing here). A deep
-- investigation's model call blew past that and the turn died mid-stream —
-- HANDOFF §27. The agent loop now runs in a background function (15 min) and
-- the browser polls these rows instead of holding an SSE connection open, so
-- the client needs to be able to tell "still working" from "finished" from
-- "died", which the schema previously had no way to express: an assistant row
-- mid-loop and an assistant row that crashed both look like content = ''.

alter table messages
  -- 'running' | 'done' | 'error'. Default 'done' so every pre-existing row
  -- (all of which are finished, one way or another) keeps rendering as before.
  add column status text not null default 'done',
  add column error_text text,
  -- Single-use bearer for the background invocation. /api/chat/start mints it
  -- behind the normal session auth and hands it to the function; the function
  -- verifies and clears it. Netlify functions sit outside Next middleware, so
  -- they get no auth for free and must not be openly invocable.
  add column run_token text;

alter table messages
  add constraint messages_status_check check (status in ('running', 'done', 'error'));

-- Partial index: the only status ever queried for is the rare in-flight one.
create index messages_running_idx on messages(conversation_id) where status = 'running';

commit;

-- ===== 20260911000002_recompute_runs.sql =====
begin;
-- Session 17 (2026-09-11) — snapshot recomputes move to a Netlify background
-- function, for the same reason chat did one session earlier (HANDOFF §27).
--
-- Why: POST /api/recompute ran computeSnapshotsForWeek() inside a synchronous
-- function. Netlify kills those at a hard 26 s wall clock — `maxDuration = 60`
-- in the route is a Vercel convention and does nothing. computeSnapshotsForWeek
-- writes nothing until its two closing upserts, so a kill discarded the whole
-- run. Worse, the browser could not tell: the 200 header goes out before the
-- work starts, so RecomputeButton's "stream closed early, trust res.ok"
-- fallback reported a dead run as "OK · 0 snapshots". Week 2026-09-04 silently
-- produced no snapshots at all and nobody found out until /historicos was empty.
--
-- The run now lives in a *-background function (15 min) and the browser polls
-- this table. It exists so that "still working", "finished with N snapshots"
-- and "died with this error" are three distinguishable states instead of one
-- ambiguous zero.

create table recompute_runs (
  id                uuid primary key default gen_random_uuid(),
  week_start        date not null,

  -- 'running' | 'done' | 'error'
  status            text not null default 'running',
  error_text        text,

  -- Single-use bearer for the background invocation. /api/recompute mints it
  -- behind the normal session auth and hands it to the function; the function
  -- claims it with a conditional update and clears it in the same statement,
  -- so a replayed request cannot start a second run over the same row.
  -- Netlify functions sit outside Next middleware and get no auth for free.
  run_token         text,

  -- Coarse progress, so a 90-second run isn't an unlabelled spinner.
  -- 'tenure' | 'compute' | 'done'
  phase             text,

  -- Results, written on the 'done' transition.
  snapshots_written integer,
  peers_written     integer,
  kpis_processed    integer,
  warnings          jsonb,

  started_at        timestamptz not null default now(),
  finished_at       timestamptz
);

alter table recompute_runs
  add constraint recompute_runs_status_check check (status in ('running', 'done', 'error'));

-- The UI asks two questions: "how did the last run for this week go?" (newest
-- first for one week) and, on mount, "is anything in flight right now?".
create index recompute_runs_week_idx on recompute_runs(week_start, started_at desc);
create index recompute_runs_running_idx on recompute_runs(started_at desc) where status = 'running';

-- Same posture as the chat tables (20260910000001): any signed-in user of this
-- app may read. Writes are service-role only — the API route and the background
-- function both use the admin client, and run_token is never exposed to the
-- browser because the poll selects an explicit column list.
alter table recompute_runs enable row level security;
create policy "auth_read_recompute_runs" on recompute_runs for select to authenticated using (true);

commit;

-- ===== 20261027000001_aux_minimos.sql =====
begin;
-- ============================================================================
-- Mínimo semanal de armado por puesto de auxiliar — editable from /config.
--
-- Read by components/GenerarReporte.tsx via lib/aux-minimos.ts. Resolution per
-- hub × puesto: hub row → global row → code default (DEFAULT_MINIMO in
-- lib/aux-minimos.ts, kept only as a fallback for an empty/unreachable table).
--
-- Seeded with José's sheet (2026-10-27) so /config shows the real numbers on
-- day one and the code defaults never become a second live source.
-- ============================================================================

create table aux_minimos (
  id           uuid primary key default gen_random_uuid(),
  position     text not null check (position in
                 ('lider_dia', 'lider_tarde', 'calidad', 'recibo', 'inventarios', 'coordinador')),
  scope_level  text not null check (scope_level in ('global', 'hub')),
  scope_key    text,                         -- null when global; hub_id when hub-scoped
  minimo       numeric not null check (minimo >= 0),   -- pedidos armados / semana
  updated_by   text,
  updated_at   timestamptz not null default now(),
  check ((scope_level = 'global') = (scope_key is null))
);

-- NULL != NULL in a plain UNIQUE, so global rows need their own partial index
-- (same NULL-in-UNIQUE class as kpi_targets, HANDOFF §5/§12).
create unique index aux_minimos_global_uniq on aux_minimos (position) where scope_level = 'global';
create unique index aux_minimos_hub_uniq    on aux_minimos (position, scope_key) where scope_level = 'hub';

-- Which hubs staff a separate aux de recibo (5-aux hubs). A hub with no row
-- falls back to the code default (Zapopan, Condesa). Elsewhere a recibo-named
-- account counts toward aux de calidad.
create table aux_hub_settings (
  hub_id        text primary key references hubs(id) on delete cascade,
  tiene_recibo  boolean not null,
  updated_by    text,
  updated_at    timestamptz not null default now()
);

-- RLS — registry-table posture: authenticated read-all, writes via the
-- service-role key in /api/aux-minimos.
alter table aux_minimos      enable row level security;
alter table aux_hub_settings enable row level security;
create policy "auth_read_aux_minimos"      on aux_minimos      for select to authenticated using (true);
create policy "auth_read_aux_hub_settings" on aux_hub_settings for select to authenticated using (true);

-- Explicit grants — required for tables created after 2026-10-30 (HANDOFF §3,
-- "New tables need explicit grants"). No anon: nothing reads these logged-out.
grant select                         on public.aux_minimos      to authenticated;
grant select, insert, update, delete on public.aux_minimos      to service_role;
grant select                         on public.aux_hub_settings to authenticated;
grant select, insert, update, delete on public.aux_hub_settings to service_role;

-- Seed — José's sheet, 2026-10-27.
insert into aux_minimos (position, scope_level, scope_key, minimo, updated_by) values
  ('lider_dia',   'global', null,        5,  'seed'),
  ('lider_tarde', 'global', null,        5,  'seed'),
  ('calidad',     'global', null,        9,  'seed'),
  ('recibo',      'global', null,        9,  'seed'),
  ('inventarios', 'global', null,        9,  'seed'),
  ('coordinador', 'global', null,        5,  'seed'),
  ('inventarios', 'hub',    'mh_contry', 18, 'seed');

insert into aux_hub_settings (hub_id, tiene_recibo, updated_by)
select id, id in ('mh_zapopan', 'mh_condesa'), 'seed'
from hubs where active;

commit;

-- ===== demo: explicit Data API grants =====
-- Supabase stopped auto-granting API access to new public tables on 2026-10-30
-- (see HANDOFF.md). This project is built from scratch, so grant everything here.
-- RLS policies above still decide which rows each role sees.
begin;
grant usage on schema public to authenticated, service_role;
grant select, insert, update, delete on all tables in schema public to authenticated, service_role;
grant usage, select on all sequences in schema public to authenticated, service_role;
grant execute on all functions in schema public to authenticated, service_role;
commit;
