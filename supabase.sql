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

-- Classement Classé : l'Elo ACTUEL de chaque joueur (sa dernière valeur), pas son meilleur.
create or replace view public.ranked_current as
select distinct on (pid) pid, name, score, streak, created_at
from public.scores
where mode = 'ranked'
order by pid, created_at desc, id desc;

grant select on public.ranked_current to anon, authenticated;

-- ============ Classé : matchmaking et duels 1 contre 1 (à coller aussi dans « SQL Editor ») ============
-- Les tables ne sont pas lisibles directement : tout passe par les 3 fonctions ci-dessous.
create table if not exists public.mm_queue (
  pid       text primary key check (char_length(pid) between 8 and 64),
  name      text not null check (char_length(name) between 2 and 16),
  elo       int  not null check (elo between 0 and 10000),
  joined_at timestamptz not null default now(),
  last_seen timestamptz not null default now()
);

create table if not exists public.mm_matches (
  id         bigint generated always as identity primary key,
  p1 text not null, n1 text not null, e1 int not null, s1 int not null default 0, d1 boolean not null default false,
  p2 text not null, n2 text not null, e2 int not null, s2 int not null default 0, d2 boolean not null default false,
  seed       text not null default md5(random()::text),
  start_at   timestamptz not null,
  created_at timestamptz not null default now()
);
create index if not exists mm_matches_p1 on public.mm_matches (p1, id desc);
create index if not exists mm_matches_p2 on public.mm_matches (p2, id desc);

alter table public.mm_queue   enable row level security;
alter table public.mm_matches enable row level security;
revoke all on public.mm_queue, public.mm_matches from anon, authenticated;

create or replace function public.mm_view(m public.mm_matches, p_pid text)
returns json language sql stable security definer set search_path = public as $$
  select json_build_object(
    'id', m.id, 'seed', m.seed,
    'start_in', extract(epoch from (m.start_at - now())),
    'opp_name', case when m.p1 = p_pid then m.n2 else m.n1 end,
    'opp_elo',  case when m.p1 = p_pid then m.e2 else m.e1 end);
$$;

-- Cherche un adversaire (à rappeler toutes les 2 s) : renvoie le duel quand il est trouvé, sinon {"wait":true}.
create or replace function public.mm_join(p_pid text, p_name text, p_elo int)
returns json language plpgsql security definer set search_path = public as $$
declare
  m public.mm_matches; o public.mm_queue; me public.mm_queue; w numeric;
begin
  if p_pid is null or char_length(p_pid) not between 8 and 64
     or p_name is null or char_length(p_name) not between 2 and 16 then
    raise exception 'pseudo ou identifiant invalide';
  end if;
  p_elo := greatest(0, least(coalesce(p_elo, 1000), 10000));
  perform pg_advisory_xact_lock(724001);   -- un seul appariement à la fois
  delete from public.mm_queue   where last_seen  < now() - interval '12 seconds';
  delete from public.mm_matches where created_at < now() - interval '1 day';
  -- un adversaire m'a déjà trouvé et le duel n'a pas encore commencé ?
  select * into m from public.mm_matches
    where (p1 = p_pid or p2 = p_pid) and start_at > now() order by id desc limit 1;
  if found then
    delete from public.mm_queue where pid = p_pid;
    return public.mm_view(m, p_pid);
  end if;
  insert into public.mm_queue (pid, name, elo) values (p_pid, p_name, p_elo)
    on conflict (pid) do update set name = excluded.name, elo = excluded.elo, last_seen = now();
  select * into me from public.mm_queue where pid = p_pid;
  w := extract(epoch from now() - me.joined_at);
  -- écart d'Elo accepté : 150, +25 par seconde d'attente (le plus patient des deux compte)
  select * into o from public.mm_queue q
    where q.pid <> p_pid
      and abs(q.elo - p_elo) <= 150 + 25 * greatest(w, extract(epoch from now() - q.joined_at))
    order by abs(q.elo - p_elo), q.joined_at limit 1;
  if not found then
    return json_build_object('wait', true);
  end if;
  delete from public.mm_queue where pid in (p_pid, o.pid);
  insert into public.mm_matches (p1, n1, e1, p2, n2, e2, start_at)
    values (o.pid, o.name, o.elo, p_pid, p_name, p_elo, now() + interval '7 seconds')
    returning * into m;
  return public.mm_view(m, p_pid);
end $$;

-- Quitte la file d'attente.
create or replace function public.mm_leave(p_pid text)
returns void language sql security definer set search_path = public as $$
  delete from public.mm_queue where pid = p_pid;
$$;

-- Envoie mon score (p_done = true à la fin) et renvoie celui de l'adversaire.
create or replace function public.mm_sync(p_id bigint, p_pid text, p_score int, p_done boolean)
returns json language plpgsql security definer set search_path = public as $$
declare
  m public.mm_matches; sc int := greatest(0, least(coalesce(p_score, 0), 100000));
begin
  select * into m from public.mm_matches where id = p_id;
  if not found then return null; end if;
  if m.p1 = p_pid then
    update public.mm_matches set s1 = case when d1 then s1 else sc end, d1 = d1 or coalesce(p_done, false)
      where id = p_id returning * into m;
    return json_build_object('opp', m.s2, 'opp_done', m.d2);
  elsif m.p2 = p_pid then
    update public.mm_matches set s2 = case when d2 then s2 else sc end, d2 = d2 or coalesce(p_done, false)
      where id = p_id returning * into m;
    return json_build_object('opp', m.s1, 'opp_done', m.d1);
  end if;
  return null;
end $$;

grant execute on function public.mm_join(text, text, int)            to anon, authenticated;
grant execute on function public.mm_leave(text)                      to anon, authenticated;
grant execute on function public.mm_sync(bigint, text, int, boolean) to anon, authenticated;

-- ============ Dernière étape : rafraîchir l'API (corrige « table introuvable ») ============
grant usage on schema public to anon, authenticated;
notify pgrst, 'reload schema';
