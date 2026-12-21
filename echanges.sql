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

-- Recharge la liste des fonctions de l'API
notify pgrst, 'reload schema';
select 'OK : les échanges peuvent voir les collections' as resultat;
