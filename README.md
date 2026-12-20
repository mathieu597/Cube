# Cube Flèche

Jeu de réflexes en 3D qui tourne directement dans le navigateur, avec classement en ligne.

Un cube 3×3 est vu de face. Un repère ou une flèche est posé sur une pièce : fais glisser la rangée ou la colonne de cette pièce, dans le bon sens, avant la fin du temps imparti.

## Fonctionnalités

- Cube 3D avec relief (Three.js), contrôle au doigt ou à la souris
- 6 niveaux qui montent avec ta série : repère, flèche, double, triple, **Piège** (les flèches rouges se jouent à l'envers) et **Mémoire** (les repères disparaissent après 1,5 s)
- Fond animé derrière le cube qui s'accélère avec ta série, secousses, étincelles et lueur qui change à chaque niveau
- 5 modes : Chrono, Survie, Mort subite, Zen et **Défi du jour** (mêmes cibles pour tous les joueurs)
- **Classement en ligne** par mode, avec pseudo (optionnel, voir plus bas)
- Points, bonus de rapidité, multiplicateur de série ; en Chrono, une erreur coûte 2 s et les niveaux 4 à 6 rendent du temps
- Pièces à gagner, pièces bonus dorées, boutique de 15 skins dont des skins animés
- Écran de résultat avec partage du score
- Sons (désactivables), vibration sur mobile, pause quand tu quittes l'onglet
- Records et boutique sauvegardés dans le navigateur (`localStorage`)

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
5. Recharge le jeu : joue une partie, choisis un pseudo, et ton score apparaît dans 🏆 Classement.

### À savoir

- La clé publique peut être visible : c'est normal, les règles de la base (voir `supabase.sql`) n'autorisent que la lecture et l'ajout de scores.
- Le classement est basé sur la confiance : le jeu tourne chez le joueur, donc un joueur motivé peut envoyer un faux score. La base limite les valeurs absurdes, mais ne peut pas tout empêcher.
- Le défi du jour change à minuit UTC (1 h du matin en hiver à Paris, 2 h en été).
- Un projet Supabase gratuit se met en pause après une semaine sans activité : il suffit de le relancer depuis le tableau de bord.

## Technique

- HTML, CSS et JavaScript, sans outil de compilation
- [Three.js r128](https://threejs.org/) chargé depuis cdnjs, police Sora via Google Fonts
- Classement : API REST de Supabase appelée avec `fetch` (aucune bibliothèque supplémentaire)

## Licence

MIT, voir le fichier `LICENSE`.
