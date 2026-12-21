-- À lancer dans SQL Editor APRÈS supabase.sql et admin.sql.
create table if not exists public.gifts (
  id bigint generated always as identity primary key,
  pid text not null, kind text not null, item text not null default '', n int not null default 1,
  claimed boolean not null default false, created_at timestamptz not null default now()
);
alter table public.gifts enable row level security;
revoke all on public.gifts from anon, authenticated;

-- Le jeu du joueur récupère ses cadeaux, une seule fois.
create or replace function public.gift_take(p_pid text)
returns json language sql security definer set search_path = public as $$
  with t as (update public.gifts set claimed = true where pid = p_pid and not claimed returning id, kind, item, n)
  select coalesce(json_agg(t order by t.id), '[]'::json) from t;
$$;
grant execute on function public.gift_take(text) to anon, authenticated;

create or replace function public.adm_give(p_pid text, p_kind text, p_item text, p_n int)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.adm_check() then raise exception 'Accès refusé'; end if;
  if p_kind not in ('c','b','rm_c','rm_b','packs','gems','xp') or p_n is null or abs(p_n) > 100000 then
    raise exception 'Cadeau invalide';
  end if;
  insert into public.gifts (pid, kind, item, n) values (p_pid, p_kind, coalesce(p_item, ''), p_n);
end $$;

-- Remplace le score d'un joueur dans un mode (0 = le retirer du classement).
create or replace function public.adm_set_score(p_pid text, p_mode text, p_score int)
returns void language plpgsql security definer set search_path = public as $$
declare d date := case when p_mode = 'daily' then (now() at time zone 'utc')::date end;
begin
  if not public.adm_check() then raise exception 'Accès refusé'; end if;
  if p_mode not in ('chrono','survie','subite','daily','ranked') or p_score is null or p_score not between 0 and 1000000000 then
    raise exception 'Score invalide';
  end if;
  delete from public.scores where pid = p_pid and mode = p_mode and (p_mode <> 'daily' or day = d);
  if p_score > 0 then
    insert into public.scores (mode, day, pid, name, score) values (p_mode, d, p_pid, public.pl_name(p_pid), p_score);
  end if;
  insert into public.gifts (pid, kind, item, n) values (p_pid, 'best', p_mode, p_score);
end $$;

create or replace function public.adm_rename(p_pid text, p_name text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.adm_check() then raise exception 'Accès refusé'; end if;
  if p_name is null or char_length(p_name) not between 2 and 16 then raise exception 'Pseudo : 2 à 16 caractères'; end if;
  update public.players set name = p_name where pid = p_pid;
  update public.scores set name = p_name where pid = p_pid;
  insert into public.gifts (pid, kind, item) values (p_pid, 'name', p_name);
end $$;

do $$ declare f text; begin
  foreach f in array array['adm_give(text,text,text,int)','adm_set_score(text,text,int)','adm_rename(text,text)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;
notify pgrst, 'reload schema';
