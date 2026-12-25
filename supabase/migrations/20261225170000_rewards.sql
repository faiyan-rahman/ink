-- =============================================================================
-- 20261225170000_rewards.sql
-- Belohnungen: eigene Sammelkarten und Figuren, und die Lerntage, mit denen man
-- sie freischaltet. Artefakte brauchen keine Tabelle: Sie ergeben sich aus den
-- Zahlen. Neue Tabellen stören ältere App-Versionen nicht.
-- =============================================================================
create table public.collectibles (
  id                 uuid primary key default gen_random_uuid(),
  owner_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  kind               text not null check (kind in ('card', 'figure')),
  title              text not null check (char_length(title) between 1 and 200),
  image_id           uuid not null,
  unlocked_at        timestamptz,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  client_updated_at  timestamptz not null default now(),
  version            bigint not null default 1,
  deleted_at         timestamptz
);

create table public.study_days (
  id                 uuid primary key default gen_random_uuid(),
  owner_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  day                text not null check (day ~ '^\d{4}-\d{2}-\d{2}$'),
  reviews            integer not null default 0 check (reviews >= 0),
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  client_updated_at  timestamptz not null default now(),
  version            bigint not null default 1,
  deleted_at         timestamptz
);

create index collectibles_owner_updated on public.collectibles (owner_id, updated_at);
create index study_days_owner_updated on public.study_days (owner_id, updated_at);

do $$
declare
  t text;
begin
  foreach t in array array['collectibles', 'study_days']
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
