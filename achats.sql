
-- ============ Achats du skin payant ============
-- Le jeu peut seulement LIRE cette table : toi seul ajoutes les lignes, après avoir reçu le paiement.
create table if not exists public.purchases (
  pid text not null, item text not null, created_at timestamptz not null default now(),
  primary key (pid, item)
);
alter table public.purchases enable row level security;
revoke all on public.purchases from anon, authenticated;
grant select on public.purchases to anon, authenticated;
-- Le webhook Stripe (rôle service_role) doit pouvoir écrire : sans ça, erreur 42501 « permission denied for table purchases ».
grant select, insert, update on public.purchases to service_role;
drop policy if exists purchases_read on public.purchases;
create policy purchases_read on public.purchases for select to anon, authenticated using (true);
-- Pour débloquer un joueur :
-- insert into public.purchases (pid, item) values ('IDENTIFIANT_DU_JOUEUR', 'bigbang');

-- Le skin payant ne peut être ni vendu ni échangé, même en appelant la base directement.
alter table public.market drop constraint if exists market_sans_payant;
alter table public.market add constraint market_sans_payant
  check (item not in ('bigbang','origami','zero','phenix','abysses','circuit','portail')) not valid;
alter table public.trades drop constraint if exists trades_sans_payant;
alter table public.trades add constraint trades_sans_payant
  check (not (give @> '[{"i":"bigbang"}]' or want @> '[{"i":"bigbang"}]' or give @> '[{"i":"origami"}]' or want @> '[{"i":"origami"}]' or give @> '[{"i":"zero"}]' or want @> '[{"i":"zero"}]' or give @> '[{"i":"phenix"}]' or want @> '[{"i":"phenix"}]' or give @> '[{"i":"abysses"}]' or want @> '[{"i":"abysses"}]' or give @> '[{"i":"circuit"}]' or want @> '[{"i":"circuit"}]' or give @> '[{"i":"portail"}]' or want @> '[{"i":"portail"}]')) not valid;
