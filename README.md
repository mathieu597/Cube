# Cube Flèche

Jeu de réflexes en 3D qui tourne directement dans le navigateur, avec classement en ligne.

Un cube 3×3 est vu de face. Un repère ou une flèche est posé sur une pièce (la flèche à jouer est agrandie et entourée d'un cercle blanc) : fais glisser la rangée ou la colonne de cette pièce, dans le bon sens, avant la fin du temps imparti.

## Fonctionnalités

- Cube 3D avec relief (Three.js), contrôle au doigt ou à la souris
- 6 niveaux qui montent avec ta série (7, 15, 24, 34 puis 48) : repère, flèche, **file de 2**, **file de 3** (des flèches toujours visibles en transparence : quand tu valides la première, la 2 devient la 1 et une nouvelle flèche apparaît) puis **Piège** (les flèches rouges se jouent à l'envers) et **Triple piège** (trois flèches en même temps, la troisième sans cercle)
- Fond animé derrière le cube qui s'accélère avec ta série, secousses, étincelles et lueur qui change à chaque niveau
- 7 modes : **Chaos** (60 s, 12 flèches à effets : inverse, quart de tour, joker, dorée, chrono, glace, bombe, double, fantôme, toupie, frénésie ; hors classement), Chrono, Survie, Mort subite, Zen, **Défi du jour** et **Classé (Elo)** (mêmes cibles pour tous les joueurs ; en Classé, duel en ligne 1 contre 1)
- **Classement en ligne** par mode, avec pseudo (optionnel, voir plus bas)
- **Mode Classé (Elo)** : un **matchmaking** cherche un autre joueur en ligne de ton niveau (l’écart d’Elo accepté grandit avec l’attente). Une fois trouvé, **duel 1 contre 1 de 60 secondes** avec les mêmes cibles, sans regagner de temps (une erreur coûte toujours 2 s) ; tu vois le score de l’adversaire en direct. Le meilleur score gagne de l’Elo, l’autre en perd (formule Elo classique, K = 40 pour les 10 premières parties puis 24) ; quitter un duel en cours compte comme une défaite, et un adversaire qui part te donne la victoire. Sans adversaire après 25 s, tu peux affronter un bot : il joue vraiment (rythme, séries, erreurs) et son score monte en direct, mais il marque environ 30 % de moins qu’un vrai joueur du même niveau (constante `BOT_HANDICAP`). Divisions : Bronze, Argent (800), Or (1100), Platine (1400), Diamant (1700), Maître (2000). Classement en ligne par Elo actuel (vue `ranked_current`). **Colle à nouveau `supabase.sql`** pour activer le mode et le matchmaking. Le n°1 gagne le skin Couronne Classée
- **Flèches** : un cercle blanc entoure la flèche 1, un cercle plus petit et transparent entoure la flèche 2
- **Animations du cube désactivables** (Menu → Animations du cube) : plus de secousse ni de skin animé ; la rotation d’une rangée et l’animation de passage de niveau restent animées. Le cube ne bouge jamais tout seul au repos
- **Bonus de case** : toucher (sans glisser) la case de la flèche à jouer rapporte des points, une fois par cible, avec un multiplicateur qui monte avec la difficulté (×1, ×2, ×3, ×4, ×5, ×6 du niveau 1 au niveau 6)
- **Récompenses des n°1** : le premier de chaque classement (Chrono, Survie, Mort subite, Défi du jour, Classé) a son **pseudo en or** tant qu’il tient la place, et gagne un **skin Couronne** propre à ce mode, équipé tout de suite (jamais dans les packs). Si un joueur le dépasse, il perd le pseudo en or et le skin, et son skin précédent est remis automatiquement
- Points, bonus de rapidité, multiplicateur de difficulté (×1, ×2, ×3, ×4, ×5, ×6 du niveau 1 au niveau 6, ×3 en Chaos) ; en Chrono, une erreur coûte 2 s et les niveaux 4 et 5 rendent du temps
- **Packs et collection** : plus de pièces ni d’achat. Tu reçois **1 pack toutes les 10 minutes** (même hors ligne, 10 en stock maximum) ; chaque pack contient 3 skins (cubes ou fonds, le dernier au moins Rare). 4 raretés (Commun, Rare, Épique, Légendaire), **56 skins de cube** dont 26 animés et **30 fonds d’écran** animés. L’onglet **Skins** (ex-Boutique) a 2 onglets (Cubes, Fonds) pour équiper tes skins ; les skins verrouillés se trouvent dans les packs
- Écran de résultat avec partage du score
- Sons (désactivables), vibration sur mobile, pause quand tu quittes l'onglet
- **Navigation simplifiée** : la barre du bas a 5 onglets (Jouer, Classement, Collection, **Marché**, Menu). Le **Menu** s’ouvre en feuille, avec des rubriques claires : *Chaque jour* (cadeau, missions, packs), *Jouer* (mode de jeu, amis et échanges, trophées) et *Réglages* (son et animations avec interrupteurs, compte). Ton profil est en haut de la feuille ; chaque choix ouvre une page avec un bouton retour
- **Amis** : cherche un joueur par son pseudo (début du pseudo suffisant) ou touche l'étoile ☆ du classement pour lui envoyer une **demande d'ami** ; quand il accepte, vous êtes amis et tu vois ses meilleurs scores. Chaque joueur s'inscrit tout seul dans un annuaire dès qu'il a un pseudo, donc on peut le trouver même sans score. Tes anciens amis (liste d'avant, à sens unique) restent affichés avec un bouton *Inviter*
- **Échanges entre amis** : Menu → Amis et échanges → *Échanger* sur un ami. Choisis les skins (doubles) que tu donnes et ceux que tu demandes, avec des éclats en plus si tu veux. Tes objets sont **mis de côté** jusqu'à sa réponse : s'il refuse, si tu annules ou si la proposition expire (7 jours), ils te sont rendus. Il ne peut accepter que s'il possède ce que tu demandes ; les deux côtés reçoivent leurs objets une seule fois. Une pastille rouge prévient des demandes et des propositions reçues (2 trophées : *Entre amis*, *Négociateur*)
- **Compte** : connexion par e-mail et mot de passe ; pseudo, packs, skins et progression sont enregistrés en ligne et retrouvés sur tous les appareils. On peut aussi jouer sans compte
- Le cube grandit pendant une partie : 4×4 à 60 de série, 5×5 à 90, avec des points bonus ; il revient en 3×3 dès que la série est perdue
- Animations de passage de niveau, de record et de série
- Records et skins sauvegardés dans le navigateur (`localStorage`)

## Revenir chaque jour : cadeau, missions, niveau, succès

- **Cadeau quotidien** : 1 pack par jour (3 packs le 7e jour d’affilée). Un jour manqué remet la série à 1. Le cadeau s’ouvre tout seul à l’arrivée quand il est disponible.
- **Missions du jour** : 3 missions tirées chaque jour (les mêmes pour tous les joueurs), avec de l’XP à la clé, plus 1 pack bonus si les 3 sont terminées. Le mode Zen ne compte pas.
- **Niveau de joueur** : chaque partie rapporte de l’XP (10 + score ÷ 10), de même que les missions, le cadeau et les trophées. Chaque niveau gagné donne 1 pack et un titre (Novice, Apprenti, Rapide, Expert, Maître, Virtuose, Légende).
- **Trophées** : 29 trophées bronze, argent et or (parties, séries, scores, niveaux du cube, jours d’affilée, missions, collection, packs, marché), chacun donne des packs. Menu → Trophées.
- **Rivalité au classement** : un message indique combien de points il manque pour dépasser le joueur juste devant, prévient quand un joueur te talonne, et félicite quand tu gagnes des places après une partie.

Tout se renouvelle à minuit UTC et se sauvegarde dans le navigateur (`localStorage`), comme le reste. Le message de rivalité demande le classement en ligne (voir plus bas).

## Profil, trophées et marché

- **Profil** (menu ou bouton de niveau) : avatar au choix, niveau et XP, statistiques, meilleurs scores, progression de la collection par rareté, skins équipés.
- **Marché** (onglet **Marché** de la barre du bas, ou boutons de l’onglet **Skins**) : tu vends tes **doubles** (le skin équipé et les skins de base restent toujours avec toi). Les éclats servent uniquement à acheter au marché.
  - **Vendre plusieurs skins d’un coup** : dans l’onglet *Vendre*, choisis avec − et + combien d’exemplaires de chaque skin (ou *Tous les doubles*), puis **Vente rapide** (éclats tout de suite, toute la sélection d’un coup) ou **Mettre en vente** (un skin, jusqu’à 20 exemplaires à la fois).
  - **Prix fixe / achat instantané** : tu fixes ton prix, le premier joueur qui clique achète tout de suite.
  - **Enchères** : tu fixes une mise de départ et une durée (15 min à 3 jours), et en option un **prix d’achat instantané** que tu choisis. Chaque offre doit dépasser la précédente de 5 % (1 éclat minimum). Les éclats d’un enchérisseur sont bloqués puis **rendus s’il est dépassé** ; le gagnant reçoit le skin à la fin, le vendeur ses éclats (encaissés automatiquement dans *Mes annonces*). Une offre dans les 30 dernières secondes prolonge l’enchère de 30 s. Une enchère sans offre rend le skin au vendeur. Un vendeur peut retirer son annonce tant qu’il n’y a pas d’offre.
  - **Cours** : chaque skin a sa **courbe de prix** (prix de toutes les ventes conclues, filtre 24 h / 7 jours / tout, prix moyen, plus bas, plus haut, variation) et la liste des cours avec mini-courbes. La courbe est aussi accessible depuis une annonce et depuis le formulaire de vente pour t’aider à fixer ton prix.
  - Le marché, les amis et les échanges utilisent Supabase : **colle à nouveau le contenu de `supabase.sql` dans SQL Editor puis Run** (les parties « Amis et échanges » et « Marché des skins v2 » sont sans risque : rien n'est supprimé) (la partie « Marché des skins v2 » met à jour l’ancien marché sans rien perdre ; les écritures passent désormais par des fonctions `mk_*`). Les éclats restent sauvegardés sur l’appareil, donc le marché repose sur la confiance, comme le classement.

## Publier avec GitHub Pages

1. Décompresse le zip, puis crée un dépôt public sur GitHub.
2. Envoie les fichiers `index.html`, `config.js`, `README.md`, `LICENSE` et `supabase.sql` (pas le zip ni le dossier).
3. **Settings → Pages → Deploy from a branch**, branche `main`, dossier `/ (root)`, puis **Save**.
4. Après une minute, le jeu est en ligne à `https://<ton-pseudo>.github.io/<nom-du-depot>/`.

Sans autre réglage, le jeu fonctionne déjà : le classement affiche alors tes meilleurs scores sur l'appareil.

## Activer le classement en ligne (gratuit)

GitHub Pages ne peut pas enregistrer de scores. Le jeu utilise donc [Supabase](https://supabase.com) (offre gratuite) pour les stocker.

1. Crée un compte sur supabase.com, puis **New project** (choisis un mot de passe, une région proche, et attends la fin de la création).
2. Dans le projet, ouvre **SQL Editor → New query**, colle le contenu de `supabase.sql`, puis clique sur **Run**.
3. Ouvre **Project Settings → API** (ou **Connect**) et copie :
   - l'adresse du projet (**Project URL**) ;
   - la clé publique (**anon public** ou **publishable**). Ne copie jamais la clé `service_role` ou `secret`.
4. Dans le fichier `config.js` de ton dépôt, colle ces deux valeurs entre les guillemets, puis enregistre (Commit).
5. Recharge le jeu : joue une partie, choisis un pseudo, et ton score apparaît dans Classement.

### À savoir

- Les amis, les échanges et le marché reposent sur la confiance, comme le classement : les objets sont sur l'appareil du joueur, la base ne fait que relayer et verrouiller chaque échange (une seule récupération par côté).

- La clé publique peut être visible : c'est normal, les règles de la base (voir `supabase.sql`) n'autorisent que la lecture et l'ajout de scores.
- Le classement est basé sur la confiance : le jeu tourne chez le joueur, donc un joueur motivé peut envoyer un faux score. La base limite les valeurs absurdes, mais ne peut pas tout empêcher.
- Le défi du jour change à minuit UTC (1 h du matin en hiver à Paris, 2 h en été).
- Un projet Supabase gratuit se met en pause après une semaine sans activité : il suffit de le relancer depuis le tableau de bord.

## Activer les comptes et l’admin

1. Lance d’abord `supabase.sql` (voir plus haut).
2. **Authentication → Users → Add user → Create new user** : `m01855935@gmail.com`, ton mot de passe, case **Auto Confirm User** cochée.
3. **SQL Editor** : colle `admin.sql`, puis **Run**.
4. **Authentication → URL Configuration** : mets l’adresse du jeu dans **Site URL** et dans **Redirect URLs**.
5. Pour que les autres joueurs puissent créer un compte, au choix :
   - configurer un **SMTP personnalisé** (Authentication → SMTP Settings) : les e-mails de confirmation et « mot de passe oublié » fonctionnent ;
   - ou désactiver **Confirm email** (Authentication → Sign In / Providers → Email) : inscription immédiate, mais adresses non vérifiées et pas de « mot de passe oublié ». À faire seulement après les étapes 2 et 3.

## Technique

- HTML, CSS et JavaScript, sans outil de compilation
- [Three.js r128](https://threejs.org/) chargé depuis cdnjs, police Sora via Google Fonts
- Classement : API REST de Supabase appelée avec `fetch` (aucune bibliothèque supplémentaire)

## Licence

MIT, voir le fichier `LICENSE`.
