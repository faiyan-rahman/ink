-- =============================================================================
-- 20261225120000_page_index.sql
-- Register und Lesezeichen: Eine Seite kann einen Kapitelnamen tragen und
-- ein Lesezeichen haben. Beides gilt auf allen Geräten.
--
-- Ältere App-Versionen schreiben diese Spalten nicht: Der Standardwert und
-- "null" greifen dann, deshalb darf diese Migration VOR dem App-Update laufen.
-- =============================================================================
alter table public.pages
  add column section_title text
    constraint pages_section_title_length check (char_length(section_title) <= 200),
  add column bookmarked boolean not null default false;
