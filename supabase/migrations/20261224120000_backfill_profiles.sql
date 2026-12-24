-- =============================================================================
-- 20261224120000_backfill_profiles.sql
-- Profile für Benutzer nachtragen, die sich registriert haben, BEVOR das
-- Schema im gehosteten Projekt lag. Der Trigger on_auth_user_created greift
-- nur bei neuen Registrierungen – ältere Accounts hätten sonst nie ein Profil.
--
-- Idempotent: "on conflict do nothing" – mehrfaches Ausführen schadet nicht.
-- Lokal (leeres auth.users) passiert einfach nichts.
-- =============================================================================
insert into public.profiles (id, owner_id, display_name)
select
  u.id,
  u.id,
  left(
    coalesce(
      u.raw_user_meta_data ->> 'full_name',
      u.raw_user_meta_data ->> 'name',
      split_part(coalesce(u.email, ''), '@', 1)
    ),
    100  -- profiles.display_name hat ein Limit von 100 Zeichen
  )
from auth.users u
on conflict (id) do nothing;
