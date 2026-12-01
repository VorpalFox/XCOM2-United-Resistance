# Analyse de l'ancien mod « Dragonpunk_CoOp »

Source : `reference/old_mod/` (Workshop 792693587). Auteur principal d'après les en-têtes : Elad Dvash (« Team Dragonpunk »). Cible : XCOM 2 **vanilla** (2016), pas WOTC.

## TL;DR

- Le mod fonctionne dans la **campagne** : l'hôte invite un ami depuis l'écran de sélection d'escouade. On est donc directement au **niveau 2** du README.
- Les tours sont **alternés**, comme un hotseat en réseau : l'hôte joue ses soldats, puis le client joue les siens, puis l'IA joue chez l'hôte. Les deux jeux font tourner le ruleset, et chacun « rejoue » l'historique envoyé par l'autre.
- Il s'appuie sur les primitives réseau du jeu : `XComGameStateNetworkManager`, `SendHistory`, `SendPartialHistory`, `SendMergeGameState`, `SendRemoteCommand`. Ces primitives sont bien **utilisables depuis UnrealScript**, et c'est l'enseignement le plus précieux.
- Le code est très bricolé : propriété des unités codée dans une statistique, environ 50 commandes texte, des dizaines de drapeaux booléens, beaucoup de code mort ou commenté. Le ruleset est une copie modifiée du ruleset vanilla, qui a beaucoup changé dans WOTC.
- **Verdict : on ne porte pas le code.** On s'en sert comme preuve de faisabilité et comme catalogue des pièges, puis on repart sur une architecture propre (voir la fin du document).

---

## 1. Contenu du package

| Élément | Rôle |
|---|---|
| `Src/Dragonpunk_CoOp/` (18 classes, ~8 500 lignes) | Le mod |
| `Src/XComGame/` + `Script/XComGame.u` (~2 000 classes) | Copie du package de base. **Aucune trace de modification trouvée** (pas de commentaire Dragonpunk). Probablement un artefact du build ModBuddy de l'époque plutôt qu'un vrai Highlander. À confirmer par un diff quand le SDK sera là, sans bloquer la suite. |
| `Config/XComEngine.ini` | Déclare le package, augmente les timeouts TCP (600 s) |
| `Config/XComGame.ini`, `Localization/` | Vides ou triviaux |

### Les classes et leur rôle

| Classe | Lignes | Rôle |
|---|---|---|
| `X2TacticalCoOpGameRuleset` | 3 984 | Ruleset tactique co-op. Copie modifiée de `X2TacticalGameRuleset` : machine à états des tours et synchronisation |
| `XComCo_Op_ConnectionSetup` | 1 869 | Session Steam, invitation, serveur et client, synchronisation de l'escouade, lancement de la mission |
| `UI_Listener_SquadSelect` | 665 | `UIScreenListener` : boutons « Invite Friend » et « Select Soldier » sur la sélection d'escouade, nettoyage en fin de mission |
| `X2Ability_DefaultAbilitySet_CoOpHackFix` | 513 | Rend le piratage et le pillage disponibles en mode MP, et adapte la visualisation du piratage (seul le joueur concerné voit le mini-jeu) |
| `XComCoOpTacticalController` | 313 | Sélection limitée aux unités possédées, fin de tour par joueur |
| `XComCoOpReplayMgr` | 259 | Rejoue (visualise) les GameStates reçus de l'autre joueur |
| `XCom_Co_Op_TacticalGameManager` | 209 | **Non utilisé** (« NOT USING THIS CLASS ») |
| `XComCoOpTacticalGame` | 163 | GameInfo co-op, qui branche le ruleset, le controller et la GRI |
| `XComCoOpInput` | 135 | Input : cycle et clic limités aux unités possédées, état `BlockingInput` |
| `X2_Actor_InviteButtonManager` | 126 | Affiche ou masque les boutons d'invitation (timer à 0,05 s) |
| `XComOnlineGameSearchDeathmatchCoop` | 85 | Filtre de recherche de session |
| `XComMPCOOPGRI` / `XComMPCOOPPRI` | 68 / 33 | Replication info, « not really in use » |
| `UIPanel_TickActor` | 42 | Timer pour forcer la connexion du client |
| `XComOnlineEventMgr_Co_Op_Override` | 25 | Expose des membres protégés de l'OnlineEventMgr |
| `UISquadSelect_ListItem_Invite` | 24 | « TO DELETE » |
| `XComGameState_Unit_Helper` | 7 | Change le grade d'une unité |
| `X2DownloadableContentInfo_Dragonpunk_CoOp` | 26 | Vide |

---

## 2. Déroulement d'une partie

### 2.1 Connexion (stratégie, écran de sélection d'escouade)

1. `UI_Listener_SquadSelect` ajoute « Select Soldier » et « Invite Friend » sur chaque emplacement vide.
2. L'hôte clique sur **Invite Friend** :
   - il crée une **session Steam déguisée en Deathmatch non classé**, avec des valeurs magiques `MaxSquadCost = 1234567` et `TurnTimeSeconds = 1234567` qui marquent la partie comme co-op ;
   - il ouvre l'overlay Steam pour inviter ;
   - il crée le serveur (`NetManager.CreateServer`, URL `XComShell_Multiplayer.umap?Game=Dragonpunk_CoOp.XComCoOpTacticalGame`).
3. Le client accepte l'invitation Steam. Le mod a remplacé le délégué `OnGameInviteAccepted` de l'OnlineEventMgr. Le client reconnaît une invitation co-op grâce aux valeurs magiques (`IsInvitedToCoOp`). Il fait `CreateClient`, puis force la connexion par timer (`ForceConnectionAttempt`).
4. **Vérification des mods** : le client envoie sa liste de mods et DLC (`SwapMods`), et un avertissement s'affiche en cas de différence.
5. Le client demande l'historique (`RequestHistory`). L'hôte envoie **tout son historique de campagne** (`SendHistory`). Le client **remplace son propre état de jeu par celui de l'hôte**.
6. **Import des soldats du client** (`LoadPlayersFromClient`) : on lit la dernière sauvegarde du client, et pour chaque soldat vivant on crée un **clone** dans l'équipage de l'hôte. Le clone reçoit le même template, l'apparence, le nom suffixé « (Remote Unit) », les promotions rejouées, les compétences rachetées et les stats copiées. On lui applique **le meilleur équipement disponible**, donc pas son vrai équipement.
7. **Synchronisation de l'escouade** : chaque modification de l'escouade est envoyée par `SendMergeGameState`. Les listes `ServerSquad` et `ClientSquad` (qui contrôle quel soldat) sont envoyées comme chaîne d'ObjectIDs dans la commande `UpdateSquad`.
8. Seul l'hôte voit le bouton **Launch** (il est masqué chez le client).

### 2.2 Lancement de la mission

- L'hôte construit le start state tactique (`SetupStartState`, `CreateBD`, `SetupMapData`). La commande de map force `?game=Dragonpunk_CoOp.XComCoOpTacticalGame`.
- **Propriété des unités** : les soldats du client reçoivent `eStat_FlightFuel = 10`. Tout le code de contrôle teste `GetMaxStat(eStat_FlightFuel) == 10` pour savoir si une unité appartient au client.
- L'historique est renvoyé, puis l'hôte lance `LoadGame` et le client charge la map à son tour.

### 2.3 Tactique : les tours

Il n'y a qu'**un seul joueur XCOM** dans le GameState. La répartition entre l'hôte et le client se fait par unité (via `FlightFuel`).

États ajoutés au ruleset :

```
TurnPhase_Begin_Coop → TurnPhase_BeginPlayerTurn → TurnPhase_CoOp_UnitActions → TurnPhase_EndPlayerTurn
                                    ↑                        ↕ (SwitchTurn)
                                    └──────────────── PerformingReplay
```

- Pendant le tour XCOM, **un seul joueur agit à la fois**. Quand l'hôte n'a plus d'actions ou termine son tour, il envoie un `SendPartialHistory` puis `SwitchTurn`. Le client sort du replay et joue ses unités, pendant que l'hôte passe en `PerformingReplay`. Et ainsi de suite.
- **Tour alien** : seul l'hôte fait tourner l'IA. Chez le client, `XGAIPlayer.m_bSkipAI = true` et les événements de début ou fin de tour ne sont pas déclenchés. Il se contente de rejouer l'historique reçu.
- **Visualisation distante** : `XComCoOpReplayMgr.StepReplayForward` avance dans l'historique reçu frame par frame. Il met à jour le VisibilityMgr et `XComWorldData`, puis construit la visualisation.
- La fin de tour de l'hôte (`PerformEndTurn`) ne termine que *son* tour (`ServerRequestEndTurn`).
- **Timers de mission ×3** : la variable Kismet `DefaultTurns` est multipliée par 3. C'est probablement pour compenser le décompte des tours en co-op, ou par simple confort.

### 2.4 Fin de mission

- Sur `UIMissionSummary` : nettoyage, retrait de l'évacuation et de `FlightFuel`, restauration des templates de piratage et de pillage.
- Sur `UIAvengerHUD` : les soldats « (Remote Unit) » sont **renvoyés** de l'équipage de l'hôte.
- Sur `UIAfterAction` : déconnexion.
- **Rien ne revient dans la campagne du client** : pas d'XP, de blessures ni de morts pour ses vrais soldats.

---

## 3. Protocole réseau

Il n'y a aucun protocole structuré : ce sont des chaînes envoyées par `SendRemoteCommand`, traitées par des `if (Command ~= "...")` répartis dans au moins 6 classes et plusieurs états. En voici un échantillon :

`RequestHistory`, `HistoryReceived`, `HistoryConfirmed`, `HistoryConfirmedPopUp`, `HistoryConfirmedLoadGame`, `HostJoined`, `ClientJoined`, `SwapMods`, `FixIgnoreSS(_Fix)`, `UpdateSquad`, `SyncClientUnits`, `LoadGame`, `ImComingBaby`, `MergeStateReceived`, `RegisterGameStateWatcher`, `UnRegisterONGSD`, `SwitchTurn`, `Switch_Turn_NonXCom`, `ServerRequestEndTurn`, `ServerEndTurn`, `InReplayMode(_ButtonActivated)`, `GoToReplay`, `EndOfReplay`, `ReadyForPartial`, `ReadyToReceive`, `ReadyForTurnHistory`, `RequestTurnHistory`, `ClientReadyForAITurn`, `ReadyToSendAITurn`, `UpdateUI`, `ChangeUIToAlien`, `XComTurnEnded`, `ForceSync`, `EndTacticalGame`, `SetCurrentTime`, `Heartbeat`, `DisableControls`, `UnlockInput`…

La synchronisation repose sur des drapeaux booléens (`bSendingPartialHistory`, `bOtherPlayerInReplay`, `bServerEndedTurn`, `HasEndedLocalTurn`… plus de 30 au total) et sur des boucles `while(flag) sleep(0.0)` dans les blocs d'état latents.

Primitives du moteur utilisées :

| API | Usage |
|---|---|
| `NetManager.CreateServer / CreateClient / ForceConnectionAttempt` | Connexion |
| `SendHistory(History, EventMgr)` | Envoi de l'historique **complet** |
| `SendPartialHistory(History, EventMgr)` | Envoi incrémental (tactique) |
| `SendMergeGameState(GameState)` | Envoi d'un seul GameState à fusionner (escouade) |
| `SendRemoteCommand(name, bytes)` + `AddCommandParam_String/Int` | Commandes |
| Délégués `AddReceiveHistoryDelegate`, `AddReceivePartialHistoryDelegate`, `AddReceiveMergeGameStateDelegate`, `AddReceiveRemoteCommandDelegate`, `AddPlayerJoinedDelegate`, `AddNotifyConnectionClosedDelegate` | Réception |
| Le ruleset déclare aussi `ReceiveGameStateContext(Context)` | **Envoi de contextes d'action** : piste intéressante pour un modèle « le client demande, l'hôte exécute » (voir §5) |

---

## 4. Problèmes identifiés

| # | Problème | Conséquence |
|---|---|---|
| 1 | Propriété des unités codée dans `eStat_FlightFuel = 10` | Fragile, entre en conflit avec tout mod ou capacité qui touche cette stat, et doit être nettoyée après la mission |
| 2 | Tours alternés stricts | Lent : chaque joueur attend l'autre. Ce n'est pas du vrai co-op simultané |
| 3 | Les deux jeux font tourner le ruleset complet avec des exceptions (« skip AI chez le client ») | Source majeure de désynchronisations. Deux autorités partielles |
| 4 | Envois répétés de l'historique complet | Lourd, risque de timeouts (d'où les timeouts TCP à 600 s) |
| 5 | Protocole en chaînes libres, drapeaux, boucles d'attente | Ingérable et indébogable. Des blocages sont probables |
| 6 | Le client remplace son historique par celui de l'hôte, ses soldats sont des clones | Pas de progression pour le client, risque pour sa sauvegarde si quelque chose se passe mal |
| 7 | Ruleset copié du vanilla (~4 000 lignes) | Inutilisable sur WOTC, dont le ruleset a beaucoup évolué (Chosen, Lost, nouvelles phases). Toute mise à jour du jeu casse le mod |
| 8 | Hooks UI par timer à 0,05 s, manipulation de la GRI et des délégués de l'OnlineEventMgr | Fragile, conflits avec les autres mods d'UI |
| 9 | Valeurs magiques 1234567 dans les réglages Deathmatch | Fonctionnel mais bricolé |
| 10 | Beaucoup de code mort, de classes « TO DELETE » et de blocs commentés | Bruit |

---

## 5. Ce qu'on garde et ce qu'on change

### À garder (idées et techniques validées)

- **Les primitives réseau** de `XComGameStateNetworkManager` sont accessibles et suffisantes pour transporter des GameStates et des commandes.
- **La session Steam** via `OnlineSubsystem` et le système d'invitation MP existant, avec reconnaissance d'une partie co-op par ses réglages.
- **`XComReplayMgr` et `XComMPReplayMgr`** pour visualiser des états reçus.
- **La disponibilité des capacités en MP** : le piratage et le pillage sont bloqués par `BITFIELD_GAMEAREA_Multiplayer`, il faut les rouvrir. Il faudra sans doute faire de même pour d'autres capacités WOTC (liens, Chosen…).
- **La comparaison des mods installés** entre les joueurs.
- **Une liste de pièges** : visualisation du mini-jeu de piratage, écran de pillage (`UIInventoryTactical`), évacuation, timers Kismet, nettoyage après la mission.

### À faire autrement (proposition, à valider par l'étude de `SrcOrig` WOTC)

1. **Une seule autorité : l'hôte.** Seul l'hôte fait tourner les règles et l'IA. Le client **n'exécute rien** : il envoie des **demandes d'action** (contexte d'ability ou de mouvement), l'hôte les valide, les soumet, puis diffuse les GameStates obtenus. Le client ne fait que visualiser. C'est le modèle client-serveur classique, et il élimine par construction la plupart des désynchronisations.
   → À vérifier en priorité : comment le PvP de WOTC (`X2TacticalMPGameRuleset`, `XComGameStateNetworkManager`) transmet les actions, et si l'envoi de `XComGameStateContext` est exploitable.
2. **Tour XCOM simultané** : les deux joueurs agissent en même temps sur leurs propres soldats. L'hôte sérialise les demandes. Le tour se termine quand les deux joueurs ont cliqué sur « fin de tour ».
3. **Une propriété explicite** : une `UnitValue` (`'CoOpOwner'`) ou un composant d'état dédié, sérialisé dans l'historique, sans détourner une statistique.
4. **Ne pas copier le ruleset.** On le sous-classe en surchargeant le minimum, ou on passe par les hooks du Community Highlander WOTC. Le but est de survivre aux mises à jour et de rester compatible avec les autres mods.
5. **Un protocole structuré** : un dispatcher unique, des commandes déclarées en un seul endroit et une machine à états documentée.
6. **Commencer par une mission isolée (niveau 1)**, sans campagne. Le problème des soldats du client (clones, progression) est repoussé au niveau 2, avec une meilleure solution : un export et import explicite du soldat, puis un retour des résultats dans la campagne du client.

### Questions ouvertes pour l'étude de WOTC

- Le PvP WOTC utilise-t-il un ou deux `XComGameState_Player` humains ? Peut-on avoir deux joueurs humains dans `eTeam_XCom` ?
- Le moteur permet-il au client d'envoyer un contexte d'action que l'hôte exécute (`ReceiveGameStateContext`) ?
- Où le jeu impose-t-il « un seul joueur actif » pendant la phase d'actions (`CachedUnitActionPlayerRef`, `TurnPhase_UnitActions`) ?
- Quelles capacités et quels systèmes WOTC sont marqués « hors MP » ?
- Les sessions Steam MP fonctionnent-elles encore aujourd'hui (serveurs 2K/Firaxis) ? **Point critique à tester tôt.**
