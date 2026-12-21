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
