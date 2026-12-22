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
