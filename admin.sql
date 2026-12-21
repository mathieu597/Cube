-- ============ Menu admin : accès réservé à toi seul ============
-- À coller dans Supabase : « SQL Editor » > « New query » > « Run ».
-- ⚠️ Ne mets JAMAIS ton mot de passe dans un fichier du dépôt GitHub : tu ne le tapes qu'ici, dans l'éditeur SQL.
--
-- Principe : ton mot de passe admin est stocké HACHÉ dans la base (personne ne peut le lire, même avec la clé publique).
-- Chaque action admin envoie le mot de passe et la base le revérifie à chaque fois : même en trafiquant le jeu
-- dans son navigateur, un autre joueur ne peut rien faire sans connaître le mot de passe.

create extension if not exists pgcrypto with schema extensions;

create table if not exists public.admin_secret (
  id int primary key default 1 check (id = 1),
  h  text not null
);
create table if not exists public.admin_tries (t timestamptz not null default now());
alter table public.admin_secret enable row level security;
alter table public.admin_tries  enable row level security;
revoke all on public.admin_secret from anon, authenticated;
revoke all on public.admin_tries  from anon, authenticated;

-- 👉 ÉTAPE UNIQUE À FAIRE : remplace TON_MOT_DE_PASSE (au moins 12 caractères) puis lance cette ligne seule.
-- Pour changer de mot de passe plus tard, relance-la avec le nouveau.
-- insert into public.admin_secret (id, h) values (1, extensions.crypt('TON_MOT_DE_PASSE', extensions.gen_salt('bf')))
--   on conflict (id) do update set h = excluded.h;

-- Vérifie le mot de passe. Bloque 10 minutes après 8 échecs (anti-devinette).
create or replace function public.adm_auth(p_secret text)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
declare ok boolean;
begin
  delete from public.admin_tries where t < now() - interval '1 day';
  if (select count(*) from public.admin_tries where t > now() - interval '10 minutes') >= 8 then
    raise exception 'Trop d''essais, réessaie dans 10 minutes.';
  end if;
  select exists (select 1 from public.admin_secret
                 where h = extensions.crypt(coalesce(p_secret, ''), h)) into ok;
  if not ok then insert into public.admin_tries default values; end if;
  return ok;
end $$;
revoke all on function public.adm_auth(text) from public, anon, authenticated;

create or replace function public.adm_check(p_secret text)
returns boolean language sql security definer set search_path = public, extensions as $$
  select public.adm_auth(p_secret)
$$;

create or replace function public.adm_stats(p_secret text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  if not public.adm_auth(p_secret) then raise exception 'Accès refusé'; end if;
  return jsonb_build_object(
    'scores',   (select count(*) from public.scores),
    'players',  (select count(*) from public.players),
    'listings', (select count(*) from public.market where sold = false and closed = false),
    'sales',    (select count(*) from public.market_sales),
    'matches',  (select count(*) from public.mm_matches)
  );
end $$;

create or replace function public.adm_recent(p_secret text, p_limit int default 30)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  if not public.adm_auth(p_secret) then raise exception 'Accès refusé'; end if;
  return coalesce((select jsonb_agg(x) from (
    select id, mode, name, score, pid, created_at
    from public.scores order by created_at desc, id desc
    limit least(greatest(coalesce(p_limit, 30), 1), 100)) x), '[]'::jsonb);
end $$;

create or replace function public.adm_del_score(p_secret text, p_id bigint)
returns int language plpgsql security definer set search_path = public, extensions as $$
declare n int;
begin
  if not public.adm_auth(p_secret) then raise exception 'Accès refusé'; end if;
  delete from public.scores where id = p_id;
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function public.adm_find(p_secret text, p_q text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  if not public.adm_auth(p_secret) then raise exception 'Accès refusé'; end if;
  return coalesce((select jsonb_agg(x) from (
    select pid, name,
           (select count(*) from public.scores s where s.pid = p.pid) as scores
    from public.players p
    where lower(name) like lower(replace(replace(coalesce(p_q, ''), '%', ''), '_', '')) || '%'
    order by updated_at desc limit 10) x), '[]'::jsonb);
end $$;

create or replace function public.adm_del_scores(p_secret text, p_pid text)
returns int language plpgsql security definer set search_path = public, extensions as $$
declare n int;
begin
  if not public.adm_auth(p_secret) then raise exception 'Accès refusé'; end if;
  delete from public.scores where pid = p_pid;
  get diagnostics n = row_count;
  return n;
end $$;

-- Débloque le skin payant pour un joueur (remplace l'insertion manuelle dans « purchases »).
create or replace function public.adm_grant_paid(p_secret text, p_pid text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if not public.adm_auth(p_secret) then raise exception 'Accès refusé'; end if;
  insert into public.purchases (pid, item) values (p_pid, 'bigbang') on conflict do nothing;
end $$;

grant execute on function public.adm_check(text)              to anon, authenticated;
grant execute on function public.adm_stats(text)              to anon, authenticated;
grant execute on function public.adm_recent(text, int)        to anon, authenticated;
grant execute on function public.adm_del_score(text, bigint)  to anon, authenticated;
grant execute on function public.adm_find(text, text)         to anon, authenticated;
grant execute on function public.adm_del_scores(text, text)   to anon, authenticated;
grant execute on function public.adm_grant_paid(text, text)   to anon, authenticated;
