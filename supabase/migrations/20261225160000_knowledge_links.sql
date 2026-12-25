-- =============================================================================
-- 20261225160000_knowledge_links.sql
-- Wissenskarte: selbst gezogene Verbindungen zwischen Notizbüchern, Kapiteln,
-- Planeten und Kartenstapeln. Die Enden dürfen Zeilen verschiedener Tabellen
-- sein, deshalb ohne Fremdschlüssel: Die App blendet Verbindungen aus, deren
-- Ziel es nicht mehr gibt.
-- =============================================================================
create table public.knowledge_links (
  id                 uuid primary key default gen_random_uuid(),
  owner_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  from_id            uuid not null,
  to_id              uuid not null,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  client_updated_at  timestamptz not null default now(),
  version            bigint not null default 1,
  deleted_at         timestamptz
);

create index knowledge_links_owner_updated on public.knowledge_links (owner_id, updated_at);

create trigger set_sync_columns before insert or update on public.knowledge_links
  for each row execute function private.set_sync_columns();
alter table public.knowledge_links enable row level security;
revoke all on table public.knowledge_links from anon;
grant select, insert, update, delete on table public.knowledge_links to authenticated;
create policy "owner can select" on public.knowledge_links for select to authenticated
  using ((select auth.uid()) = owner_id);
create policy "owner can update" on public.knowledge_links for update to authenticated
  using ((select auth.uid()) = owner_id) with check ((select auth.uid()) = owner_id);
create policy "owner can insert" on public.knowledge_links for insert to authenticated
  with check ((select auth.uid()) = owner_id);
create policy "owner can delete" on public.knowledge_links for delete to authenticated
  using ((select auth.uid()) = owner_id);
