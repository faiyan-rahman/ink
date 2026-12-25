-- Fokus-Missionen zählen pro Tag mit und machen ihn zum Lerntag.
alter table public.study_days
  add column missions integer not null default 0 check (missions >= 0),
  add column focus_minutes integer not null default 0 check (focus_minutes >= 0);
