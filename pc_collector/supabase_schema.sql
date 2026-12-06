-- TaskLine PC Collector -> iOS Cloud Sync Schema for Supabase (PostgreSQL)
-- Run once in Supabase Dashboard -> SQL Editor.

create table if not exists public.taskline_tasks (
  user_id text not null default 'default',
  id text not null,
  title text not null,
  source text not null default 'manual',
  due_date timestamptz,
  is_completed boolean not null default false,
  fingerprint text not null default '',
  payload jsonb not null,
  updated_at timestamptz not null default now(),
  primary key (user_id, id)
);

create index if not exists idx_taskline_tasks_user_due
  on public.taskline_tasks (user_id, is_completed, due_date);

create index if not exists idx_taskline_tasks_user_fp
  on public.taskline_tasks (user_id, fingerprint);

create table if not exists public.taskline_meta (
  user_id text primary key default 'default',
  dismissed_fingerprints jsonb not null default '[]'::jsonb,
  blocked_group_keywords jsonb not null default '[]'::jsonb,
  last_sync_at timestamptz not null default now()
);

-- Security reminder:
-- If you use the Supabase service_role key only on your personal PC collector,
-- or if you enable Row Level Security (RLS) for an iOS client using Supabase Auth,
-- add policies restricting rows to auth.uid()::text = user_id.
