-- =============================================================================
-- 20261225140000_favorite_planets.sql
-- Lieblingsplaneten: gilt auf allen Geräten.
-- Ältere App-Versionen schreiben die Spalte nicht, der Standardwert greift dann.
-- =============================================================================
alter table public.folders add column favorite boolean not null default false;
