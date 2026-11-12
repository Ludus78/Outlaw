# Outlaw

L'addon de l'escouade Outlaw pour WoW Forever (serveur RP-PvP). Dev par Ludus.

Chaque membre du groupe qui a l'addon partage ses infos avec les autres (préfixe `OUTLAW`, canal groupe). Rien n'est codé en dur : ça marche avec les persos principaux, les rerolls ou un 5e invité.

## La fenêtre « Escouade Outlaw »

Une ligne par membre :

- **Nom et classe**, en couleur de classe.
- **Niveau et XP** (`Lvl 12 - 64%`).
- **Or** en poche.
- **`[+1 Talent]`** en vert quand des points ne sont pas dépensés.
- **Compteur de morts**, partagé avec le groupe.
- **Barre de vie** (même pour un membre sans l'addon) et **sous-zone**. La ligne passe au rouge sous 30 % de PV, avec une alerte.
- **Ressources basses** en orange : nourriture, eau (classes à mana), munitions (chasseur), éclats d'âme (démoniste), durabilité.

Au survol d'un membre : sa zone, ses PV, ses ressources et l'avancement de ses quêtes suivies (`Tête de gnoll : 4/6`, en vert quand c'est fini).

Le bouton **Partager Quêtes** partage toutes les quêtes partageables du journal avec le groupe.

## JcJ sauvage

- **Alerte PvP** : une bannière et un son quand un membre est en combat contre un joueur de l'autre faction (une fois toutes les 15 s par joueur). Les duels sont ignorés.
- **Avis de recherche** : l'addon retient les joueurs qui attaquent ou tuent l'escouade, partage la liste au groupe et prévient quand l'un d'eux est repéré.

Le client WoW Forever réserve le journal de combat à Blizzard. Outlaw ne l'utilise pas. Il regarde les joueurs ennemis qu'il voit (cibles du groupe, survol, barres de nom) et qui ils ciblent. Avec les barres de nom ennemies affichées (touche V), il en voit plus.

## Commandes

- `/outlaw` : afficher ou masquer la fenêtre.
- `/outlaw reset` : recentrer la fenêtre.
- `/outlaw test` : groupe simulé de 4 joueurs et alerte PvP, pour tester seul (retaper pour quitter).
- `/outlaw resetdeaths` : remettre les compteurs de morts du groupe à zéro.
- `/outlaw kos` : la liste ; `/outlaw kos add [nom]` (sans nom : la cible), `/outlaw kos del <nom>`, `/outlaw kos clear`.
- `/outlaw splash` : revoir l'image d'accueil.

À la première ouverture, une image d'accueil s'affiche : double-cliquer dessus pour continuer. Elle ne revient plus ensuite. Après avoir installé l'addon, redémarrer complètement le jeu (pas `/reload`) pour que l'image se charge.

## État

Pas encore lancé dans WoW, ni testé hors du jeu.
