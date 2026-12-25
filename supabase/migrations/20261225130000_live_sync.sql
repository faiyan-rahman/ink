-- =============================================================================
-- 20261225130000_live_sync.sql
-- Live-Übertragung zwischen den eigenen Geräten.
--
-- 1. Privater Broadcast-Kanal "user:<user-id>": Nur der Benutzer selbst darf
--    darin senden und empfangen. Über ihn laufen Striche und die Position.
-- 2. pages.drawing_revision: ändert sich bei jedem Upload der Handschrift.
--    So merkt ein anderes Gerät, dass es eine neuere Seite gibt.
--
-- Ältere App-Versionen schreiben die Spalte nicht. Deshalb darf diese Migration
-- VOR dem App-Update laufen.
-- =============================================================================
alter table public.pages add column drawing_revision text;

create policy "user can receive own live broadcasts"
  on realtime.messages for select to authenticated
  using (
    realtime.messages.extension = 'broadcast'
    and (select private.realtime_topic_id('user')) = (select auth.uid())
  );

create policy "user can send own live broadcasts"
  on realtime.messages for insert to authenticated
  with check (
    realtime.messages.extension = 'broadcast'
    and (select private.realtime_topic_id('user')) = (select auth.uid())
  );
