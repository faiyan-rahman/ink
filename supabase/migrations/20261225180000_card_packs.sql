-- =============================================================================
-- 20261225180000_card_packs.sql
-- Kartenpäckchen: Jede Karte hat eine Seltenheit und eine Nummer. Jede gezogene
-- Karte wird eine Zeile, deshalb kann man dieselbe auch mehrmals besitzen.
-- Ältere App-Versionen schreiben die neuen Spalten nicht, die Standardwerte greifen.
-- =============================================================================
alter table public.collectibles
  add column rarity text not null default 'common'
    check (rarity in ('common', 'rare', 'epic', 'legendary')),
  add column number integer not null default 0 check (number >= 0);

create table public.card_draws (
  id                 uuid primary key default gen_random_uuid(),
  owner_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  collectible_id     uuid not null,
  pack_number        integer not null check (pack_number >= 0),
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  client_updated_at  timestamptz not null default now(),
  version            bigint not null default 1,
  deleted_at         timestamptz
);

create index card_draws_owner_updated on public.card_draws (owner_id, updated_at);

create trigger set_sync_columns before insert or update on public.card_draws
  for each row execute function private.set_sync_columns();
alter table public.card_draws enable row level security;
revoke all on table public.card_draws from anon;
grant select, insert, update, delete on table public.card_draws to authenticated;
create policy "owner can select" on public.card_draws for select to authenticated
  using ((select auth.uid()) = owner_id);
create policy "owner can update" on public.card_draws for update to authenticated
  using ((select auth.uid()) = owner_id) with check ((select auth.uid()) = owner_id);
create policy "owner can insert" on public.card_draws for insert to authenticated
  with check ((select auth.uid()) = owner_id);
create policy "owner can delete" on public.card_draws for delete to authenticated
  using ((select auth.uid()) = owner_id);
