-- ============ Photos de profil visibles dans le classement et les amis ============
-- À exécuter une fois dans Supabase > SQL Editor (nouvelle requête), puis Run.
-- Chaque joueur envoie une petite version (64 px, quelques Ko) de sa photo ; les autres la lisent.

create table if not exists public.avatars (
  pid        text primary key check (char_length(pid) between 8 and 64),
  img        text not null check (char_length(img) <= 6000 and img ~ '^data:image/jpeg;base64,[A-Za-z0-9+/=]+$'),
  updated_at timestamptz not null default now()
);

alter table public.avatars enable row level security;
revoke all on public.avatars from anon, authenticated;
-- Lecture publique (comme le classement) ; l'écriture ne passe que par les fonctions ci-dessous.
grant select on public.avatars to anon, authenticated;
drop policy if exists "avatars lisibles" on public.avatars;
create policy "avatars lisibles" on public.avatars for select using (true);

create or replace function public.av_set(p_pid text, p_img text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_pid is null or char_length(p_pid) not between 8 and 64 then
    raise exception 'identifiant invalide';
  end if;
  if not exists (select 1 from public.players where pid = p_pid) then
    raise exception 'joueur inconnu';
  end if;
  if p_img is null or char_length(p_img) > 6000 or p_img !~ '^data:image/jpeg;base64,[A-Za-z0-9+/=]+$' then
    raise exception 'image invalide';
  end if;
  insert into public.avatars (pid, img) values (p_pid, p_img)
  on conflict (pid) do update set img = excluded.img, updated_at = now();
end $$;

create or replace function public.av_clear(p_pid text)
returns void language sql security definer set search_path = public as $$
  delete from public.avatars where pid = p_pid;
$$;

grant execute on function public.av_set(text, text) to anon, authenticated;
grant execute on function public.av_clear(text) to anon, authenticated;

notify pgrst, 'reload schema';
select 'OK : les photos de profil sont visibles par les autres joueurs' as resultat;
