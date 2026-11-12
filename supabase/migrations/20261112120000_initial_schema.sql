-- =============================================================================
-- 20261112120000_initial_schema.sql
-- Erstes Schema für die Notiz-App: Tabellen, Sync-Spalten, RLS, Storage,
-- Realtime-Autorisierung.
--
-- Grundideen (Details in docs/BACKEND.md):
--   * Jede Zeile gehört genau einem Benutzer (owner_id) – RLS erzwingt das.
--   * IDs werden auf dem Gerät erzeugt (UUID), damit offline angelegte Objekte
--     sofort referenzierbar sind und das Hochladen idempotent ist (upsert).
--   * Sync-Spalten in jeder Tabelle:
--       version            – vom Server bei jedem Schreiben hochgezählt
--                            (optimistische Nebenläufigkeit: "update ... where version = X")
--       updated_at         – Serverzeit des letzten Schreibens (Cursor für "was hat sich geändert?")
--       client_updated_at  – Zeitpunkt der Änderung AUF DEM GERÄT (Basis für Last-Writer-Wins)
--       deleted_at         – Soft-Delete ("Papierkorb"), damit Löschungen synchronisiert werden
--   * Fremdschlüssel sind zusammengesetzt (id, owner_id), damit niemand auf
--     fremde Zeilen verweisen kann (FK-Prüfungen umgehen RLS!).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 0. Privates Schema für Hilfsfunktionen
--    "public" ist über die Data API erreichbar, "private" nicht. Trigger-
--    Funktionen gehören deshalb nach private.
-- -----------------------------------------------------------------------------
create schema if not exists private;
revoke all on schema private from public;

-- Setzt die Sync-Spalten serverseitig. Der Client darf version/updated_at
-- schicken, sie werden aber immer überschrieben – der Server ist die Uhr.
create or replace function private.set_sync_columns()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    new.created_at := coalesce(new.created_at, now());
    new.updated_at := now();
    new.version    := 1;
  else
    if new.id is distinct from old.id or new.owner_id is distinct from old.owner_id then
      raise exception 'id und owner_id sind unveränderlich'
        using errcode = '42501';
    end if;
    new.created_at := old.created_at;
    new.updated_at := now();
    new.version    := old.version + 1;
  end if;
  return new;
end;
$$;

-- -----------------------------------------------------------------------------
-- 1. Tabellen
-- -----------------------------------------------------------------------------

-- profiles: eine Zeile pro Benutzer, angelegt per Trigger bei der Registrierung.
-- id = owner_id = auth.users.id
create table public.profiles (
  id                 uuid primary key references auth.users (id) on delete cascade,
  owner_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  display_name       text check (char_length(display_name) <= 100),
  avatar_path        text,
  settings           jsonb not null default '{}'::jsonb check (jsonb_typeof(settings) = 'object'),
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  client_updated_at  timestamptz not null default now(),
  version            bigint not null default 1,
  deleted_at         timestamptz,
  constraint profiles_id_is_owner check (id = owner_id)
);

-- folders: Ordnerbaum (parent_id = null → oberste Ebene)
create table public.folders (
  id                 uuid primary key default gen_random_uuid(),
  owner_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  parent_id          uuid,
  name               text not null check (char_length(name) between 1 and 200),
  sort_index         double precision not null default 0,
  color              text,
  icon               text,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  client_updated_at  timestamptz not null default now(),
  version            bigint not null default 1,
  deleted_at         timestamptz,
  constraint folders_id_owner_key unique (id, owner_id),
  constraint folders_not_own_parent check (parent_id is null or parent_id <> id),
  constraint folders_parent_fk foreign key (parent_id, owner_id)
    references public.folders (id, owner_id) on delete cascade
);

-- notebooks: Stift-Notizbücher (Seiten liegen in "pages")
create table public.notebooks (
  id                 uuid primary key default gen_random_uuid(),
  owner_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  folder_id          uuid,
  title              text not null default '' check (char_length(title) <= 300),
  cover_style        text not null default 'default',
  paper_template     text not null default 'blank',
  sort_index         double precision not null default 0,
  last_opened_at     timestamptz,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  client_updated_at  timestamptz not null default now(),
  version            bigint not null default 1,
  deleted_at         timestamptz,
  constraint notebooks_id_owner_key unique (id, owner_id),
  -- Ordner gelöscht → Notizbuch wandert auf die oberste Ebene.
  -- "set null (folder_id)" setzt NUR folder_id auf null, nicht owner_id (Postgres 15+).
  constraint notebooks_folder_fk foreign key (folder_id, owner_id)
    references public.folders (id, owner_id) on delete set null (folder_id)
);

-- pdf_documents: importierte PDFs (Datei im Bucket "pdfs")
create table public.pdf_documents (
  id                 uuid primary key default gen_random_uuid(),
  owner_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  file_name          text not null check (char_length(file_name) between 1 and 300),
  storage_path       text not null,
  page_count         integer not null default 0 check (page_count >= 0),
  byte_size          bigint not null default 0 check (byte_size >= 0),
  sha256             text,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  client_updated_at  timestamptz not null default now(),
  version            bigint not null default 1,
  deleted_at         timestamptz,
  constraint pdf_documents_id_owner_key unique (id, owner_id),
  constraint pdf_documents_path_in_owner_folder
    check (storage_path like owner_id::text || '/%')
);

-- pages: eine Seite eines Notizbuchs. Die Zeichnung (PKDrawing-Daten) liegt
-- im Bucket "drawings" unter drawing_path; hier stehen nur Metadaten.
create table public.pages (
  id                 uuid primary key default gen_random_uuid(),
  owner_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  notebook_id        uuid not null,
  sort_index         double precision not null default 0,
  template           text not null default 'blank',
  width              double precision not null default 595 check (width > 0),   -- Punkte, A4
  height             double precision not null default 842 check (height > 0),
  drawing_path       text,
  pdf_document_id    uuid,
  pdf_page_index     integer check (pdf_page_index >= 0),
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  client_updated_at  timestamptz not null default now(),
  version            bigint not null default 1,
  deleted_at         timestamptz,
  constraint pages_notebook_fk foreign key (notebook_id, owner_id)
    references public.notebooks (id, owner_id) on delete cascade,
  -- PDF, das noch von Seiten benutzt wird, kann nicht hart gelöscht werden.
  constraint pages_pdf_fk foreign key (pdf_document_id, owner_id)
    references public.pdf_documents (id, owner_id) on delete restrict,
  constraint pages_pdf_index_needs_document
    check ((pdf_document_id is null) = (pdf_page_index is null)),
  constraint pages_drawing_in_owner_folder
    check (drawing_path is null or drawing_path like owner_id::text || '/%')
);

-- fonts: eigene Schriftarten (Datei im Bucket "fonts")
create table public.fonts (
  id                 uuid primary key default gen_random_uuid(),
  owner_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  family_name        text not null,
  display_name       text not null,
  postscript_name    text not null,
  storage_path       text not null,
  format             text not null check (format in ('ttf', 'otf')),
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  client_updated_at  timestamptz not null default now(),
  version            bigint not null default 1,
  deleted_at         timestamptz,
  constraint fonts_path_in_owner_folder
    check (storage_path like owner_id::text || '/%')
);
-- Eine Schrift pro PostScript-Name und Benutzer (gelöschte zählen nicht).
create unique index fonts_owner_postscript_unique
  on public.fonts (owner_id, postscript_name) where deleted_at is null;

-- notes: schlichte Textnotizen; Inhalt als Block-Array (siehe InkCore/Block.swift)
create table public.notes (
  id                 uuid primary key default gen_random_uuid(),
  owner_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  folder_id          uuid,
  title              text not null default '' check (char_length(title) <= 300),
  blocks             jsonb not null default '[]'::jsonb check (jsonb_typeof(blocks) = 'array'),
  is_pinned          boolean not null default false,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  client_updated_at  timestamptz not null default now(),
  version            bigint not null default 1,
  deleted_at         timestamptz,
  constraint notes_id_owner_key unique (id, owner_id),
  constraint notes_folder_fk foreign key (folder_id, owner_id)
    references public.folders (id, owner_id) on delete set null (folder_id)
);

-- calendar_events: Termine, optional mit Notizbuch oder Notiz verknüpft
create table public.calendar_events (
  id                 uuid primary key default gen_random_uuid(),
  owner_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  title              text not null check (char_length(title) between 1 and 300),
  notes              text,
  starts_at          timestamptz not null,
  ends_at            timestamptz not null,
  is_all_day         boolean not null default false,
  time_zone          text not null default 'Europe/Berlin',  -- IANA-Name
  recurrence_rule    text,                                   -- RFC 5545 RRULE, z. B. FREQ=WEEKLY;BYDAY=MO
  color              text,
  notebook_id        uuid,
  note_id            uuid,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  client_updated_at  timestamptz not null default now(),
  version            bigint not null default 1,
  deleted_at         timestamptz,
  constraint calendar_events_time_order check (ends_at >= starts_at),
  constraint calendar_events_notebook_fk foreign key (notebook_id, owner_id)
    references public.notebooks (id, owner_id) on delete set null (notebook_id),
  constraint calendar_events_note_fk foreign key (note_id, owner_id)
    references public.notes (id, owner_id) on delete set null (note_id)
);

-- -----------------------------------------------------------------------------
-- 2. Indizes
--    (owner_id, updated_at) bedient zwei Dinge: die RLS-Bedingung
--    owner_id = auth.uid() und die Sync-Abfrage "alles seit Zeitpunkt X".
-- -----------------------------------------------------------------------------
create index profiles_owner_updated_idx        on public.profiles        (owner_id, updated_at);
create index folders_owner_updated_idx         on public.folders         (owner_id, updated_at);
create index notebooks_owner_updated_idx       on public.notebooks       (owner_id, updated_at);
create index pdf_documents_owner_updated_idx   on public.pdf_documents   (owner_id, updated_at);
create index pages_owner_updated_idx           on public.pages           (owner_id, updated_at);
create index fonts_owner_updated_idx           on public.fonts           (owner_id, updated_at);
create index notes_owner_updated_idx           on public.notes           (owner_id, updated_at);
create index calendar_events_owner_updated_idx on public.calendar_events (owner_id, updated_at);

create index folders_parent_idx         on public.folders (parent_id);
create index notebooks_folder_idx       on public.notebooks (folder_id);
create index pages_notebook_idx         on public.pages (notebook_id, sort_index);
create index pages_pdf_idx              on public.pages (pdf_document_id);
create index notes_folder_idx           on public.notes (folder_id);
create index calendar_events_range_idx  on public.calendar_events (owner_id, starts_at, ends_at);
create index calendar_events_notebook_idx on public.calendar_events (notebook_id);
create index calendar_events_note_idx     on public.calendar_events (note_id);

-- -----------------------------------------------------------------------------
-- 3. Trigger, Rechte (GRANT) und Row-Level-Security
-- -----------------------------------------------------------------------------

-- Seit 2026 gibt Supabase neue Tabellen in "public" NICHT mehr automatisch an
-- die Data API frei – ohne GRANT sieht der Client die Tabelle gar nicht.
-- Wir vergeben Rechte deshalb explizit und nur an "authenticated" (nie an anon).
do $$
declare
  t text;
begin
  foreach t in array array[
    'profiles', 'folders', 'notebooks', 'pdf_documents',
    'pages', 'fonts', 'notes', 'calendar_events'
  ]
  loop
    execute format(
      'create trigger set_sync_columns before insert or update on public.%I
         for each row execute function private.set_sync_columns()', t);

    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on table public.%I from anon', t);

    execute format(
      'create policy "owner can select" on public.%I for select to authenticated
         using ((select auth.uid()) = owner_id)', t);
    execute format(
      'create policy "owner can update" on public.%I for update to authenticated
         using ((select auth.uid()) = owner_id)
         with check ((select auth.uid()) = owner_id)', t);
  end loop;

  -- Insert/Delete für alles außer profiles (das legt der Trigger an,
  -- gelöscht wird es mit dem Account).
  foreach t in array array[
    'folders', 'notebooks', 'pdf_documents',
    'pages', 'fonts', 'notes', 'calendar_events'
  ]
  loop
    execute format('grant select, insert, update, delete on table public.%I to authenticated', t);
    execute format(
      'create policy "owner can insert" on public.%I for insert to authenticated
         with check ((select auth.uid()) = owner_id)', t);
    execute format(
      'create policy "owner can delete" on public.%I for delete to authenticated
         using ((select auth.uid()) = owner_id)', t);
  end loop;
end;
$$;

grant select, update on table public.profiles to authenticated;

-- -----------------------------------------------------------------------------
-- 4. Profil bei Registrierung anlegen
--    security definer: läuft mit den Rechten des Funktions-Owners, weil der
--    neue Benutzer zum Zeitpunkt des Inserts noch keine Session hat.
--    search_path = '' verhindert, dass jemand Objekte "unterschiebt".
-- -----------------------------------------------------------------------------
create or replace function private.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, owner_id, display_name)
  values (
    new.id,
    new.id,
    coalesce(
      new.raw_user_meta_data ->> 'full_name',
      new.raw_user_meta_data ->> 'name',
      split_part(coalesce(new.email, ''), '@', 1)
    )
  );
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function private.handle_new_user();

-- -----------------------------------------------------------------------------
-- 5. Storage: private Buckets, Pfad beginnt immer mit "<owner_id>/"
-- -----------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('drawings', 'drawings', false,  50 * 1024 * 1024, null),
  ('pdfs',     'pdfs',     false, 200 * 1024 * 1024, array['application/pdf']),
  ('fonts',    'fonts',    false,  20 * 1024 * 1024, null),
  ('images',   'images',   false,  25 * 1024 * 1024,
     array['image/png', 'image/jpeg', 'image/heic', 'image/webp', 'image/gif'])
on conflict (id) do nothing;

-- storage.foldername('abc/def/x.bin') = {abc,def}; [1] ist der erste Ordner.
-- WICHTIG: auth.uid()::text ist kleingeschrieben – Swift's uuidString ist
-- GROSS. Der Client muss Pfade mit uuidString.lowercased() bauen
-- (InkCore/StoragePath.swift macht das).
create policy "owner can read own files"
  on storage.objects for select to authenticated
  using (
    bucket_id in ('drawings', 'pdfs', 'fonts', 'images')
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

create policy "owner can upload own files"
  on storage.objects for insert to authenticated
  with check (
    bucket_id in ('drawings', 'pdfs', 'fonts', 'images')
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

create policy "owner can update own files"
  on storage.objects for update to authenticated
  using (
    bucket_id in ('drawings', 'pdfs', 'fonts', 'images')
    and (storage.foldername(name))[1] = (select auth.uid())::text
  )
  with check (
    bucket_id in ('drawings', 'pdfs', 'fonts', 'images')
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

create policy "owner can delete own files"
  on storage.objects for delete to authenticated
  using (
    bucket_id in ('drawings', 'pdfs', 'fonts', 'images')
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

-- -----------------------------------------------------------------------------
-- 6. Realtime
-- 6a. Broadcast pro Seite: Topic "page:<page-uuid>", privater Kanal.
--     Nur wer die Seite besitzt, darf Striche senden/empfangen.
-- -----------------------------------------------------------------------------
create or replace function private.realtime_topic_id(prefix text)
returns uuid
language plpgsql
stable
set search_path = ''
as $$
declare
  topic text := realtime.topic();
begin
  if topic is null or topic not like prefix || ':%' then
    return null;
  end if;
  return substr(topic, char_length(prefix) + 2)::uuid;
exception
  when invalid_text_representation then
    return null;   -- "page:kein-uuid" → kein Zugriff statt Fehler
end;
$$;

grant usage on schema private to authenticated;
grant execute on function private.realtime_topic_id(text) to authenticated;

create policy "page owner can receive page broadcasts"
  on realtime.messages for select to authenticated
  using (
    realtime.messages.extension = 'broadcast'
    and exists (
      select 1 from public.pages p
      where p.id = (select private.realtime_topic_id('page'))
        and p.owner_id = (select auth.uid())
    )
  );

create policy "page owner can send page broadcasts"
  on realtime.messages for insert to authenticated
  with check (
    realtime.messages.extension = 'broadcast'
    and exists (
      select 1 from public.pages p
      where p.id = (select private.realtime_topic_id('page'))
        and p.owner_id = (select auth.uid())
    )
  );

-- 6b. Postgres Changes für die Bibliothek: andere Geräte erfahren sofort,
--     dass sich Ordner/Notizbücher/... geändert haben. RLS gilt auch hier.
alter publication supabase_realtime add table
  public.folders, public.notebooks, public.pdf_documents, public.pages,
  public.fonts, public.notes, public.calendar_events;
