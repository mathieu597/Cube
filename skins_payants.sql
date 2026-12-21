-- À exécuter une fois dans Supabase (SQL Editor) pour les nouveaux skins payants.
alter table public.market drop constraint if exists market_sans_payant;
alter table public.market add constraint market_sans_payant
  check (item not in ('bigbang','origami','zero','phenix','abysses','circuit','portail')) not valid;
alter table public.trades drop constraint if exists trades_sans_payant;
alter table public.trades add constraint trades_sans_payant
  check (not (give @> '[{"i":"bigbang"}]' or want @> '[{"i":"bigbang"}]' or give @> '[{"i":"origami"}]' or want @> '[{"i":"origami"}]' or give @> '[{"i":"zero"}]' or want @> '[{"i":"zero"}]' or give @> '[{"i":"phenix"}]' or want @> '[{"i":"phenix"}]' or give @> '[{"i":"abysses"}]' or want @> '[{"i":"abysses"}]' or give @> '[{"i":"circuit"}]' or want @> '[{"i":"circuit"}]' or give @> '[{"i":"portail"}]' or want @> '[{"i":"portail"}]')) not valid;

-- Déblocage depuis l'administration
drop function if exists public.adm_grant_paid(text);
create or replace function public.adm_grant_paid(p_pid text, p_item text default 'bigbang')
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if not public.adm_check() then raise exception 'Accès refusé'; end if;
  if p_item not in ('bigbang','origami','zero','phenix','abysses','circuit','portail') then raise exception 'Skin inconnu'; end if;
  insert into public.purchases (pid, item) values (p_pid, p_item) on conflict do nothing;
end $$;
revoke all on function public.adm_grant_paid(text, text) from public, anon;
grant execute on function public.adm_grant_paid(text, text) to authenticated;
