# Plan : 3 ou 4 joueurs

Objectif : jusqu'à 4 joueurs (l'hôte et 3 clients) dans une mission, avec les mêmes fonctions qu'à deux.

## Principes retenus

- **Liste des joueurs figée au lancement de la mission.** Avant le partage, tout client qui se présente est accepté (4 joueurs au plus). Au partage, la liste est figée. Ensuite, seul un joueur déjà dans la liste peut revenir (reconnexion). Un inconnu est refusé.
- **Identifiant propre au mod.** Le jeu ne donne pas d'identifiant fiable : un client sans Steam (Sandboxie) s'appelle `SteamworksNotInitialized#<utilisateur>@<PC>`, le même pour deux clients du même PC. Chaque jeu tire donc une fois un identifiant au hasard et le garde dans sa config (`UR_Settings.CoopPlayerId`, `XComUnitedResistance.ini`). L'hôte attribue à chaque joueur un **numéro de place** : 0 pour l'hôte, 1 à 3 pour les clients.
- **Pas d'expulsion par le jeu.** Le jeu n'a pas de fonction pour fermer une seule connexion. L'hôte envoie un refus au joueur inconnu, et le mod de ce joueur se déconnecte de lui-même (tous les joueurs ont le mod).

## Contraintes du transport du jeu

| Contrainte | Conséquence |
|---|---|
| Une remote command reçue ne dit pas de quelle connexion elle vient | Chaque commande client → hôte commence par la place de l'expéditeur |
| `SendRemoteCommand`, `SendHistory` et `SendPartialHistory` envoient à toutes les connexions | Chaque réponse de l'hôte commence par la place du destinataire (`-1` : tout le monde). Un client ignore ce qui ne lui est pas adressé |
| La fermeture d'une connexion ne donne que son index, sans lien avec nos places | Après une fermeture, l'hôte fait l'appel (`UR_RollCall`) ; les places qui ne répondent pas en 3 s sont absentes |
| L'accusé `HistoryReceived` est envoyé par le jeu, sans expéditeur | L'hôte attend autant d'accusés que de clients prêts (ou le délai) |
| La reconnexion d'un joueur envoie l'historique complet à **tous** les clients | **Sans danger** (test automatique, 2026-12-01) : un client synchronisé qui reçoit de nouveau l'historique complet en mission continue normalement (scénario complet réussi ensuite). Seul effet : l'avertissement `BattleDataMP` introuvable, déjà présent à chaque chargement |

## Protocole

| Commande | Sens | Paramètres | Effet |
|---|---|---|---|
| `UR_Hello` | C → H | string identifiant, string nom | Le client se présente dès qu'il est connecté |
| `UR_Welcome` | H → C | string identifiant, int place, liste des joueurs | Accepté (nouveau, ou reconnexion d'un joueur connu) |
| `UR_Refused` | H → C | string identifiant, string raison | Mission déjà lancée et joueur inconnu, ou partie pleine : le client se déconnecte et affiche la raison. Identifiant déjà pris (config copiée) : le client en tire un autre et se représente |
| `UR_RollCall` / `UR_Present` | H → C / C → H | — / int place | Qui est encore là après une fermeture |
| commandes existantes | C → H | + int place de l'expéditeur en tête | |
| commandes existantes | H → C | + int place du destinataire en tête (`-1` : tous) | |

## Adaptations

| Partie | Aujourd'hui (2 joueurs) | Avec N joueurs |
|---|---|---|
| Propriété | `EUROwner` hôte / client | Place du joueur (0 à 3). Répartition automatique : chacun son tour, dans l'ordre des places |
| Repère sur les soldats | « PARTENAIRE » | « PARTENAIRE » à deux, « JOUEUR n » au-delà (les noms des clients sans Steam ne sont pas lisibles) |
| Absence | `bPartnerAway` | Présence par place ; l'hôte contrôle les soldats des absents |
| Fin de tour | hôte prêt + client prêt | Tous les joueurs présents prêts |
| Diffusion | un client prêt, un accusé | Clients prêts comptés, un accusé par client prêt ; envois retenus pendant qu'un joueur charge la mission (les autres voient les actions avec ce retard) |
| Piratage | un choix en attente | Inchangé : le choix en attente est lié au soldat, donc à son propriétaire |
| Lancement | Partage 3 s après la connexion du client | Bouton « Lancer la co-op (N joueurs) » sur le HUD de l'hôte ; le test automatique l'appuie |

## État (2026-12-01)

Codé et vérifié par le test automatique à deux joueurs (hôte 40/40, client 26/26) **à trois** (hôte 42/42, joueur 2 26/26, joueur 3 19/19) et **à quatre** (hôte 44/44, joueur 2 24/24, joueurs 3 et 4 19/19) : identifiant, places, liste verrouillée au lancement, adressage, appel, reconnexion par identifiant (le joueur 3 continue pendant celle du joueur 2), propriété par place, fin de tour à N, diffusion retenue pendant un chargement, bouton « Lancer la co-op », identifiant en double, refus d'un inconnu arrivé après le lancement (test `-Latecomer`). Détail : section 4.15 de [ARCHITECTURE.md](ARCHITECTURE.md). Pas encore essayé : une partie à la main.

## Tests

- Deux jeux : le test automatique existant, avec le protocole à places (une seule place client).
- Trois jeux : `tools/autotest.ps1 -Clients 2` (boîtes Sandboxie `XCOM` et `XCOM2`). Quatre : `-Clients 3` avec une boîte `XCOM3`.
