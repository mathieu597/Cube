-- À exécuter une fois dans Supabase > SQL Editor.
-- Corrige l'erreur 42501 « permission denied for table purchases » du webhook Stripe.
grant usage on schema public to service_role;
grant select, insert, update on public.purchases to service_role;
