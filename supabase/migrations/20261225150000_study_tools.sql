-- =============================================================================
-- 20261225150000_study_tools.sql
-- Lernwerkzeuge: Lernkarten, Tagesaufgaben, Gewohnheiten.
-- Sync-Spalten, Trigger und Regeln wie bei allen anderen Tabellen.
-- Neue Tabellen stören ältere App-Versionen nicht.
-- =============================================================================
create table public.decks (
  id                 uuid primary key default gen_random_uuid(),
  owner_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  name               text not null check (char_length(name) between 1 and 200),
  sort_index         double precision not null default 0,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  client_updated_at  timestamptz not null default now(),
  version            bigint not null default 1,
  deleted_at         timestamptz,
  constraint decks_id_owner_key unique (id, owner_id)
);

create table public.cards (
  id                 uuid primary key default gen_random_uuid(),
  owner_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  deck_id            uuid not null,
  front_text         text not null default '',
  back_text          text not null default '',
  front_image_id     uuid,
  back_image_id      uuid,
  ease               double precision not null default 2.5 check (ease >= 1),
  interval_days      integer not null default 0 check (interval_days >= 0),
  repetitions        integer not null default 0 check (repetitions >= 0),
  lapses             integer not null default 0 check (lapses >= 0),
  due_at             timestamptz not null default now(),
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  client_updated_at  timestamptz not null default now(),
  version            bigint not null default 1,
  deleted_at         timestamptz,
  constraint cards_deck_fk foreign key (deck_id, owner_id)
    references public.decks (id, owner_id) on delete cascade
);

create table public.study_tasks (
  id                 uuid primary key default gen_random_uuid(),
  owner_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  title              text not null check (char_length(title) between 1 and 500),
  -- Kalendertag als Text (yyyy-MM-dd): bleibt derselbe Tag, auch auf Reisen.
  due_day            text check (due_day ~ '^\d{4}-\d{2}-\d{2}$'),
  completed_at       timestamptz,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  client_updated_at  timestamptz not null default now(),
  version            bigint not null default 1,
  deleted_at         timestamptz
);

create table public.habits (
  id                 uuid primary key default gen_random_uuid(),
  owner_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  name               text not null check (char_length(name) between 1 and 200),
  sort_index         double precision not null default 0,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  client_updated_at  timestamptz not null default now(),
  version            bigint not null default 1,
  deleted_at         timestamptz,
  constraint habits_id_owner_key unique (id, owner_id)
);

create table public.habit_checks (
  id                 uuid primary key default gen_random_uuid(),
  owner_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  habit_id           uuid not null,
  day                text not null check (day ~ '^\d{4}-\d{2}-\d{2}$'),
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  client_updated_at  timestamptz not null default now(),
  version            bigint not null default 1,
  deleted_at         timestamptz,
  constraint habit_checks_habit_fk foreign key (habit_id, owner_id)
    references public.habits (id, owner_id) on delete cascade
);

create index cards_owner_updated on public.cards (owner_id, updated_at);
create index decks_owner_updated on public.decks (owner_id, updated_at);
create index study_tasks_owner_updated on public.study_tasks (owner_id, updated_at);
create index habits_owner_updated on public.habits (owner_id, updated_at);
create index habit_checks_owner_updated on public.habit_checks (owner_id, updated_at);

do $$
declare
  t text;
begin
  foreach t in array array['decks', 'cards', 'study_tasks', 'habits', 'habit_checks']
  loop
    execute format(
      'create trigger set_sync_columns before insert or update on public.%I
         for each row execute function private.set_sync_columns()', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on table public.%I from anon', t);
    execute format('grant select, insert, update, delete on table public.%I to authenticated', t);
    execute format(
      'create policy "owner can select" on public.%I for select to authenticated
         using ((select auth.uid()) = owner_id)', t);
    execute format(
      'create policy "owner can update" on public.%I for update to authenticated
         using ((select auth.uid()) = owner_id)
         with check ((select auth.uid()) = owner_id)', t);
    execute format(
      'create policy "owner can insert" on public.%I for insert to authenticated
         with check ((select auth.uid()) = owner_id)', t);
    execute format(
      'create policy "owner can delete" on public.%I for delete to authenticated
         using ((select auth.uid()) = owner_id)', t);
  end loop;
end;
$$;
