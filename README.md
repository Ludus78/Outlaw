# Outlaw

[![Install on WowAddons.gg](https://wowaddons.gg/ludus/Outlaw/badge.svg)](https://wowaddons.gg/ludus/Outlaw)

L'addon de l'escouade Outlaw pour WoW Forever (serveur RP-PvP). Dev par Ludus.

Chaque membre du groupe qui a l'addon partage ses infos avec les autres (préfixe `OUTLAW`, canal groupe). Rien n'est codé en dur : ça marche avec les persos principaux, les rerolls ou un 5e invité.

## La fenêtre « Escouade Outlaw »

Elle s'affiche quand tu rejoins un groupe et se masque quand tu te retrouves seul (`/outlaw` l'affiche quand même, pour tester en solo). `/outlaw taille 1.5` l'agrandit (de 0.8 à 2, 1.25 par défaut).

Une ligne par membre :

- **Nom et classe**, en couleur de classe.
- **Niveau et XP** (`Lvl 12 - 64%`).
- **Or** en poche.
- **`[+1 Talent]`** en vert quand des points ne sont pas dépensés.
- **Compteur de morts**, partagé avec le groupe.
- **Barre de vie** (même pour un membre sans l'addon) et **sous-zone**. La ligne passe au rouge sous 30 % de PV, avec une alerte.
- **Ressources basses** en orange : nourriture, eau (classes à mana), munitions (chasseur), éclats d'âme (démoniste), durabilité.
- **`Pas d'Outlaw`** en gris (`No Outlaw` sur un client anglais) quand un membre n'a rien envoyé depuis 10 s : sans l'addon, ni or, ni zone, ni ressources, ni quêtes. Une ligne dans le chat le rappelle une fois par session.

Au survol d'un membre : sa zone, ses PV, ses ressources et l'avancement de ses quêtes suivies (`Tête de gnoll : 4/6`, en vert quand c'est fini).

Le bouton **Partager Quêtes** partage toutes les quêtes partageables du journal avec le groupe.

## JcJ sauvage

- **Alerte PvP** : une bannière et un son quand un membre est en combat contre un joueur de l'autre faction (une fois toutes les 15 s par joueur). Les duels sont ignorés.
- **Avis de recherche** : l'addon retient les joueurs qui attaquent ou tuent l'escouade, partage la liste au groupe et prévient quand l'un d'eux est repéré.

Le client WoW Forever réserve le journal de combat à Blizzard. Outlaw ne l'utilise pas. Il regarde les joueurs ennemis qu'il voit (cibles du groupe, survol, barres de nom) et qui ils ciblent. Avec les barres de nom ennemies affichées (touche V), il en voit plus.

## Commandes

- `/outlaw` : afficher ou masquer la fenêtre.
- `/outlaw reset` : recentrer la fenêtre.
- `/outlaw lock` : verrouiller ou déverrouiller le déplacement de la fenêtre.
- `/outlaw test` : groupe simulé de 5 joueurs, dont un sans Outlaw, et alerte PvP, pour tester seul (retaper pour quitter).
- `/outlaw resetdeaths` : remettre les compteurs de morts du groupe à zéro.
- `/outlaw kos` : la liste dans le chat ; `/outlaw kos ui` (ou bouton **KOS** en en-tête) : ouvrir la fenêtre interactive d'avis de recherche ; `/outlaw kos add [nom]` (sans nom : la cible), `/outlaw kos del <nom>`, `/outlaw kos clear`.
- `/outlaw splash` : revoir l'image d'accueil.
- `/outlaw taille <0.8-2>` : taille de la fenêtre.
- `/outlaw muet` (ou `mute`) : coupe les sons d'alerte (les bandeaux restent), retaper pour les rétablir.
- `/outlaw debug` : ce que l'addon voit (API du client, messages envoyés et reçus, qui a Outlaw dans le groupe, dernière erreur). À taper quand un membre ne reçoit pas les infos.

Clic droit sur la ligne d'un membre : ouvrir un chuchotement rapide. Un bandeau résumé en bas de fenêtre affiche le niveau moyen, l'or cumulé et le total de morts de l'escouade. Outlaw dispose aussi d'une entrée sans taint dans le menu des addons de la minicarte (clic gauche : afficher/masquer, clic droit : muet).

La première fois que tu es en groupe, une image d'accueil s'affiche : double-cliquer dessus pour continuer. Elle ne revient plus ensuite (jamais en solo). Après avoir installé l'addon, redémarrer complètement le jeu (pas `/reload`) pour que l'image se charge.

Chaque membre doit avoir Outlaw 1.1 ou plus : la 1.0 plantait à la connexion sur le client WoW Forever et n'envoyait rien.

## État

Lancé dans WoW Forever (1.0) ; la 1.1 est vérifiée hors du jeu avec Lua 5.1 et une API Retail simulée (pas de fonctions Classic, PV secrets), pas encore relancée en jeu.

## Versions

- **1.3.0** : fenêtre interactive KOS (bouton `KOS` / `/outlaw kos ui`), résumé d'escouade (niveau moyen, or total, morts), menu des addons sans taint, `/outlaw lock`, chuchotement au clic droit, durcissement des valeurs secrètes en combat.
- **1.2.0** : 11 langues, `/outlaw muet`, pas de spam en BG/arène, découpe UTF-8 des quêtes, eau pour druides en forme, fermeture Échap/X sur le splash, bandeaux extensibles.
- **1.1.3** : alerte PvP fonctionnelle en combat malgré les IDs secrets.
- **1.1.2** : un membre sans Outlaw est marqué `Pas d'Outlaw` au lieu de « Or : ? » et « Zone : ? », qui laissaient croire que tout allait bien ; rappel unique dans le chat.
- **1.1** : API Retail du client WoW Forever (objets, sorts, journal de quêtes), une erreur n'arrête plus le reste ; fenêtre masquée en solo ; image d'accueil au premier groupe ; fenêtre 25 % plus grande et crâne plus gros ; barre de vie même quand les PV sont secrets ; `/outlaw taille`, `/outlaw debug`.
- **1.0** : première version.
