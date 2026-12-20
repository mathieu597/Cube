# Cube Flèche

Petit jeu de réflexes en 3D qui tourne directement dans le navigateur (un seul fichier HTML, rien à installer).

Un cube 3×3 est vu de face. Un repère ou une flèche est posé sur une pièce : fais glisser la rangée ou la colonne de cette pièce, dans le bon sens, avant la fin du temps imparti.

## Jouer

- Version en ligne : `https://<ton-pseudo>.github.io/<nom-du-depot>/` (voir « Publier avec GitHub Pages »)
- En local : ouvre simplement `index.html` dans ton navigateur (connexion internet nécessaire pour charger Three.js et la police).

## Fonctionnalités

- Cube 3D avec relief (Three.js), contrôle au doigt ou à la souris
- 4 niveaux de difficulté qui montent avec ta série : repère, flèche, double flèche, triple flèche
- 4 modes : Chrono (60 s), Survie (3 vies), Mort subite (1 vie, temps qui diminue), Zen (entraînement)
- Points, bonus de rapidité et multiplicateur de série
- Pièces gagnées en jouant, pièces bonus dorées
- Boutique de skins, dont des skins animés
- Effets sonores (activables/désactivables) et vibration sur mobile
- Pause automatique quand tu quittes l'onglet
- Records par mode et boutique sauvegardés dans le navigateur (`localStorage`)

## Publier avec GitHub Pages

1. Crée un nouveau dépôt sur GitHub (par exemple `cube-fleche`).
2. Ajoute les fichiers `index.html`, `README.md` et `LICENSE` (bouton « Add file » → « Upload files »).
3. Va dans **Settings → Pages**.
4. Dans « Build and deployment », choisis **Deploy from a branch**, branche `main`, dossier `/ (root)`, puis **Save**.
5. Après une minute environ, le jeu est en ligne à l'adresse indiquée en haut de la page Pages.

## Technique

- HTML, CSS et JavaScript dans un seul fichier
- [Three.js r128](https://threejs.org/) chargé depuis cdnjs
- Police Sora via Google Fonts

## Licence

MIT, voir le fichier `LICENSE`.
