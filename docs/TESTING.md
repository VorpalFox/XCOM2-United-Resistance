# United Resistance : test automatique

Outil de développement : il joue une session co-op complète sans intervention, avec l'hôte et le client sur le même PC, puis affiche les résultats des deux logs. Il ne fait pas partie du mod livré : sans son fichier de config, tout le code de test est inactif.

L'architecture du mod lui-même est décrite dans [ARCHITECTURE.md](ARCHITECTURE.md), les outils et le test à la main dans [DEVELOPMENT.md](DEVELOPMENT.md).

---

## 1. Lancer le test

```powershell
powershell -ExecutionPolicy Bypass -File tools\autotest.ps1 [-Clients 1] [-SaveFile save_UR_Test] [-TimeoutMinutes 15] [-ScreenshotDir <dossier>]
```

À 3 jeux : `-Clients 2 -TimeoutMinutes 25` (une boîte Sandboxie par client, voir `-BoxNames`).

**Avant** :
- compiler le mod (`build.cmd`) ;
- Steam lancé, les deux jeux fermés ;
- une sauvegarde tactique faite au début d'un tour XCOM, dans le dossier `SaveData` de l'hôte. Par défaut `save_UR_Test` : une Escarmouche sauvegardée au tour 1, de préférence sans épée magnétique (le modèle `MagSword` a déjà fait crasher le client au chargement).

**Options du script** :

| Option | Défaut | Rôle |
|---|---|---|
| `-SaveFile` | `save_UR_Test` | Fichier de sauvegarde chargé par l'hôte |
| `-TimeoutMinutes` | `15` | Au-delà, le script tue les jeux. Le chien de garde du mod se déclenche 30 s avant |
| `-ScreenshotDir` | aucun | Si renseigné, une capture de tout l'écran toutes les `-ScreenshotSeconds` (20 s) |
| `-Clients` | `1` | Nombre de clients (1 à 3), un par boîte Sandboxie, lancés à 5 s d'intervalle. L'hôte attend qu'ils soient tous dans sa session, au menu principal, pour charger la sauvegarde |
| `-Latecomer` | non | Un client de plus, dans la boîte suivante, lancé quand le log de l'hôte montre le premier partage de la mission : il rejoint pendant la mission et doit la recevoir (section 3 ter). Ex. `-Clients 2 -Latecomer` : `XCOM`, `XCOM2`, puis `XCOM3` en retard |
| `-HostInMission` | non | L'hôte charge d'abord la sauvegarde, puis héberge depuis la mission comme `URHost` tapé à la console, au lieu du bouton HÉBERGER : les clients rejoignent pendant la mission et la reçoivent à leur arrivée. Le client du test rejoint de nouveau s'il a abandonné (60 s) pendant que l'hôte chargeait |
| `-FromAvenger` | non | Boucle complète d'une campagne : `-SaveFile` est une sauvegarde **sur l'Avenger** (`save_UR_Test_Geoscape`). L'hôte choisit une mission ordinaire du géoscape (s'il n'y en a pas, il en ajoute une de guérilla comme la commande de triche `SpawnMission`), ouvre l'écran d'escouade (`XComGameState_MissionSite.SelectSquad`), le valide (`UISquadSelect.OnLaunchMission`), puis confirme la mission (`ConfirmMission`, ce que fait l'écran d'arrivée du Skyranger ; le vol, qui demande le temps du géoscape, n'est pas attendu). À la fin du chargement, il fait comme la touche du joueur : lève `WorldInfo.bContinueToSeamlessTravelDestination` et arrête la vidéo en boucle (`StopCurrentMovie`). Avant de valider l'escouade, il ouvre l'écran Co-op par le bouton « SOLDATS CO-OP » de l'écran d'escouade et prévoit un soldat sur deux pour le joueur 2 ; le client vérifie que sa boîte du menu les liste, puis qu'il les possède dès le partage. Ensuite comme `-CampaignEnd`. Le test démarre dès le ruleset de l'hôte (`UR_HostRuleset.PostBeginPlay` → `UR_AutoTestListener.EnsureRunner`) et tourne pendant les pauses (`bAlwaysTick`) : aucun écran ne s'ouvre pendant ce chargement |
| `-CampaignEnd` | non | Comme `-MissionEnd`, avec une sauvegarde **de mission de campagne** (`-SaveFile`) : l'hôte gagne la mission (`EndBattle`, comme la commande de triche du jeu), valide l'écran de fin de mission (`UIMissionSummary.CloseScreenTakePhoto`, comme Entrée), revient à l'Avenger ; les clients doivent revenir au menu, dans la session. Note si le serveur de l'hôte a survécu au retour (`servertravel`) ou a été relancé. La mission suivante, lancée depuis l'Avenger, n'est pas automatisée. Sauvegardes : `save_UR_Test_MissionStandart` (guérilla, mission ordinaire), `save_UR_Test_CMission` (mission finale : la victoire lance la fin du jeu, pas le bilan : le test échoue). Ces sauvegardes viennent de campagnes avec des mods absents du jeu de test (Long War of the Chosen, Highlander…) : sans effet visible jusqu'ici |
| `-LoadInMission` | non | Comme `-MissionEnd`, mais l'hôte charge de nouveau la sauvegarde depuis la mission (comme « Charger » du menu pause) au lieu de la quitter : les clients reviennent au menu, puis reçoivent la nouvelle mission |
| `-MissionEnd` | non | Fin de mission (section 3 quater) à la place du scénario : l'hôte quitte la première mission par le menu pause, les clients reviennent au menu dans la session, puis l'hôte recharge la sauvegarde et la deuxième mission leur est partagée |
| `-BoxNames` | `XCOM`, `XCOM2`, `XCOM3` | Boîtes Sandboxie des clients, dans l'ordre |
| `-GamePath`, `-SandboxBase`, `-SandboxieStart`, `-GameArgs` | chemins de la machine de dev | Emplacements du jeu et des boîtes (`C:\Sandbox\<utilisateur>`), options de lancement |

**Résultat** : le script affiche, pour l'hôte puis chaque client, les lignes `AUTOTEST` (`PASS`, `FAIL`, `INFO`, le bilan caméra, puis `AUTOTEST RESULT : n passed, m failed`) et les échanges d'actions (`Client action`, `Host:`…). Les lignes de caméra détaillées restent dans les logs (section 3 bis).

---

## 2. Déroulé

1. **Config** : le script écrit `XComUnitedResistanceTest.ini` dans le dossier `Config` du mod déployé (rôle `host`, avec `NumClients`), et le même fichier avec le rôle `client` dans la copie Sandboxie de ce dossier de chaque boîte (`C:\Sandbox\<utilisateur>\<boîte>\drive\C\…`). Sandboxie montre à chaque client sa propre version : les jeux lisent le même chemin mais pas le même contenu.
2. **Lancement** : l'hôte normalement, puis chaque client dans sa boîte (`Start.exe /box:XCOM`, `/box:XCOM2`…), avec les options de lancement habituelles.
3. **Hôte** (`UR_AutoTest.HostTick`) : au menu principal, vérifie la boîte co-op (HÉBERGER et REJOINDRE, pas QUITTER), clique sur HÉBERGER (la boîte montre alors QUITTER) ; attend que les `NumClients` clients soient dans la session (`UR_Hello` accepté, places 2 et suivantes ; 180 s au plus) et que la boîte les liste dans leurs couleurs ; charge la sauvegarde ; en mission, vérifie les règles (`CheckRuleOverrides`, voir ci-dessous) ; vérifie que la mission est partagée **toute seule** (`HostAutoShare`) avec les joueurs de la session, que tous la chargent, que tous les soldats sont à l'hôte et que l'écran d'attente (`UR_UIWaitPlayers`) est affiché ; une fois tous les clients synchronisés, que l'écran d'attente s'est fermé ; ouvre le menu pause, vérifie l'entrée « Co-op » et clique dessus : l'écran Co-op liste les joueurs dans leurs couleurs ; y répartit les soldats (un chacun son tour, le premier au premier client, les soldats qui peuvent pirater au premier client : `UR_Ownership.ComputeAutomaticSplit`) en vérifiant le joueur affiché dans sa couleur, donne un de ses soldats au joueur 2 (il ne le contrôle plus, la table part aux joueurs) et le reprend, puis referme l'écran et le menu pause ; vérifie que chaque joueur a des soldats et qu'il ne peut pas sélectionner un soldat d'un joueur présent ; il appuie sur Fin de tour quand tous les clients sont prêts, après avoir vérifié que leurs soldats n'ont plus de points d'action, que les siens les ont gardés, et que l'écran affiche qui est prêt ; à la première déconnexion (le joueur 2), vérifie que l'appel l'a marqué absent et que l'hôte contrôle ses soldats, mais pas ceux des joueurs encore là, puis que la mission est re-partagée au joueur revenu (avec les vérifications de la répartition) ; quitte le jeu quand tous les clients sont partis (comptés par l'appel, place par place : le joueur 2 part deux fois) et que les retardataires (`NumLatecomers`) ont reçu la mission (`NumLateJoins`), 120 s au plus. Tout refus d'un joueur (sauf l'identifiant déjà pris, qui se règle tout seul) est un échec.
   - **Vérification des règles** : pour quelques capacités représentatives (tirs standard, de précision et au pistolet, grenade, suppression, skulljack, Ombre-liée), le calcul de tir et les effets doivent être des classes du mod, pas les classes du jeu qu'il remplace ; le ruleset doit être `UR_HostRuleset` ; la session co-op doit être active une fois qu'on héberge. Note aussi `IsMultiPlayerGame()` avant et après l'hébergement. Une fois la mission partagée, l'hôte fait une **sauvegarde rapide (F5)**, qui doit réussir : elle écrase l'emplacement de sauvegarde rapide de l'utilisateur. Elle attend que plus aucun client ne charge la mission. Juste après, il renvoie l'historique complet aux clients synchronisés (`URResendHistory`, ce que fait une reconnexion à plusieurs joueurs) : le scénario du client doit continuer normalement, et le client vérifie à la fin qu'il l'a bien reçu. Il vérifie aussi que les modèles d'overwatch utilisent la visualisation du mod (gardée derrière l'enveloppe de cadrage), et que les visualisations des capacités sont enveloppées pour le cadrage chez le client (plus de 100 modèles, `StandardShot` compris) ; le client note à la fin combien de caméras l'enveloppe a ajoutées (`framing: cameras added …`, détail dans son log : `CoopFraming: camera on …`). Après la répartition (chantier 2) : contrôleur `UR_TacticalController`, soldats répartis entre les joueurs, soldat sélectionné à l'hôte, et un soldat du client impossible à sélectionner chez l'hôte. Pendant le test, la répartition faite avec l'écran Co-op donne le premier soldat au client, pour que la grenadière de la sauvegarde de test lui revienne, ainsi que les soldats qui peuvent pirater dès le départ (`UR_AutoTest.CanHackNow`).
4. **Client** (`UR_AutoTest.ClientTick`) : au menu principal, attend le bouton REJOINDRE de la boîte co-op (vérifié), puis rejoint comme sa boîte d'adresse (`UR_NetSpike.StartJoin`, qui réessaie toutes les 10 s) ; une fois accueilli, vérifie que la boîte liste les joueurs, le sien et l'hôte dans leurs couleurs (`UR_ShellListener.GetShownRoster`), et montre QUITTER au lieu de HÉBERGER / REJOINDRE, avant que la mission soit partagée ; une fois synchronisé, attend que l'hôte lui donne des soldats, puis joue le scénario ; se déconnecte et quitte le jeu.
5. **Fin** : le script supprime les fichiers de config de test (aussi en cas d'erreur, et les copies générées dans `Documents`), tue les jeux s'ils dépassent le délai, puis affiche les résultats.

---

## 3. Scénario du client

Chaque étape passe par les fonctions qu'appelle l'interface du jeu, pas par un raccourci, et vérifie le résultat.

Le joueur 2 (place 1) joue tout le scénario. Les joueurs 3 et 4 jouent un scénario court : étapes 0 à 3 (état de départ, déplacement), 9 à 11 (fin de tour, tour ennemi), puis 40 et 41 (la reconnexion du joueur 2 vue de l'autre côté), puis 13.

| # | Action | Vérifications |
|---|---|---|
| 0 | Attendre que l'hôte donne des soldats au client (écran Co-op, 240 s max), puis que la mission soit stable (animations finies) | — |
| 60–63 | Ouvrir le menu pause (`UIPauseMenu`), cliquer sur l'entrée « Co-op », fermer l'écran puis le menu | L'entrée est là ; l'écran Co-op s'ouvre, liste les joueurs (le client et l'hôte dans leurs couleurs), montre le joueur de chaque soldat dans sa couleur, et n'a aucun bouton de soldat (lecture seule chez un client) ; tout se referme |
| 1 | État de départ | Le client a une place de client (`LocalSlot >= 1`). Contrôleur `UR_MPTacticalController`, entrée en `ActiveUnit_Moving`, un soldat qui peut agir est sélectionné, et c'est un soldat du client. Les drapeaux sont des `UR_UIUnitFlag` marqués « partenaire » exactement pour les soldats de l'hôte. Le scénario n'utilise que les soldats du client |
| 2 | Poser le curseur 3 cases à côté du soldat (`XCom3DCursor.CursorSetLocation`), puis cliquer (`PerformPath`) | L'aperçu de déplacement (`m_kPathingPawn.PathTiles`) part du soldat sélectionné ; le clic est accepté. Si l'aperçu est vide (l'action d'un autre joueur rejouée à ce moment l'efface, comme en solo pendant une action), le curseur est reposé, 3 fois au plus |
| 3 | Attendre | L'hôte exécute le déplacement, le client le rejoue (la case du soldat change dans l'historique) |
| 4 | Sélectionner un autre soldat (`Visualizer_SelectUnit`, comme un clic) | La sélection change, l'entrée reste en `ActiveUnit_Moving` |
| 5 | Poser le curseur près du nouveau soldat | L'aperçu part du nouveau soldat |
| 28–29 | Chantier 2 : un soldat d'un autre joueur (l'hôte ou un autre client) | `Visualizer_SelectUnit` le refuse chez le client ; une action envoyée à la main pour lui est refusée par l'hôte (`is controlled by the …`) |
| 6–7 | Cliquer deux fois sur une capacité sans cible dans la barre (`DirectConfirmAbility`) : overwatch en priorité, sinon mise à couvert, sinon n'importe laquelle | Juste après la confirmation, l'entrée est revenue en `ActiveUnit_Moving` |
| 8 | Attendre | L'hôte répond `OK`, le soldat a perdu des points d'action |
| 20–21 | Grenade, test négatif : un soldat qui peut lancer une grenade (`ThrowGrenade`, `LaunchGrenade`) ; le client envoie à la main (`UR_Actions.SendRawLocationAction`) une grenade visant 40 cases plus loin | L'hôte refuse : `out of range` |
| 22–25 | Grenade par l'interface : sélection du lanceur, clic sur le bouton, curseur posé sur une case à 5–8 cases, à au moins 5 cases de chaque soldat (`PointCursorAwayFromSquad`), confirmation | L'hôte répond `OK … (N units in the area)`. Si l'interface n'envoie rien (souris au-dessus de la fenêtre qui vise ailleurs, case refusée…), la fenêtre « tir allié » éventuelle est annulée (`CancelOpenDialog`), le ciblage fermé, et on passe à 26 |
| 26–27 | Grenade envoyée à la main sur la case sûre (à portée) | L'hôte répond `OK … (N units in the area)` : il a calculé la zone lui-même |
| 9–10 | Bouton Fin de tour (`PerformEndTurn`) | Chantier 3 : l'hôte répond `OK: ready, waiting for the host`. Côté hôte, le test appuie alors sur Fin de tour (et vérifie qu'on est toujours au tour XCOM) : le tour se termine. Au début de l'étape 11, le client vérifie que ses soldats n'ont plus de points d'action et que l'écran affiche qui le tour attend (`UR_TurnStatusListener`) |
| 11 | Attendre (5 min max) | Un tour ennemi commence, puis un nouveau tour XCOM (`eGameRule_PlayerTurnBegin` dans l'historique). Info : nombre de déplacements ennemis suivis par la caméra |
| 12, 14 | Nouveau tour | Entrée en `ActiveUnit_Moving`, un soldat qui peut agir est sélectionné, l'aperçu part de lui |
| 15–18 | Si un soldat a un ennemi en vue (tir disponible avec une cible dans le cache des règles) : le sélectionner, cliquer deux fois sur le bouton de tir | L'hôte répond `OK`, l'entrée revient en `ActiveUnit_Moving`. Info : PV de la cible avant / après (un tir peut rater). 30 s pour le rejouer, 90 s si l'animation dure encore (un tir peut briser la dissimulation et déclencher une longue suite : révélations, tirs de réaction, Lost) |
| 30 | Reconnexion : le client coupe sa connexion (`Leave`) et simule la notification de perte (`OnConnectionClosed`) | Contrôles coupés, reconnexion en attente. Puis, sans le test : retour au menu principal, reconnexion automatique (vérifiée au menu), re-partage par l'hôte, rechargement de la mission (4 min max) |
| 31 | Mission rechargée et synchronisée | Le soldat sélectionné est au client, la table de propriété est revenue, les drapeaux « partenaire » sont justes |
| 50–57 | Piratage, si un soldat du client peut pirater dès le départ (sauvegarde `save_UR_Test_Piratage_1` : deux détraquages). Juste après l'étape 1, à la place des étapes 2 à 27 : sélection du soldat, clic sur le bouton de piratage puis confirmation, choix de la récompense 1 (`SelectReward` puis `InitiateHack`, comme les clics), fermeture de l'écran (`HackEnded`, comme la touche « continuer »). Deux piratages au plus, puis étape 9 | L'hôte accepte ; l'écran s'ouvre chez le client en mode « son piratage » (`ClientOwn`) ; le choix part chez l'hôte ; le résultat tiré par l'hôte s'affiche ; écran fermé, entrée revenue en `ActiveUnit_Moving`, plus de piratage en attente |
| 40 | Joueurs 3 et 4 : attendre que le joueur 2 parte puis revienne (400 s max) | La liste des joueurs reçue de l'hôte montre le joueur 2 absent ou en chargement, puis de nouveau prêt, après un deuxième historique complet |
| 41 | Après le retour du joueur 2 | Deux historiques complets reçus en mission (le renvoi après la sauvegarde rapide et la reconnexion) sans interruption ; table de propriété reçue de nouveau ; le soldat sélectionné est toujours au client ; drapeaux justes |
| 13 | Fin | Bilan caméra, `AUTOTEST RESULT`, déconnexion, sortie du jeu |

Une étape impossible (aucun autre soldat ne peut agir, aucune capacité sans cible disponible, aucun ennemi en vue) est sautée avec une ligne `INFO`.

---

## 3 ter. Retardataire (`-Latecomer`)

Rôle `latecomer` (`UR_AutoTest.LatecomerTick`), lancé par le script une fois la mission partagée chez l'hôte : un joueur qui arrive pendant la mission.

| Action | Vérifications |
|---|---|
| Au menu principal, rejoindre par le bouton REJOINDRE de la boîte | Le bouton est là ; pas de refus |
| Attendre la mission (240 s max) | L'hôte la lui partage (`HostAutoShare`) ; il la charge et se synchronise |
| 10 s plus tard | Accueilli avec une place après celles des clients du départ ; aucun soldat à lui (l'hôte ne lui en a pas donné) ; puis il quitte le jeu |

---

## 3 quater. Fin de mission (`-MissionEnd`)

`UR_AutoTest.HostMissionEndTick` / `ClientMissionEndTick`, à la place du scénario, une fois la première mission partagée :

| Côté | Action | Vérifications |
|---|---|---|
| hôte | Tous les clients synchronisés, 5 s ; menu pause, « Quitter » (`UIPauseMenu.Disconnect`, comme le joueur) | Le menu pause est ouvert |
| hôte | Retour au menu principal | Il héberge toujours la session (serveur relancé, `RestartServer`), soldats oubliés |
| client | Retour au menu (connexion perdue, il rejoint de lui-même) | Connecté, même place ; la boîte montre la session (QUITTER, joueurs) |
| hôte | Tous les clients revenus (`STATE_LOBBY`, 180 s max) ; recharge la sauvegarde | La boîte liste toujours les joueurs ; la deuxième mission est partagée toute seule ; tous les clients s'y synchronisent |
| client | Deuxième mission | Synchronisé, puis fin du test |

## 3 bis. Enregistrement des caméras

Pendant toute la mission, **sur l'hôte comme sur le client**, `UR_AutoTest.RecordCamera` regarde la caméra quatre fois par seconde et écrit une ligne `AUTOTEST CAMERA` quand :
- les types de caméras présents sur la pile changent (`X2CameraStack.ContainsCameraOfClass` sur une liste de classes connues) ;
- ou le point regardé se déplace de plus de 4 cases (au plus une ligne par seconde).

```
AUTOTEST CAMERA t=65 frame=113 turn=Alien cams=[FollowMouseCursor+LookAtActorTimed+LookAtActor] focus=(21,3) near=Chrysalis [Alien]
```

| Champ | Sens |
|---|---|
| `t` | Secondes depuis le début du test |
| `frame` | Index de l'historique : le même événement porte le même numéro chez l'hôte et chez le client, c'est la clé pour aligner les deux logs |
| `turn` | Camp dont c'est le tour (dernier `eGameRule_PlayerTurnBegin`) |
| `cams` | Types de caméras sur la pile, sans le préfixe `X2Camera_` |
| `focus` | Case (approximative) au centre de l'écran : intersection de l'axe de la caméra avec le sol, à la hauteur du soldat sélectionné |
| `near` | Unité la plus proche de ce point (6 cases max) et son camp |

En fin de test, `AUTOTEST CAMERA SUMMARY` donne le nombre de lignes et le nombre de fois où la caméra est allée sur une unité non-XCOM pendant un tour non-XCOM : à comparer entre l'hôte et le client. Le script n'affiche que ce bilan ; le détail est dans les deux `Launch.log` (400 lignes max par jeu).

---

## 4. Code

| Fichier | Rôle |
|---|---|
| `tools/autotest.ps1` | Script décrit en section 2 |
| `UR_AutoTest.uc` | `Object` (config `UnitedResistanceTest`) qui vit tout le jeu, détenu par le DLCInfo comme `UR_NetSpike`. Lit la config, déroule l'hôte ou le client, le scénario et les vérifications |
| `UR_AutoTestRunner.uc` | `Actor` sans rendu, un par carte : appelle `UR_AutoTest.Tick` à chaque image |
| `UR_AutoTestListener.uc` | `UIScreenListener` sur tous les écrans : si le test est actif et que la carte n'a pas de runner, en crée un |

### `UR_AutoTest`

| Élément | Description |
|---|---|
| `Role`, `SaveFile`, `ValidUntil`, `HostAddress`, `MaxSeconds` | Config écrite par le script. `ValidUntil` est l'heure locale `AAAAMMJJhhmm` au-delà de laquelle le fichier est ignoré, même s'il traîne. |
| `IsActive(Horloge)` | Lit la config une fois : actif seulement si `Role` vaut `host` ou `client` et que `ValidUntil` n'est pas dépassé. |
| `Tick(DeltaTime, Runner)` | Chien de garde `MaxSeconds`, puis `HostTick` ou `ClientTick`. À la fin, quitte le jeu (`exit`) après un court délai. |
| `HostTick()`, `OnHostSaveLoaded()` | Chargement par `ONLINEEVENTMGR.LoadGame(SaveNameToID(SaveFile))`, puis `UR_NetSpike.Host` en `TurnPhase_UnitActions`, `ShareMission` une fois la connexion validée. |
| `OnConnectionClosed()` | Appelée par `UR_NetSpike.OnConnectionClosed` : côté hôte, fin du test. |
| `ClientTick()` | `UR_NetSpike.Join` avec réessais, puis `RunScenario` dès que `UR_ClientRuleset.IsCoopClientActive()`. |
| `RunScenario()` | Le scénario de la section 3, une étape par valeur de `Step`, avec un temps d'attente par étape (`WaitTime`). |
| `Check`, `Pass`, `Fail`, `Info` | Écrivent `AUTOTEST PASS/FAIL/INFO` et comptent les résultats. |
| `PointCursorNear()` | Trouve une case atteignable à 3 cases (`m_kReachableTilesCache.BuildPathToTile`) et y pose le curseur. |
| `PreviewStartsOn()`, `PreviewEndsOn()` | Comparent `m_kPathingPawn.PathTiles` à une case. |
| `FindSelfTargetAbility()` | Capacité de la barre disponible, sans cible (`X2AbilityTarget_Self`) et avec confirmation. |
| `FindTurnBegin(Après, bXCom)` | Cherche dans l'historique un début de tour XCOM ou non-XCOM. |
| `EnemyCameraFollows` | Incrémenté par `UR_Action_CameraFollowUnit` quand la caméra suit un déplacement non-XCOM. |
| `FindShooter()`, `FindShotAbility()`, `IsShotAbility()`, `GetUnitHP()` | Étape de tir : soldat avec un tir disponible et une cible (cache des règles), bouton de tir dans la barre (`StandardShot`, `SniperStandardFire`, `PistolStandardShot`), PV de la cible. |
| `RecordCamera()`, `UpdateCameraTurn()`, `FindUnitNear()`, `TeamName()` | Enregistrement des caméras (section 3 bis), sur l'hôte et le client. |

Le mod expose aussi pour le test `UR_NetSpike.LastActionResult` et `NumActionResults` : la dernière réponse `UR_ActionResult` de l'hôte et le nombre de réponses reçues.

---

## 5. Limites

- **Visuel et ressenti** : le test vérifie des états du jeu, pas l'image. Les captures (`-ScreenshotDir`) aident, mais les animations et la fluidité restent à tester à la main.
- **Souris** : si elle bouge au-dessus d'une fenêtre de jeu pendant le test, elle peut déplacer le curseur et fausser les étapes d'aperçu.
- **Bureau à distance** : les jeux tournent dans la session de l'utilisateur ; selon la configuration, le rendu peut être limité ou bloqué quand la session est réduite ou déconnectée.
- **Une seule sauvegarde** : toujours la même carte et la même escouade. Les cas particuliers (piratage, capacités ciblées…) demanderont d'autres scénarios ou sauvegardes.

## 6. À tester à la main

Ce que le test automatique ne peut pas voir (l'image), à regarder à la prochaine partie et à rayer ici une fois vu :

- **Couleur du repère des drapeaux** : au survol d'un soldat d'un autre joueur, « PARTENAIRE » / « JOUEUR n » doit apparaître dans la couleur du joueur (hôte bleu foncé, joueur 2 jaune, joueur 3 vert, joueur 4 violet). Si des balises `<font color=…>` s'affichent telles quelles, le texte du drapeau n'accepte pas le HTML : retirer la couleur dans `UR_UIUnitFlag.SetNames`.
- **Écran de piratage chez celui qui ne pirate pas** : ni bouton Pirater, ni bouton Annuler (`UR_UIHackingScreen.OnInit`, `CanCancel`).
- **Boîte du menu principal** (hôte et client) : en haut à droite, lisible, ne cache rien du menu ; HÉBERGER / REJOINDRE, puis en session l'état, les joueurs un par ligne dans leurs couleurs, QUITTER. Mise à jour quand un joueur arrive ou part. QUITTER chez l'hôte : les clients voient « L'hôte a fermé la session ».
- **Partage automatique** : depuis la session, lancer une escarmouche normalement, puis aussi charger une sauvegarde : la mission part toute seule vers les joueurs ; l'écran « EN ATTENTE DES JOUEURS » bloque l'hôte jusqu'à leur arrivée ; « JOUER SANS ATTENDRE » le ferme.
- **Écran Co-op** (menu pause, entrée « Co-op » à la fin) : lisible (fond, noms, couleurs) ; chez l'hôte, un clic sur un soldat le donne au joueur suivant, sans clic qui « traverse » vers la carte ; le client peut jouer ce soldat tout de suite et l'hôte ne le peut plus ; chez le client, l'écran est en lecture seule. Échap et RETOUR le ferment. La touche Entrée sur l'entrée « Co-op » ne fait rien (connu).
- **Rejoindre pendant une mission** : un joueur qui rejoint une session dont l'hôte est déjà en mission la reçoit ; chez l'hôte, la ligne « Co-op : Joueur n charge la mission » pendant son chargement.
- **Fin de mission** : vérifiée par le test `-MissionEnd` quand l'hôte quitte par le menu pause. À voir à la main : la fin normale d'une escarmouche (écran de fin, puis menu), et l'hôte qui charge une autre sauvegarde depuis la mission.
- **Caméra du client** : pendant le tour ennemi, la caméra doit aller sur les ennemis hors de vue comme chez l'hôte (« Activité extraterrestre »), sans à-coups ni double cadrage.
- **Ligne de fin de tour** : position en haut de l'écran, lisibilité des couleurs (le bleu foncé de l'hôte sur le décor), qu'elle ne masque rien d'important.
