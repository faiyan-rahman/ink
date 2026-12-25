-- =============================================================================
-- 20261225200000_admin_only_collectibles.sql
-- Was es zu sammeln gibt, bestimmen allein die Admins. Andere Benutzer sammeln
-- nur: Sie dürfen keine Sammelstücke mehr anlegen oder ändern.
-- Bereits vorhandene Stücke anderer Konten bleiben gespeichert, erscheinen aber
-- nicht im Katalog, weil sie nicht veröffentlicht sind.
-- =============================================================================
drop policy "owner can insert, only admins publish" on public.collectibles;
create policy "only admins can insert" on public.collectibles
  for insert to authenticated
  with check (
    (select auth.uid()) = owner_id
    and exists (select 1 from public.app_admins a where a.user_id = (select auth.uid()))
  );

drop policy "owner can update, only admins publish" on public.collectibles;
create policy "only admins can update" on public.collectibles
  for update to authenticated
  using (
    (select auth.uid()) = owner_id
    and exists (select 1 from public.app_admins a where a.user_id = (select auth.uid()))
  )
  with check (
    (select auth.uid()) = owner_id
    and exists (select 1 from public.app_admins a where a.user_id = (select auth.uid()))
  );

drop policy "owner can delete" on public.collectibles;
create policy "only admins can delete" on public.collectibles
  for delete to authenticated
  using (
    (select auth.uid()) = owner_id
    and exists (select 1 from public.app_admins a where a.user_id = (select auth.uid()))
  );
