-- À coller dans Supabase : menu « SQL Editor » > « New query » > « Run ».
-- Crée la table des scores, les règles d'accès et la vue du classement.

create table if not exists public.scores (
  id         bigint generated always as identity primary key,
  mode       text   not null check (mode in ('chrono','survie','subite','daily')),
  day        date,
  pid        text   not null check (char_length(pid) between 8 and 64),
  name       text   not null check (char_length(name) between 2 and 16),
  score      int    not null check (score between 1 and 100000),
  streak     int    not null default 0 check (streak between 0 and 1000),
  created_at timestamptz not null default now(),
  check ((mode = 'daily') = (day is not null))
);

create index if not exists scores_mode_day_score on public.scores (mode, day, score desc);

alter table public.scores enable row level security;

drop policy if exists "lecture publique" on public.scores;
create policy "lecture publique" on public.scores
  for select to anon, authenticated using (true);

-- Tout le monde peut ajouter un score ; le défi du jour n'accepte que la date UTC d'aujourd'hui.
drop policy if exists "ajout public" on public.scores;
create policy "ajout public" on public.scores
  for insert to anon, authenticated
  with check (mode <> 'daily' or day = (now() at time zone 'utc')::date);

grant select, insert on public.scores to anon, authenticated;

-- Classement : le meilleur score de chaque joueur, par mode (et par jour pour le défi du jour).
create or replace view public.best_scores as
select distinct on (mode, day, pid)
       mode, day, pid, name, score, streak, created_at
from public.scores
order by mode, day, pid, score desc, created_at asc;

grant select on public.best_scores to anon, authenticated;
