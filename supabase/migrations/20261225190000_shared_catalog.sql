-- =============================================================================
-- 20261225190000_shared_catalog.sql
-- Gemeinsamer Katalog: Sammelstücke mit published = true sieht jeder angemeldete
-- Benutzer, und ihre Bilder darf jeder angemeldete Benutzer laden.
--
-- Veröffentlichen dürfen nur Einträge in app_admins. Sonst könnte jedes Konto
-- beliebige Bilder an alle anderen verteilen. Ändern und löschen darf weiterhin
-- nur der Besitzer. Jeder Benutzer besitzt nur seine eigenen gezogenen Karten.
--
-- Ältere App-Versionen schreiben die Spalte nicht, der Standardwert greift.
-- =============================================================================
create table public.app_admins (
  user_id uuid primary key references auth.users (id) on delete cascade
);

alter table public.app_admins enable row level security;
revoke all on table public.app_admins from anon;
grant select on table public.app_admins to authenticated;

-- Jeder darf nur nachsehen, ob er selbst Admin ist. Schreibrechte gibt es nur im Dashboard.
create policy "user can see own admin row" on public.app_admins for select to authenticated
  using ((select auth.uid()) = user_id);

alter table public.collectibles
  add column published boolean not null default false;

drop policy "owner can select" on public.collectibles;
create policy "owner or everyone if published can select" on public.collectibles
  for select to authenticated
  using ((select auth.uid()) = owner_id or published);

drop policy "owner can insert" on public.collectibles;
create policy "owner can insert, only admins publish" on public.collectibles
  for insert to authenticated
  with check (
    (select auth.uid()) = owner_id
    and (not published or exists (select 1 from public.app_admins a where a.user_id = (select auth.uid())))
  );

drop policy "owner can update" on public.collectibles;
create policy "owner can update, only admins publish" on public.collectibles
  for update to authenticated
  using ((select auth.uid()) = owner_id)
  with check (
    (select auth.uid()) = owner_id
    and (not published or exists (select 1 from public.app_admins a where a.user_id = (select auth.uid())))
  );

-- Bilder veröffentlichter Stücke darf jeder Angemeldete lesen. Nur lesen:
-- Hochladen und Löschen bleiben beim Besitzer (Regeln aus der ersten Migration).
create policy "anyone can read published images" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'images'
    and exists (
      select 1 from public.collectibles c
      where c.published
        and c.deleted_at is null
        and name like c.owner_id::text || '/' || c.image_id::text || '.%'
    )
  );
