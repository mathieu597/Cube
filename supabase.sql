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

-- ============ Marché des skins (à coller aussi dans « SQL Editor ») ============
create table if not exists public.market (
  id          bigint generated always as identity primary key,
  seller_pid  text    not null check (char_length(seller_pid) between 8 and 64),
  seller_name text    not null check (char_length(seller_name) between 2 and 16),
  kind        text    not null check (kind in ('c','b')),
  item        text    not null check (char_length(item) between 2 and 24),
  price       int     not null check (price between 1 and 9999),
  sold        boolean not null default false,
  buyer_pid   text,
  claimed     boolean not null default false,
  created_at  timestamptz not null default now()
);
create index if not exists market_open on public.market (sold, created_at desc);
create index if not exists market_seller on public.market (seller_pid);
alter table public.market enable row level security;

drop policy if exists "marche lecture" on public.market;
create policy "marche lecture" on public.market for select to anon, authenticated using (true);
drop policy if exists "marche annonce" on public.market;
create policy "marche annonce" on public.market for insert to anon, authenticated
  with check (sold = false and claimed = false and buyer_pid is null);
-- achat : une annonce non vendue devient vendue
drop policy if exists "marche achat" on public.market;
create policy "marche achat" on public.market for update to anon, authenticated
  using (sold = false) with check (sold = true);
-- encaissement : le vendeur marque la vente comme récupérée
drop policy if exists "marche encaisser" on public.market;
create policy "marche encaisser" on public.market for update to anon, authenticated
  using (sold = true and claimed = false) with check (claimed = true);
-- retrait d'une annonce non vendue
drop policy if exists "marche retrait" on public.market;
create policy "marche retrait" on public.market for delete to anon, authenticated using (sold = false);

grant select, insert, delete on public.market to anon, authenticated;
grant update (sold, buyer_pid, claimed) on public.market to anon, authenticated;

-- ============ Mode Classé (Elo) : à coller aussi dans « SQL Editor » ============
-- Autorise le mode 'ranked' dans la table des scores (le score envoyé est alors l'Elo du joueur).
alter table public.scores drop constraint if exists scores_mode_check;
alter table public.scores add constraint scores_mode_check
  check (mode in ('chrono','survie','subite','daily','ranked'));

-- ============ Dernière étape : rafraîchir l'API (corrige « table introuvable ») ============
grant usage on schema public to anon, authenticated;
notify pgrst, 'reload schema';
