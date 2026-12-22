-- À coller dans Supabase : menu « SQL Editor » > « New query » > « Run ».
-- Crée la table des scores, les règles d'accès et la vue du classement.

create table if not exists public.scores (
  id         bigint generated always as identity primary key,
  mode       text   not null check (mode in ('chrono','survie','subite','daily')),
  day        date,
  pid        text   not null check (char_length(pid) between 8 and 64),
  name       text   not null check (char_length(name) between 2 and 16),
  score      int    not null check (score between 1 and 1000000000),
  streak     int    not null default 0 check (streak between 0 and 1000000),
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

-- ============ Marché des skins v2 : prix fixe, enchères, courbes de prix ============
-- À coller dans « SQL Editor » puis « Run ». Sans risque si tu avais déjà collé l'ancien marché :
-- ça le met à jour (tes annonces existantes restent en vente à prix fixe).
create table if not exists public.market (
  id          bigint generated always as identity primary key,
  seller_pid  text    not null check (char_length(seller_pid) between 8 and 64),
  seller_name text    not null check (char_length(seller_name) between 2 and 16),
  kind        text    not null check (kind in ('c','b')),
  item        text    not null check (char_length(item) between 2 and 24),
  price       int,                                   -- prix d'achat instantané (vide = enchère sans achat instantané)
  sold        boolean not null default false,
  buyer_pid   text,
  claimed     boolean not null default false,        -- le vendeur a récupéré ses éclats (ou son skin si invendu)
  created_at  timestamptz not null default now()
);
alter table public.market add column if not exists start_price   int;
alter table public.market add column if not exists ends_at       timestamptz;          -- fin de l'enchère (vide = prix fixe)
alter table public.market add column if not exists high_bid      int;
alter table public.market add column if not exists high_pid      text;
alter table public.market add column if not exists high_name     text;
alter table public.market add column if not exists bids          int     not null default 0;
alter table public.market add column if not exists sale_price    int;
alter table public.market add column if not exists buyer_claimed boolean not null default true;
alter table public.market add column if not exists closed        boolean not null default false;  -- enchère finie sans offre
alter table public.market alter column price drop not null;
alter table public.market drop constraint if exists market_price_check;
alter table public.market add constraint market_price_check check (price is null or price between 1 and 99999);
alter table public.market drop constraint if exists market_mode_check;
alter table public.market add constraint market_mode_check
  check (price is not null or (start_price is not null and ends_at is not null));
create index if not exists market_open   on public.market (sold, created_at desc);
create index if not exists market_seller on public.market (seller_pid);
alter table public.market enable row level security;

-- Lecture publique ; toutes les écritures passent désormais par les fonctions mk_* ci-dessous.
drop policy if exists "marche lecture" on public.market;
create policy "marche lecture" on public.market for select to anon, authenticated using (true);
drop policy if exists "marche annonce"   on public.market;
drop policy if exists "marche achat"     on public.market;
drop policy if exists "marche encaisser" on public.market;
drop policy if exists "marche retrait"   on public.market;
revoke insert, update, delete on public.market from anon, authenticated;
revoke update (sold, buyer_pid, claimed) on public.market from anon, authenticated;
grant select on public.market to anon, authenticated;

-- Historique des ventes : alimente la courbe de prix de chaque skin.
create table if not exists public.market_sales (
  id         bigint generated always as identity primary key,
  kind       text not null check (kind in ('c','b')),
  item       text not null check (char_length(item) between 2 and 24),
  price      int  not null check (price >= 1),
  created_at timestamptz not null default now()
);
create index if not exists market_sales_item on public.market_sales (kind, item, created_at);
alter table public.market_sales enable row level security;
drop policy if exists "ventes lecture" on public.market_sales;
create policy "ventes lecture" on public.market_sales for select to anon, authenticated using (true);
revoke insert, update, delete on public.market_sales from anon, authenticated;
grant select on public.market_sales to anon, authenticated;
-- Reprend les anciennes ventes à prix fixe (une seule fois).
insert into public.market_sales (kind, item, price, created_at)
  select kind, item, price, created_at from public.market
  where sold and price is not null and not exists (select 1 from public.market_sales);

-- Termine les enchères arrivées à échéance (appelée par le jeu à chaque ouverture du marché).
create or replace function public.mk_sweep()
returns void language plpgsql security definer set search_path = public as $$
declare r public.market;
begin
  for r in select * from public.market
           where sold = false and closed = false and ends_at is not null and ends_at <= now()
           for update skip locked
  loop
    if r.high_pid is not null then
      update public.market set sold = true, buyer_pid = r.high_pid, sale_price = r.high_bid, buyer_claimed = false
        where id = r.id;
      insert into public.market_sales (kind, item, price) values (r.kind, r.item, r.high_bid);
    else
      update public.market set closed = true where id = r.id;
    end if;
  end loop;
  delete from public.market
    where (sold or closed) and claimed and buyer_claimed and created_at < now() - interval '30 days';
end $$;

-- Met en vente p_qty exemplaires : prix fixe (p_buy seul) ou enchère (p_start + p_minutes, p_buy = achat instantané optionnel).
create or replace function public.mk_list(p_pid text, p_name text, p_kind text, p_item text,
                                          p_qty int, p_buy int, p_start int, p_minutes int)
returns int language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if p_pid is null or char_length(p_pid) not between 8 and 64
     or p_name is null or char_length(p_name) not between 2 and 16 then
    raise exception 'pseudo ou identifiant invalide';
  end if;
  if p_kind is null or p_kind not in ('c','b') or p_item is null or char_length(p_item) not between 2 and 24 then
    raise exception 'skin invalide';
  end if;
  if p_qty is null or p_qty < 1 or p_qty > 20 then raise exception 'quantité invalide (1 à 20)'; end if;
  if p_buy is not null and p_buy not between 1 and 99999 then raise exception 'prix invalide (1 à 99999)'; end if;
  if p_start is null and p_buy is null then raise exception 'il faut un prix ou une mise de départ'; end if;
  if p_start is not null then
    if p_start not between 1 and 99999 then raise exception 'mise de départ invalide (1 à 99999)'; end if;
    if p_minutes is null or p_minutes not between 5 and 4320 then raise exception 'durée invalide'; end if;
    if p_buy is not null and p_buy <= p_start then
      raise exception 'le prix d’achat instantané doit dépasser la mise de départ';
    end if;
  end if;
  select count(*) into n from public.market where seller_pid = p_pid and sold = false and closed = false;
  if n + p_qty > 100 then raise exception 'trop d’annonces en cours (100 maximum)'; end if;
  insert into public.market (seller_pid, seller_name, kind, item, price, start_price, ends_at)
    select p_pid, p_name, p_kind, p_item, p_buy, p_start,
           case when p_start is null then null else now() + make_interval(mins => p_minutes) end
    from generate_series(1, p_qty);
  return p_qty;
end $$;

-- Achat instantané au prix fixé par le vendeur.
create or replace function public.mk_buy(p_id bigint, p_pid text)
returns json language plpgsql security definer set search_path = public as $$
declare r public.market;
begin
  if p_pid is null or char_length(p_pid) not between 8 and 64 then raise exception 'identifiant invalide'; end if;
  select * into r from public.market where id = p_id for update;
  if not found or r.sold or r.closed or r.price is null then return json_build_object('ok', false, 'err', 'gone'); end if;
  if r.seller_pid = p_pid then return json_build_object('ok', false, 'err', 'own'); end if;
  if r.ends_at is not null and r.ends_at <= now() then return json_build_object('ok', false, 'err', 'ended'); end if;
  update public.market set sold = true, buyer_pid = p_pid, sale_price = r.price, buyer_claimed = true where id = p_id;
  insert into public.market_sales (kind, item, price) values (r.kind, r.item, r.price);
  return json_build_object('ok', true, 'price', r.price);
end $$;

-- Enchère : au moins la mise de départ, puis +5 % (1 éclat minimum) ; une offre dans les 30 dernières secondes prolonge de 30 s.
create or replace function public.mk_bid(p_id bigint, p_pid text, p_name text, p_amount int)
returns json language plpgsql security definer set search_path = public as $$
declare r public.market; minb int;
begin
  if p_pid is null or char_length(p_pid) not between 8 and 64
     or p_name is null or char_length(p_name) not between 2 and 16 then
    raise exception 'pseudo ou identifiant invalide';
  end if;
  select * into r from public.market where id = p_id for update;
  if not found or r.sold or r.closed or r.ends_at is null then return json_build_object('ok', false, 'err', 'gone'); end if;
  if r.ends_at <= now() then return json_build_object('ok', false, 'err', 'ended'); end if;
  if r.seller_pid = p_pid then return json_build_object('ok', false, 'err', 'own'); end if;
  if r.high_pid = p_pid then return json_build_object('ok', false, 'err', 'self'); end if;
  minb := case when r.high_bid is null then r.start_price
               else r.high_bid + greatest(1, ceil(r.high_bid * 0.05)::int) end;
  if r.price is not null and minb >= r.price then return json_build_object('ok', false, 'err', 'buynow'); end if;
  if p_amount is null or p_amount < minb then return json_build_object('ok', false, 'err', 'low', 'min', minb); end if;
  if r.price is not null and p_amount >= r.price then return json_build_object('ok', false, 'err', 'buynow'); end if;
  update public.market
     set high_bid = p_amount, high_pid = p_pid, high_name = p_name, bids = bids + 1,
         ends_at = case when ends_at - now() < interval '30 seconds' then now() + interval '30 seconds' else ends_at end
   where id = p_id;
  return json_build_object('ok', true);
end $$;

-- Retire une annonce tant qu'elle n'est pas vendue et qu'aucune offre n'a été faite.
create or replace function public.mk_withdraw(p_id bigint, p_pid text)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  delete from public.market
   where id = p_id and seller_pid = p_pid and sold = false and closed = false and high_pid is null;
  return found;
end $$;

-- Le vendeur récupère ses éclats (vente) ou son skin (enchère sans offre). Ne marche qu'une fois.
create or replace function public.mk_claim_seller(p_id bigint, p_pid text)
returns json language plpgsql security definer set search_path = public as $$
declare r public.market;
begin
  update public.market set claimed = true
   where id = p_id and seller_pid = p_pid and claimed = false and (sold or closed)
   returning * into r;
  if not found then return null; end if;
  return json_build_object('gain', case when r.sold then coalesce(r.sale_price, r.price) else 0 end, 'back', not r.sold);
end $$;

-- Le gagnant d'une enchère récupère son skin. Ne marche qu'une fois.
create or replace function public.mk_claim_buyer(p_id bigint, p_pid text)
returns json language plpgsql security definer set search_path = public as $$
declare r public.market;
begin
  update public.market set buyer_claimed = true
   where id = p_id and buyer_pid = p_pid and sold and buyer_claimed = false
   returning * into r;
  if not found then return null; end if;
  return json_build_object('kind', r.kind, 'item', r.item, 'price', r.sale_price);
end $$;

grant execute on function public.mk_sweep()                                                   to anon, authenticated;
grant execute on function public.mk_list(text, text, text, text, int, int, int, int)          to anon, authenticated;
grant execute on function public.mk_buy(bigint, text)                                         to anon, authenticated;
grant execute on function public.mk_bid(bigint, text, text, int)                              to anon, authenticated;
grant execute on function public.mk_withdraw(bigint, text)                                    to anon, authenticated;
grant execute on function public.mk_claim_seller(bigint, text)                                to anon, authenticated;
grant execute on function public.mk_claim_buyer(bigint, text)                                 to anon, authenticated;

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
  m public.mm_matches; sc int := greatest(0, least(coalesce(p_score, 0), 1000000000));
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

-- ============ Amis (demandes réciproques) et échanges entre amis ============
-- À coller aussi dans « SQL Editor » puis « Run ». Sans risque : rien n'est supprimé.
-- Les tables ne sont pas lisibles directement : tout passe par les fonctions pl_*, fr_* et tr_*.

-- Annuaire des joueurs : chaque joueur qui a un pseudo s'y inscrit tout seul, donc on peut le trouver
-- même s'il n'a encore fait aucun score.
create table if not exists public.players (
  pid        text primary key check (char_length(pid) between 8 and 64),
  name       text not null check (char_length(name) between 2 and 16),
  updated_at timestamptz not null default now()
);
create index if not exists players_name on public.players (lower(name) text_pattern_ops);
alter table public.players enable row level security;
revoke all on public.players from anon, authenticated;

-- Amitiés : a_pid envoie la demande à b_pid ; elle devient une amitié quand b_pid accepte.
create table if not exists public.friendships (
  a_pid      text not null check (char_length(a_pid) between 8 and 64),
  b_pid      text not null check (char_length(b_pid) between 8 and 64),
  status     text not null default 'pending' check (status in ('pending','accepted')),
  created_at timestamptz not null default now(),
  primary key (a_pid, b_pid),
  check (a_pid <> b_pid)
);
create index if not exists friendships_b on public.friendships (b_pid);
alter table public.friendships enable row level security;
revoke all on public.friendships from anon, authenticated;

-- Échanges : chaque côté propose des skins (give / want) et des éclats.
create table if not exists public.trades (
  id           bigint generated always as identity primary key,
  from_pid     text not null,
  from_name    text not null,
  to_pid       text not null,
  to_name      text not null,
  give         jsonb not null default '[]'::jsonb,   -- ce que from_pid donne : [{k:'c'|'b', i:'id', n:quantité}]
  want         jsonb not null default '[]'::jsonb,   -- ce que from_pid demande à to_pid
  give_gems    int  not null default 0 check (give_gems between 0 and 99999),
  want_gems    int  not null default 0 check (want_gems between 0 and 99999),
  status       text not null default 'pending' check (status in ('pending','accepted','declined','cancelled')),
  from_claimed boolean not null default false,       -- from_pid a récupéré son dû (ou ses objets si refusé / annulé)
  to_claimed   boolean not null default false,       -- to_pid a récupéré son dû
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);
create index if not exists trades_from on public.trades (from_pid);
create index if not exists trades_to   on public.trades (to_pid);
alter table public.trades enable row level security;
revoke all on public.trades from anon, authenticated;

-- Nom d'un joueur : annuaire, sinon dernier score, sinon « Joueur ».
create or replace function public.pl_name(p_pid text)
returns text language sql stable security definer set search_path = public as $$
  select coalesce(
    (select name from public.players where pid = p_pid),
    (select name from public.scores  where pid = p_pid order by created_at desc limit 1),
    'Joueur');
$$;

-- Inscrit (ou met à jour) le joueur dans l'annuaire.
create or replace function public.pl_register(p_pid text, p_name text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_pid is null or char_length(p_pid) not between 8 and 64
     or p_name is null or char_length(p_name) not between 2 and 16 then
    raise exception 'pseudo ou identifiant invalide';
  end if;
  insert into public.players (pid, name) values (p_pid, p_name)
  on conflict (pid) do update set name = excluded.name, updated_at = now();
end $$;

-- Cherche des joueurs dont le pseudo commence par p_q (10 résultats maximum, sans toi).
create or replace function public.pl_search(p_pid text, p_q text)
returns json language plpgsql security definer set search_path = public as $$
declare q text := lower(trim(coalesce(p_q, '')));
begin
  if char_length(q) < 2 or char_length(q) > 16 then return '[]'::json; end if;
  q := replace(replace(replace(q, '\', '\\'), '%', '\%'), '_', '\_');
  return coalesce((
    select json_agg(x) from (
      select pid, name from public.players
      where pid <> coalesce(p_pid, '') and lower(name) like q || '%' escape '\'
      order by (lower(name) = lower(trim(p_q))) desc, updated_at desc
      limit 10
    ) x), '[]'::json);
end $$;

-- Envoie une demande d'ami (ou accepte tout de suite si l'autre t'en avait déjà envoyé une).
create or replace function public.fr_request(p_pid text, p_to text)
returns json language plpgsql security definer set search_path = public as $$
declare r public.friendships;
begin
  if p_pid is null or char_length(p_pid) not between 8 and 64
     or p_to is null or char_length(p_to) not between 8 and 64 then
    raise exception 'identifiant invalide';
  end if;
  if p_pid = p_to then return json_build_object('ok', false, 'err', 'self'); end if;
  select * into r from public.friendships where a_pid = p_pid and b_pid = p_to;
  if found then return json_build_object('ok', true, 'status', r.status); end if;
  update public.friendships set status = 'accepted' where a_pid = p_to and b_pid = p_pid returning * into r;
  if found then return json_build_object('ok', true, 'status', 'accepted'); end if;
  if (select count(*) from public.friendships
       where (a_pid = p_pid or b_pid = p_pid) and status = 'accepted') >= 30 then
    return json_build_object('ok', false, 'err', 'full');
  end if;
  if (select count(*) from public.friendships where a_pid = p_pid and status = 'pending') >= 30 then
    return json_build_object('ok', false, 'err', 'toomany');
  end if;
  insert into public.friendships (a_pid, b_pid) values (p_pid, p_to);
  return json_build_object('ok', true, 'status', 'pending');
end $$;

-- Accepte ou refuse une demande reçue de p_from.
create or replace function public.fr_respond(p_pid text, p_from text, p_accept boolean)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  if p_accept then
    update public.friendships set status = 'accepted'
     where a_pid = p_from and b_pid = p_pid and status = 'pending';
  else
    delete from public.friendships where a_pid = p_from and b_pid = p_pid and status = 'pending';
  end if;
  return found;
end $$;

-- Retire un ami (ou annule une demande envoyée) ; les échanges en attente entre vous sont annulés.
create or replace function public.fr_remove(p_pid text, p_other text)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  update public.trades set status = 'cancelled', updated_at = now()
   where status = 'pending'
     and ((from_pid = p_pid and to_pid = p_other) or (from_pid = p_other and to_pid = p_pid));
  delete from public.friendships
   where (a_pid = p_pid and b_pid = p_other) or (a_pid = p_other and b_pid = p_pid);
  return found;
end $$;

-- Liste : amis (friend), demandes reçues (in) et demandes envoyées (out).
create or replace function public.fr_list(p_pid text)
returns json language plpgsql security definer set search_path = public as $$
begin
  return coalesce((
    select json_agg(x order by x.name) from (
      select o.pid, public.pl_name(o.pid) as name,
             case when f.status = 'accepted' then 'friend'
                  when f.b_pid = p_pid       then 'in'
                  else 'out' end as status
      from public.friendships f
      cross join lateral (select case when f.a_pid = p_pid then f.b_pid else f.a_pid end as pid) o
      where f.a_pid = p_pid or f.b_pid = p_pid
    ) x), '[]'::json);
end $$;

-- Vérifie une liste d'objets : 8 lignes maximum, {k:'c'|'b', i:'id', n:1 à 20}.
create or replace function public.tr_items_ok(j jsonb)
returns boolean language plpgsql immutable as $$
declare e jsonb;
begin
  if j is null or jsonb_typeof(j) <> 'array' or jsonb_array_length(j) > 8 then return false; end if;
  for e in select * from jsonb_array_elements(j) loop
    if jsonb_typeof(e) <> 'object' then return false; end if;
    if coalesce(e->>'k', '') not in ('c', 'b') then return false; end if;
    if char_length(coalesce(e->>'i', '')) not between 2 and 24 then return false; end if;
    if coalesce(e->>'n', '') !~ '^[0-9]{1,2}$' then return false; end if;
    if (e->>'n')::int not between 1 and 20 then return false; end if;
  end loop;
  return true;
end $$;

-- Propose un échange à un ami (il faut être amis tous les deux).
create or replace function public.tr_create(p_pid text, p_name text, p_to text,
                                            p_give jsonb, p_gg int, p_want jsonb, p_wg int)
returns json language plpgsql security definer set search_path = public as $$
declare nid bigint;
begin
  if p_pid is null or char_length(p_pid) not between 8 and 64
     or p_name is null or char_length(p_name) not between 2 and 16
     or p_to is null or char_length(p_to) not between 8 and 64 then
    raise exception 'pseudo ou identifiant invalide';
  end if;
  if not exists (select 1 from public.friendships
                  where status = 'accepted'
                    and ((a_pid = p_pid and b_pid = p_to) or (a_pid = p_to and b_pid = p_pid))) then
    return json_build_object('ok', false, 'err', 'notfriend');
  end if;
  if not public.tr_items_ok(p_give) or not public.tr_items_ok(p_want) then raise exception 'objets invalides'; end if;
  if coalesce(p_gg, 0) not between 0 and 99999 or coalesce(p_wg, 0) not between 0 and 99999 then
    raise exception 'éclats invalides (0 à 99999)';
  end if;
  if jsonb_array_length(p_give) = 0 and coalesce(p_gg, 0) = 0 then
    raise exception 'il faut proposer au moins un skin ou des éclats';
  end if;
  if (select count(*) from public.trades where from_pid = p_pid and status = 'pending') >= 10 then
    return json_build_object('ok', false, 'err', 'toomany');
  end if;
  insert into public.trades (from_pid, from_name, to_pid, to_name, give, want, give_gems, want_gems)
    values (p_pid, p_name, p_to, public.pl_name(p_to), p_give, p_want, coalesce(p_gg, 0), coalesce(p_wg, 0))
    returning id into nid;
  return json_build_object('ok', true, 'id', nid);
end $$;

-- Tes échanges (envoyés et reçus). Fait aussi le ménage : une proposition sans réponse expire au bout de 7 jours.
create or replace function public.tr_list(p_pid text)
returns json language plpgsql security definer set search_path = public as $$
begin
  update public.trades set status = 'cancelled', updated_at = now()
   where status = 'pending' and created_at < now() - interval '7 days';
  delete from public.trades
   where from_claimed and (to_claimed or status <> 'accepted') and updated_at < now() - interval '14 days';
  return coalesce((
    select json_agg(x order by x.id desc) from (
      select id, from_pid, from_name, to_pid, to_name, give, want,
             give_gems as gg, want_gems as wg, status, from_claimed, to_claimed, created_at
      from public.trades
      where (from_pid = p_pid or to_pid = p_pid) and created_at > now() - interval '30 days'
      order by id desc limit 60
    ) x), '[]'::json);
end $$;

-- Le destinataire accepte. Les objets passent ensuite par tr_claim (une seule fois chacun).
create or replace function public.tr_accept(p_id bigint, p_pid text)
returns json language plpgsql security definer set search_path = public as $$
declare r public.trades;
begin
  select * into r from public.trades where id = p_id for update;
  if not found or r.to_pid <> p_pid or r.status <> 'pending' then
    return json_build_object('ok', false, 'err', 'gone');
  end if;
  if not exists (select 1 from public.friendships
                  where status = 'accepted'
                    and ((a_pid = r.from_pid and b_pid = r.to_pid) or (a_pid = r.to_pid and b_pid = r.from_pid))) then
    return json_build_object('ok', false, 'err', 'notfriend');
  end if;
  update public.trades set status = 'accepted', updated_at = now() where id = p_id;
  return json_build_object('ok', true);
end $$;

create or replace function public.tr_decline(p_id bigint, p_pid text)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  update public.trades set status = 'declined', updated_at = now()
   where id = p_id and to_pid = p_pid and status = 'pending';
  return found;
end $$;

create or replace function public.tr_cancel(p_id bigint, p_pid text)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  update public.trades set status = 'cancelled', updated_at = now()
   where id = p_id and from_pid = p_pid and status = 'pending';
  return found;
end $$;

-- Récupère ce qui t'est dû, une seule fois :
--  * envoyeur, échange accepté  -> ce qu'il avait demandé ;
--  * envoyeur, refusé / annulé  -> ses propres objets rendus ;
--  * destinataire, accepté      -> ce que l'envoyeur donnait.
create or replace function public.tr_claim(p_id bigint, p_pid text)
returns json language plpgsql security definer set search_path = public as $$
declare r public.trades;
begin
  select * into r from public.trades where id = p_id for update;
  if not found then return null; end if;
  if r.from_pid = p_pid and not r.from_claimed and r.status <> 'pending' then
    update public.trades set from_claimed = true where id = p_id;
    if r.status = 'accepted' then
      return json_build_object('role', 'from', 'items', r.want, 'gems', r.want_gems, 'back', false, 'with', r.to_name);
    end if;
    return json_build_object('role', 'from', 'items', r.give, 'gems', r.give_gems, 'back', true, 'with', r.to_name);
  elsif r.to_pid = p_pid and r.status = 'accepted' and not r.to_claimed then
    update public.trades set to_claimed = true where id = p_id;
    return json_build_object('role', 'to', 'items', r.give, 'gems', r.give_gems, 'back', false, 'with', r.from_name);
  end if;
  return null;
end $$;

grant execute on function public.pl_name(text)                                                 to anon, authenticated;
grant execute on function public.pl_register(text, text)                                       to anon, authenticated;
grant execute on function public.pl_search(text, text)                                         to anon, authenticated;
grant execute on function public.fr_request(text, text)                                        to anon, authenticated;
grant execute on function public.fr_respond(text, text, boolean)                               to anon, authenticated;
grant execute on function public.fr_remove(text, text)                                         to anon, authenticated;
grant execute on function public.fr_list(text)                                                 to anon, authenticated;
grant execute on function public.tr_items_ok(jsonb)                                            to anon, authenticated;
grant execute on function public.tr_create(text, text, text, jsonb, int, jsonb, int)           to anon, authenticated;
grant execute on function public.tr_list(text)                                                 to anon, authenticated;
grant execute on function public.tr_accept(bigint, text)                                       to anon, authenticated;
grant execute on function public.tr_decline(bigint, text)                                      to anon, authenticated;
grant execute on function public.tr_cancel(bigint, text)                                       to anon, authenticated;
grant execute on function public.tr_claim(bigint, text)                                        to anon, authenticated;

-- ============ Scores au-delà de 100 000 (bases déjà créées) ============
alter table public.scores drop constraint if exists scores_score_check;
alter table public.scores add constraint scores_score_check check (score between 1 and 1000000000);
alter table public.scores drop constraint if exists scores_streak_check;
alter table public.scores add constraint scores_streak_check check (streak between 0 and 1000000);

-- ============ Échanges : voir la collection d'un ami ============
alter table public.players add column if not exists inv jsonb;

create or replace function public.pl_set_inv(p_pid text, p_inv jsonb)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_inv is null or jsonb_typeof(p_inv) <> 'object' or pg_column_size(p_inv) > 20000 then
    raise exception 'collection invalide';
  end if;
  update public.players set inv = p_inv, updated_at = now() where pid = p_pid;
end $$;

-- Renvoie la collection d'un ami (null s'il ne l'a pas encore envoyée ou si vous n'êtes pas amis).
create or replace function public.pl_inv(p_pid text, p_friend text)
returns json language sql security definer set search_path = public as $$
  select inv::json from public.players
  where pid = p_friend and exists (
    select 1 from public.friendships f where f.status = 'accepted'
      and ((f.a_pid = p_pid and f.b_pid = p_friend) or (f.a_pid = p_friend and f.b_pid = p_pid)));
$$;

grant execute on function public.pl_set_inv(text, jsonb) to anon, authenticated;
grant execute on function public.pl_inv(text, text) to anon, authenticated;

-- ============ Achats du skin payant ============
-- Le jeu peut seulement LIRE cette table : toi seul ajoutes les lignes, après avoir reçu le paiement.
create table if not exists public.purchases (
  pid text not null, item text not null, created_at timestamptz not null default now(),
  primary key (pid, item)
);
alter table public.purchases enable row level security;
revoke all on public.purchases from anon, authenticated;
grant select on public.purchases to anon, authenticated;
drop policy if exists purchases_read on public.purchases;
create policy purchases_read on public.purchases for select to anon, authenticated using (true);
-- Pour débloquer un joueur :
-- insert into public.purchases (pid, item) values ('IDENTIFIANT_DU_JOUEUR', 'bigbang');

-- Le skin payant ne peut être ni vendu ni échangé, même en appelant la base directement.
alter table public.market drop constraint if exists market_sans_payant;
alter table public.market add constraint market_sans_payant
  check (item not in ('bigbang','origami','zero','phenix','abysses','circuit','portail')) not valid;
alter table public.trades drop constraint if exists trades_sans_payant;
alter table public.trades add constraint trades_sans_payant
  check (not (give @> '[{"i":"bigbang"}]' or want @> '[{"i":"bigbang"}]' or give @> '[{"i":"origami"}]' or want @> '[{"i":"origami"}]' or give @> '[{"i":"zero"}]' or want @> '[{"i":"zero"}]' or give @> '[{"i":"phenix"}]' or want @> '[{"i":"phenix"}]' or give @> '[{"i":"abysses"}]' or want @> '[{"i":"abysses"}]' or give @> '[{"i":"circuit"}]' or want @> '[{"i":"circuit"}]' or give @> '[{"i":"portail"}]' or want @> '[{"i":"portail"}]')) not valid;

-- Joueurs en ligne (compteur affiché sur l'accueil)
create table if not exists public.online (
  pid text primary key,
  last_seen timestamptz not null default now()
);
alter table public.online enable row level security;
revoke all on public.online from anon, authenticated;

create or replace function public.online_ping(p_pid text)
returns int language plpgsql security definer set search_path = public as $$
begin
  if p_pid is null or length(p_pid) not between 8 and 64 then return 0; end if;
  insert into public.online (pid) values (p_pid)
    on conflict (pid) do update set last_seen = now();
  delete from public.online where last_seen < now() - interval '10 minutes';
  return (select count(*) from public.online where last_seen > now() - interval '60 seconds');
end $$;
grant execute on function public.online_ping(text) to anon, authenticated;
notify pgrst, 'reload schema';
