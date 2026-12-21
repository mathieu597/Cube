-- ============ Comptes (e-mail + mot de passe) et menu admin ============
-- AVANT de lancer ce fichier : dans Supabase, « Authentication » > « Users » > « Add user » > « Create new user »,
-- avec l'adresse m01855935@gmail.com, ton mot de passe, et la case « Auto Confirm User » cochée.
-- Ensuite : « SQL Editor » > « New query » > colle tout ce fichier > « Run ».
-- (supabase.sql doit déjà avoir été lancé.)

do $$ begin
  if not exists (select 1 from auth.users where lower(email) = 'm01855935@gmail.com' and email_confirmed_at is not null) then
    raise exception 'Crée d''abord le compte m01855935@gmail.com (Authentication > Users > Add user), puis relance.';
  end if;
end $$;

-- Sauvegarde en ligne : une ligne par compte, lisible et modifiable par son propriétaire seulement.
create table if not exists public.saves (
  user_id uuid primary key references auth.users(id) on delete cascade,
  data jsonb not null,
  rev bigint not null default 1,
  updated_at timestamptz not null default now()
);
alter table public.saves enable row level security;
revoke all on public.saves from anon, authenticated;
grant select on public.saves to authenticated;
drop policy if exists saves_own on public.saves;
create policy saves_own on public.saves for select to authenticated using (user_id = auth.uid());

-- Enregistre si personne n'a écrit depuis la version p_rev ; renvoie le nouveau numéro, ou null en cas de conflit.
create or replace function public.save_put(p_data jsonb, p_rev bigint)
returns bigint language plpgsql security definer set search_path = public as $$
declare n bigint;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' or octet_length(p_data::text) > 400000 then
    raise exception 'Sauvegarde invalide';
  end if;
  if coalesce(p_rev, 0) = 0 then
    insert into public.saves (user_id, data) values (auth.uid(), p_data)
      on conflict (user_id) do nothing returning rev into n;
  else
    update public.saves set data = p_data, rev = rev + 1, updated_at = now()
      where user_id = auth.uid() and rev = p_rev returning rev into n;
  end if;
  return n;
end $$;
revoke all on function public.save_put(jsonb, bigint) from public, anon;
grant execute on function public.save_put(jsonb, bigint) to authenticated;

-- Supprime l'ancien système à mot de passe admin.
drop function if exists public.adm_check(text);
drop function if exists public.adm_stats(text);
drop function if exists public.adm_recent(text, int);
drop function if exists public.adm_del_score(text, bigint);
drop function if exists public.adm_find(text, text);
drop function if exists public.adm_del_scores(text, text);
drop function if exists public.adm_grant_paid(text, text);
drop function if exists public.adm_auth(text);
drop table if exists public.admin_secret;
drop table if exists public.admin_tries;

-- Admin = connecté avec CETTE adresse, confirmée.
create or replace function public.adm_check()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from auth.users
                 where id = auth.uid() and lower(email) = 'm01855935@gmail.com' and email_confirmed_at is not null)
$$;

create or replace function public.adm_stats()
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  if not public.adm_check() then raise exception 'Accès refusé'; end if;
  return jsonb_build_object(
    'scores',   (select count(*) from public.scores),
    'players',  (select count(*) from public.players),
    'listings', (select count(*) from public.market where sold = false and closed = false),
    'sales',    (select count(*) from public.market_sales),
    'matches',  (select count(*) from public.mm_matches)
  );
end $$;

create or replace function public.adm_recent(p_limit int default 30)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  if not public.adm_check() then raise exception 'Accès refusé'; end if;
  return coalesce((select jsonb_agg(x) from (
    select id, mode, name, score, pid, created_at
    from public.scores order by created_at desc, id desc
    limit least(greatest(coalesce(p_limit, 30), 1), 100)) x), '[]'::jsonb);
end $$;

create or replace function public.adm_del_score(p_id bigint)
returns int language plpgsql security definer set search_path = public, extensions as $$
declare n int;
begin
  if not public.adm_check() then raise exception 'Accès refusé'; end if;
  delete from public.scores where id = p_id;
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function public.adm_find(p_q text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  if not public.adm_check() then raise exception 'Accès refusé'; end if;
  return coalesce((select jsonb_agg(x) from (
    select pid, name,
           (select count(*) from public.scores s where s.pid = p.pid) as scores
    from public.players p
    where lower(name) like lower(replace(replace(coalesce(p_q, ''), '%', ''), '_', '')) || '%'
    order by updated_at desc limit 10) x), '[]'::jsonb);
end $$;

create or replace function public.adm_del_scores(p_pid text)
returns int language plpgsql security definer set search_path = public, extensions as $$
declare n int;
begin
  if not public.adm_check() then raise exception 'Accès refusé'; end if;
  delete from public.scores where pid = p_pid;
  get diagnostics n = row_count;
  return n;
end $$;

-- Débloque le skin payant pour un joueur (remplace l'insertion manuelle dans « purchases »).
create or replace function public.adm_grant_paid(p_pid text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if not public.adm_check() then raise exception 'Accès refusé'; end if;
  insert into public.purchases (pid, item) values (p_pid, 'bigbang') on conflict do nothing;
end $$;

revoke all on function public.adm_check() from public, anon;
grant execute on function public.adm_check() to authenticated;
revoke all on function public.adm_stats() from public, anon;
grant execute on function public.adm_stats() to authenticated;
revoke all on function public.adm_recent(int) from public, anon;
grant execute on function public.adm_recent(int) to authenticated;
revoke all on function public.adm_del_score(bigint) from public, anon;
grant execute on function public.adm_del_score(bigint) to authenticated;
revoke all on function public.adm_find(text) from public, anon;
grant execute on function public.adm_find(text) to authenticated;
revoke all on function public.adm_del_scores(text) from public, anon;
grant execute on function public.adm_del_scores(text) to authenticated;
revoke all on function public.adm_grant_paid(text) from public, anon;
grant execute on function public.adm_grant_paid(text) to authenticated;
