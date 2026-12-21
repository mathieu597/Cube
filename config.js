// Configuration du classement en ligne (optionnel).
// Laisse les deux valeurs vides pour jouer sans classement en ligne.
// La clé "anon / public" de Supabase est faite pour être publique : tu peux la mettre ici sans risque.
window.CUBE_CONFIG = {
  supabaseUrl: "https://pgcjcoddqrdujcnvjqil.supabase.co",   // ex : "https://abcdefghijk.supabase.co"
  supabaseKey: "sb_publishable_i_TgYxNU-gwnkv47VT8Dzg_Q9iJg6P0",    // ex : "eyJhbGciOi..." (clé « anon public » ou « publishable »)
  premiumPrice: "0,99 €",  // prix affiché du skin payant
  premiumLink: "https://buy.stripe.com/cNibITbI11lV92H62Lbo401"           // lien de paiement ; vide = « Bientôt disponible »
};
