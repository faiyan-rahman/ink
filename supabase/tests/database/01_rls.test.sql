-- Läuft mit: supabase test db
-- Alles passiert in einer Transaktion und wird am Ende zurückgerollt.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(23);

-- ---------------------------------------------------------------------------
-- Testdaten: zwei Benutzer A und B (als postgres, also ohne RLS)
-- ---------------------------------------------------------------------------
insert into auth.users (id, email, raw_user_meta_data) values
  ('aaaaaaaa-0000-4000-8000-000000000001', 'a@test.dev', '{"full_name":"Anna"}'),
  ('bbbbbbbb-0000-4000-8000-000000000002', 'b@test.dev', '{}');

select is(
  (select count(*)::int from public.profiles), 2,
  'Trigger legt für jeden neuen Benutzer ein Profil an');
select is(
  (select display_name from public.profiles where id = 'aaaaaaaa-0000-4000-8000-000000000001'),
  'Anna', 'display_name kommt aus den Metadaten');
select is(
  (select display_name from public.profiles where id = 'bbbbbbbb-0000-4000-8000-000000000002'),
  'b', '… sonst aus dem E-Mail-Präfix');

-- ---------------------------------------------------------------------------
-- Als A anmelden
-- ---------------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-4000-8000-000000000001","role":"authenticated"}', true);

insert into public.folders (id, name) values ('f0000000-0000-4000-8000-00000000000a', 'Uni');
select is(
  (select owner_id from public.folders where id = 'f0000000-0000-4000-8000-00000000000a'),
  'aaaaaaaa-0000-4000-8000-000000000001'::uuid,
  'owner_id wird automatisch auf auth.uid() gesetzt');
select is(
  (select version from public.folders where id = 'f0000000-0000-4000-8000-00000000000a'),
  1::bigint, 'Neue Zeile hat version 1');

update public.folders set name = 'Uni WS26' where id = 'f0000000-0000-4000-8000-00000000000a';
select is(
  (select version from public.folders where id = 'f0000000-0000-4000-8000-00000000000a'),
  2::bigint, 'Jedes Update erhöht version');

update public.folders set version = 99, name = 'Uni WS26'
  where id = 'f0000000-0000-4000-8000-00000000000a';
select is(
  (select version from public.folders where id = 'f0000000-0000-4000-8000-00000000000a'),
  3::bigint, 'Client kann version nicht selbst setzen (Server zählt weiter: 3)');

select throws_ok(
  $$ insert into public.folders (name, owner_id)
     values ('Hack', 'bbbbbbbb-0000-4000-8000-000000000002') $$,
  '42501', null,
  'A kann keine Zeile für B anlegen');

select throws_ok(
  $$ update public.folders set owner_id = 'bbbbbbbb-0000-4000-8000-000000000002'
     where id = 'f0000000-0000-4000-8000-00000000000a' $$,
  '42501', null,
  'owner_id ist unveränderlich');

insert into public.notebooks (id, title, folder_id)
  values ('e0000000-0000-4000-8000-00000000000a', 'Mathe', 'f0000000-0000-4000-8000-00000000000a');
insert into public.pages (id, notebook_id, drawing_path)
  values ('d0000000-0000-4000-8000-00000000000a', 'e0000000-0000-4000-8000-00000000000a',
          'aaaaaaaa-0000-4000-8000-000000000001/d0000000-0000-4000-8000-00000000000a.drawing');
select pass('A kann Notizbuch und Seite anlegen');

select throws_ok(
  $$ insert into public.pages (notebook_id, drawing_path)
     values ('e0000000-0000-4000-8000-00000000000a', 'bbbbbbbb-0000-4000-8000-000000000002/x.drawing') $$,
  '23514', null,
  'drawing_path muss im eigenen Ordner liegen');

select throws_ok(
  $$ insert into public.notes (blocks) values ('{"not":"an array"}') $$,
  '23514', null,
  'notes.blocks muss ein JSON-Array sein');

select throws_ok(
  $$ insert into public.calendar_events (title, starts_at, ends_at)
     values ('Falschrum', '2026-11-12 10:00+01', '2026-11-12 09:00+01') $$,
  '23514', null,
  'Termin kann nicht vor seinem Beginn enden');

-- Storage: A darf in den eigenen Ordner schreiben, nicht in Bs
insert into storage.objects (bucket_id, name)
  values ('drawings', 'aaaaaaaa-0000-4000-8000-000000000001/d0000000-0000-4000-8000-00000000000a.drawing');
select pass('A kann in drawings/<eigene-id>/ hochladen');

select throws_ok(
  $$ insert into storage.objects (bucket_id, name)
     values ('drawings', 'bbbbbbbb-0000-4000-8000-000000000002/evil.drawing') $$,
  '42501', null,
  'A kann nicht in den Ordner von B hochladen');

select throws_ok(
  $$ insert into storage.objects (bucket_id, name)
     values ('drawings', 'AAAAAAAA-0000-4000-8000-000000000001/upper.drawing') $$,
  '42501', null,
  'Großgeschriebene UUID im Pfad wird abgelehnt (lowercased() benutzen!)');

-- Realtime-Broadcast für die eigene Seite
select set_config('realtime.topic', 'page:d0000000-0000-4000-8000-00000000000a', true);
select is(
  private.realtime_topic_id('page'), 'd0000000-0000-4000-8000-00000000000a'::uuid,
  'Topic page:<uuid> wird erkannt');
select set_config('realtime.topic', 'page:kein-uuid', true);
select is(
  private.realtime_topic_id('page'), null::uuid,
  'Kaputtes Topic gibt null statt Fehler');

-- ---------------------------------------------------------------------------
-- Als B anmelden
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims',
  '{"sub":"bbbbbbbb-0000-4000-8000-000000000002","role":"authenticated"}', true);

select is_empty(
  $$ select * from public.folders $$,
  'B sieht die Ordner von A nicht');
select is_empty(
  $$ select * from public.pages $$,
  'B sieht die Seiten von A nicht');

update public.folders set name = 'gehackt' where id = 'f0000000-0000-4000-8000-00000000000a';
-- (kein Fehler, aber 0 Zeilen betroffen – RLS filtert unsichtbar)

select throws_ok(
  $$ insert into public.notebooks (title, folder_id)
     values ('Trojaner', 'f0000000-0000-4000-8000-00000000000a') $$,
  '23503', null,
  'B kann nicht auf den Ordner von A verweisen (zusammengesetzter FK)');

select is_empty(
  $$ select * from storage.objects where bucket_id = 'drawings' $$,
  'B sieht die Dateien von A nicht');

-- ---------------------------------------------------------------------------
-- Zurück zu postgres und prüfen, dass Bs Update nichts bewirkt hat
-- ---------------------------------------------------------------------------
reset role;
select is(
  (select name from public.folders where id = 'f0000000-0000-4000-8000-00000000000a'),
  'Uni WS26', 'Update von B hat die Zeile von A nicht verändert');

select * from finish();
rollback;
