-- ============ Recommandations des joueurs ============
-- À exécuter une fois dans Supabase > SQL Editor.
-- Les messages arrivent dans la table "feedback" : Table Editor > feedback (colonnes pid, name, kind, msg, created_at).

create table if not exists public.feedback (
  id bigint generated always as identity primary key,
  pid text,
  name text,
  kind text not null default 'autre',
  msg text not null,
  created_at timestamptz not null default now()
);

-- Personne ne lit ni n'écrit la table directement depuis le jeu : seule la fonction ci-dessous peut y ajouter un message.
alter table public.feedback enable row level security;
revoke all on public.feedback from anon, authenticated;

create or replace function public.fb_send(p_pid text, p_name text, p_kind text, p_msg text)
returns void language plpgsql security definer set search_path = public as $$
begin
  p_msg := btrim(coalesce(p_msg, ''));
  if char_length(p_msg) < 3 or char_length(p_msg) > 1000 then
    raise exception 'message invalide';
  end if;
  if p_kind is null or p_kind not in ('idee', 'bug', 'autre') then p_kind := 'autre'; end if;
  -- 5 messages par heure et par joueur, et 200 par heure au total
  if (select count(*) from public.feedback where pid = left(coalesce(p_pid, ''), 64) and created_at > now() - interval '1 hour') >= 5
     or (select count(*) from public.feedback where created_at > now() - interval '1 hour') >= 200 then
    raise exception 'trop de messages, réessaie plus tard';
  end if;
  insert into public.feedback (pid, name, kind, msg)
  values (left(coalesce(p_pid, ''), 64), left(coalesce(p_name, ''), 40), p_kind, p_msg);
end $$;

grant execute on function public.fb_send(text, text, text, text) to anon, authenticated;

notify pgrst, 'reload schema';
select 'OK : les recommandations arrivent dans la table feedback' as resultat;
