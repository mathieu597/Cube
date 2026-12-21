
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
