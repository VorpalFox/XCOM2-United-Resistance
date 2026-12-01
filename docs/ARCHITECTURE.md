# United Resistance : architecture technique

Ce document décrit **toute** la structure du mod : les fichiers, les classes, les fonctions, le protocole réseau, les flux d'exécution et les règles à respecter. Il est tenu à jour à chaque modification du code. Pour la présentation générale, voir le [README](../README.md).

> État : prototype. Une partie du code vient du spike technique (`UR_NetSpike`) et sera réorganisée au fil des chantiers. Les éléments marqués **(dev)** sont des outils de mise au point destinés à disparaître ou à être cachés.

---

## 1. Principes

| Principe | Conséquence dans le code |
|---|---|
| **L'hôte fait autorité** | Seul l'hôte exécute les règles du jeu (ruleset, IA, aléatoire). Le client n'ajoute jamais rien à son historique lui-même. |
| **Le client rejoint comme on charge une sauvegarde** | L'hôte envoie son historique complet. Le client ouvre la même carte avec la classe de jeu JcJ : le jeu prend le chemin `LoadGame` et reconstruit tout à partir de l'historique. |
| **Le client reste en replay** | Le replay JcJ (`XComMPReplayMgr`) visualise les frames que l'hôte diffuse ensuite (historique partiel). |
| **Les actions du client passent par l'hôte** | Le ruleset du client intercepte ce que l'interface soumet, l'envoie à l'hôte, qui vérifie, **reconstruit** l'action et l'exécute. Le résultat revient par l'historique partiel. |
| **Pas de code natif, pas de Highlander** (pour l'instant) | Tout passe par des points d'extension officiels : `X2DownloadableContentInfo`, `UIScreenListener`, `ModClassOverrides`, délégués du `XComGameStateNetworkManager`. |
| **Couche réseau du jeu** | On réutilise le `XComGameStateNetworkManager` du JcJ : connexion IP directe, « remote commands », envoi d'historique. Pas de transport maison. |

---

## 2. Arborescence du dépôt

```
XCOM_Multi/
├── README.md                       présentation, installation, commandes
├── build.cmd                       compilation en ligne de commande : build.cmd [default|debug]
├── UnitedResistance.XCOM_sln       solution ModBuddy
├── .gitignore
├── .scripts/
│   ├── build.ps1                   point d'entrée du build (nom du mod, options)
│   └── X2ModBuildCommon/           outil de build v1.2.1 (copie, licence MIT incluse)
├── .vscode/                        non publié : tâches de build et réglages de l'éditeur
├── docs/
│   ├── ARCHITECTURE.md             ce document
│   ├── DEVELOPMENT.md              outils, chemins, méthode de test en jeu
│   ├── JOURNAL.md                  journal d'avancement détaillé
│   ├── TESTING.md                  test automatique (outil de dev, séparé du mod)
│   ├── old_mod_analysis.md         analyse de l'ancien mod Tactical Co-Op
│   ├── wotc_mp_internals.md        fonctionnement du multijoueur de WOTC
│   ├── spike2_plan.md              spike, étape 2 : mission partagée
│   └── proto1_client_ui_plan.md    prototype niv. 1, chantier 1 : interface du client
├── UnitedResistance/               LE MOD (ce qui est publié sur le Workshop)
│   ├── UnitedResistance.x2proj     métadonnées : titre, description, Workshop ID, fichiers
│   ├── ModPreview.jpg              vignette du Workshop
│   ├── Config/
│   │   ├── XComEngine.ini          déclaration du package + remplacements de classes
│   │   ├── XComGame.ini            identifiant du DLCInfo
│   │   └── XComEditor.ini          package chargé par l'éditeur
│   ├── Localization/
│   │   └── XComGame.int            textes localisés (vide pour l'instant)
│   └── Src/UnitedResistance/Classes/   code UnrealScript (voir section 4)
├── tools/
│   └── autotest.ps1                (dev) test co-op automatique, voir TESTING.md
├── reference/                      non publié : ancien mod, sources du Highlander
└── BuildCache/                     non publié : cache du build
```

Le build (`build.cmd` → `.scripts/build.ps1` → X2ModBuildCommon) copie les sources du SDK, y ajoute celles du mod, compile, puis **déploie** dans `…\XCOM 2\XCom2-WarOfTheChosen\XComGame\Mods\UnitedResistance\`.

---

## 3. Configuration

### `Config/XComEngine.ini`

```ini
[Engine.ScriptPackages]
+NonNativePackages=UnitedResistance

[Engine.Engine]
+ModClassOverrides=(BaseGameClass="X2TacticalMPGameRuleset", ModClass="UnitedResistance.UR_ClientRuleset")
+ModClassOverrides=(BaseGameClass="XComMPTacticalController", ModClass="UnitedResistance.UR_MPTacticalController")
+ModClassOverrides=(BaseGameClass="X2Action_CameraFollowUnit", ModClass="UnitedResistance.UR_Action_CameraFollowUnit")
```

- `NonNativePackages` : charge notre package de script.
- `ModClassOverrides` : chaque fois que le jeu crée un `X2TacticalMPGameRuleset` (ruleset du JcJ), il crée un `UR_ClientRuleset` à la place.
  - **Pourquoi** : le client doit charger la mission avec `?game=XComGame.XComMPTacticalGame`. `XComGameInfo.SetGameType` n'accepte qu'une liste fixe de classes de jeu ; toute autre classe (par exemple une sous-classe à nous) retombe silencieusement sur `XComTacticalGame`, le jeu solo, sans replay ni synchro. On ne peut donc pas changer la classe de jeu, seulement son ruleset.
  - **Effet sur le JcJ normal** : aucun. `UR_ClientRuleset` se comporte exactement comme l'original tant qu'un client United Resistance ne l'a pas rendu « interactif ».
- Deuxième `ModClassOverrides` : le contrôleur du joueur de la classe de jeu JcJ (`XComMPTacticalController`, celle que le client utilise) devient `UR_MPTacticalController`.
  - **Pourquoi** : certaines fonctions de l'interface passent par le contrôleur, pas par le ruleset (changement d'état d'entrée, bouton Fin de tour). Voir section 4.6.
  - **Attention** : remplacer `XComTacticalController` ne suffit pas. Le jeu JcJ crée directement sa sous-classe `XComMPTacticalController`, et un remplacement ne s'applique qu'à la classe exacte créée.
  - **Effet ailleurs** : aucun. L'hôte (jeu solo) utilise `XComTacticalController`, non remplacé. Sur le client, chaque surcharge appelle l'original sauf si le ruleset est un `UR_ClientRuleset` interactif.
  - **Compatibilité** : un autre mod qui remplace aussi cette classe entrerait en conflit (un seul remplacement par classe). Le client l'affiche en console au lancement du replay s'il le détecte.
- Troisième `ModClassOverrides` : la caméra qui suit une unité en déplacement (`X2Action_CameraFollowUnit`) devient `UR_Action_CameraFollowUnit`. En JcJ, l'original ne suit que les déplacements des alliés dissimulés : sur le client, la caméra restait sur l'escouade pendant que les ennemis bougeaient. Voir section 4.7.

### `Config/XComGame.ini`

`[UnitedResistance.X2DownloadableContentInfo_UnitedResistance] DLCIdentifier="UnitedResistance"` : identifiant de notre DLCInfo.

### `Config/XComEditor.ini`

`+ModPackages=UnitedResistance` : nécessaire pour l'éditeur et le build.

### Configuration de l'utilisateur (dev)

Le jeu masque ses logs réseau. Pendant le développement, les lignes `Suppress=XCom_Net`, `XCom_NetDebug`, `XCom_Online`, `DevNet` et `DevOnline` sont commentées **dans la config de l'utilisateur** (`Documents\My Games\...\Config\XComEngine.ini`), car une config de mod est lue trop tard pour ce réglage. Voir [DEVELOPMENT.md](DEVELOPMENT.md). Ce n'est pas livré avec le mod.

---

## 4. Classes

Vue d'ensemble :

| Classe | Hérite de | Vit où | Durée de vie | Rôle |
|---|---|---|---|---|
| `X2DownloadableContentInfo_UnitedResistance` | `X2DownloadableContentInfo` | hôte + client | tout le jeu | Point d'entrée du mod, commandes console, détient `UR_NetSpike` |
| `UR_NetSpike` | `Object` | hôte + client | tout le jeu (survit aux changements de carte) | Connexion, réception des messages réseau, partage de mission, commandes de debug |
| `UR_HostSync` | `Actor` | hôte | une mission | Diffuse les nouvelles frames d'historique au client |
| `UR_ClientTacticalListener` | `UIScreenListener` | client | écoute le HUD tactique | Lance le replay du client une fois la carte chargée |
| `UR_ClientRuleset` | `X2TacticalMPGameRuleset` | client | une mission | Intercepte les actions de l'interface du client |
| `UR_MPTacticalController` | `XComMPTacticalController` | client | une mission | Débloque l'interface du client pendant le replay, envoie la fin de tour |
| `UR_Action_CameraFollowUnit` | `X2Action_CameraFollowUnit` | client (et JcJ normal, sans effet) | une action de visualisation | La caméra suit les déplacements visibles, ennemis compris, comme en solo |
| `UR_Actions` | `Object` (statique) | hôte + client | — | Format réseau des actions, validation et exécution sur l'hôte |

Les classes `UR_AutoTest*` ne font pas partie du fonctionnement du mod : c'est l'outil de test automatique, inactif sans son fichier de config. Elles sont décrites dans [TESTING.md](TESTING.md).

```
 CLIENT                                              HÔTE
 ──────                                              ────
 Interface tactique normale                          Jeu solo normal (X2TacticalGameRuleset)
      │ soumet un contexte                                 ▲
      ▼                                                    │ ActivateAbility (contexte reconstruit)
 UR_ClientRuleset ──► UR_Actions.HandleClientContext       │
                        │ UR_Action ───────────────────► UR_NetSpike.OnRemoteCommand
                        │                                  └► UR_Actions.ExecuteOnHost
                        │ ◄────────────── UR_ActionResult ─┘
                        ▼                                  │ l'historique grandit
 UR_Actions.OnActionResult (son, console)           UR_HostSync.Tick
                                                           │ SendPartialHistory
 XComMPReplayMgr (replay JcJ) ◄────────────────────────────┘
      │ visualise les nouvelles frames
      └► X2TacticalMPGameRuleset renvoie "HistoryReceived" ───► UR_HostSync.OnHistoryAcknowledged
```

### 4.1 `X2DownloadableContentInfo_UnitedResistance`

Point d'entrée, instancié par le jeu au démarrage (un objet par mod). Les fonctions `exec` d'un DLCInfo sont des **commandes console** (il faut `-allowconsole`).

| Élément | Description |
|---|---|
| `var UR_NetSpike NetSpike` | L'unique instance de `UR_NetSpike`, créée à la demande. |
| `OnPostTemplatesCreated()` | Écrit `Mod loaded - templates created.` dans le log (vérifie que le mod est chargé). |
| `OnLoadedSavedGame()`, `InstallNewCampaign()` | Vides. |
| `URHost`, `URJoin`, `URLeave`, `URSend`, `URPing`, `URStatus` | Connexion et tests réseau → `UR_NetSpike`. |
| `URShare`, `URClientGame`, `URReplay` | Partage de mission → `UR_NetSpike`. |
| `URUnits`, `URMove` | **(dev)** Déplacement par la console (spike 2c). |
| `URForward` | **(dev)** Active/désactive l'envoi des actions du client. |
| `GetNetSpike()` | Raccourci vers `FindNetSpike()`. |
| `static FindNetSpike()` | Retrouve **notre** DLCInfo parmi ceux enregistrés auprès du jeu (`ONLINEEVENTMGR.GetDLCInfos`) et renvoie son `NetSpike`, créé si besoin. Utilisé partout (listener, actions) pour partager le même état. |

Détail des commandes : voir la table du [README](../README.md#commandes-console).

### 4.2 `UR_NetSpike`

Objet central, hérité du spike technique. **Survit aux changements de carte** : il ne doit jamais garder de référence à un acteur (voir règles, section 7).

**Constantes** (noms des remote commands, voir section 5) : `CMD_MSG`, `CMD_PING`, `CMD_PONG`, `CMD_LOAD_MISSION`, `CMD_CLIENT_READY`, `CMD_MOVE_REQUEST`, `CMD_MOVE_RESULT`, `CMD_MP_HISTORY_RECEIVED`. `DEFAULT_PORT = 7777`, `DEFAULT_ADDRESS = "127.0.0.1"`.

**Variables**

| Variable | Côté | Description |
|---|---|---|
| `bListening` | les deux | Nos délégués réseau sont enregistrés. |
| `NextPingId`, `PingSentTimes` | les deux | Mesure des pings. |
| `ClientGameClass` | client | Classe de jeu pour charger la mission partagée. Défaut : `XComGame.XComMPTacticalGame`. |
| `bLoadMissionRequested` | client | L'hôte a demandé le chargement. |
| `bHistoryReceived` | client | L'historique complet est arrivé. |
| `bIsSharedMissionClient` | client | On est (ou on va être) dans une mission partagée. Lu par `UR_ClientTacticalListener`. |
| `bForwardActions` | client | Envoyer les actions de l'interface à l'hôte (défaut `true`). |

**Fonctions**

| Fonction | Côté | Description |
|---|---|---|
| `Host(Port)` | hôte | `CreateServer` sur le port, et écoute. |
| `Join(Address, Port)` | client | Enlève les guillemets, applique les valeurs par défaut, `CreateClient` puis `ForceConnectionAttempt`. |
| `Leave()` | les deux | `Disconnect` et arrêt de l'écoute. |
| `LogStatus()` | les deux | Rôle, connexions, état de validation. |
| `ShareMission()` | hôte | Vérifie qu'on héberge et qu'on est en mission, envoie l'historique complet (`SendHistory`), prépare `UR_HostSync` (`OnFullHistorySent`), puis envoie `UR_LoadMission`. |
| `OnReceiveHistory()` | client | Délégué : historique complet reçu (le code natif a déjà remplacé notre historique). Ignoré si on est déjà en mission. |
| `TryLoadSharedMission()` | client | Attend d'avoir **et** la demande **et** l'historique (ils arrivent dans un ordre quelconque), puis `open <PlotMapName>?game=<ClientGameClass>`. |
| `StartClientReplay()` | client | Appelée par le listener jusqu'à ce qu'elle renvoie `true`. Attend que le ruleset ait fini `LoadTacticalGame`, lance `XComMPReplayMgr.ResumeReplay()`, envoie `UR_ClientReady`, puis rend le ruleset interactif (`UR_ClientRuleset.SetInteractive(true)`). Affiche une erreur en console si le replay JcJ ou notre ruleset manque. |
| `SetClientGameClass()` | client | **(dev)** Change `ClientGameClass`. |
| `OnReceivePartialHistory()` | client | Délégué : écrit la taille de l'historique dans le log (le ruleset JcJ fait le reste). |
| `OnConnectionClosed()` | les deux | Délégué : prévient `UR_HostSync` (l'hôte continue seul). Sa simple présence empêche le jeu de renvoyer au menu principal. |
| `static GetOrSpawnHostSync()`, `static FindHostSync()` | hôte | Retrouve (par `AllActors`) ou crée l'acteur `UR_HostSync` de la carte actuelle. |
| `SendEmptyCommand(Command)` | les deux | Remote command sans paramètre. |
| `SetForwardActions(bEnable)` | client | **(dev)** `URForward`. |
| `static GetPlotMapName()` | les deux | Carte de la mission, lue dans `XComGameState_BattleData`. |
| `ListUnits()` | les deux | **(dev)** Liste numérotée des soldats XCOM. |
| `RequestMove()` | client | **(dev)** Envoie `UR_MoveRequest`. |
| `ExecuteMoveRequest()` | hôte | **(dev)** Vérifie et exécute un déplacement par décalage de cases (`StandardMove`, `m_kReachableTilesCache.BuildPathToTile`, `ActivateAbility`). |
| `static GetXComUnits()` | les deux | Soldats XCOM vivants triés par ObjectID (même numérotation des deux côtés). |
| `static Say(Text)` | les deux | Écrit dans le log **et** dans la console du jeu (`ViewportConsole.OutputTextLine`, préfixe `[UR]`). |
| `SendMessage()`, `SendPing()` | les deux | **(dev)** `URSend`, `URPing`. |
| `OnRemoteCommand(Command, Params)` | les deux | Délégué : aiguillage de **toutes** les remote commands reçues (voir section 5). Les commandes inconnues (lobby, chat du jeu) sont écrites dans le log. |
| `StartListening()` / `StopListening()` | les deux | Enregistre / retire les délégués : remote command, historique, historique partiel, fermeture de connexion. |
| `static StripQuotes()` | — | La console garde les guillemets des arguments : on les enlève. |
| `static GetNetMgr()` | — | `XComGameStateNetworkManager`. |
| `static GetRole()` | — | `"host"` si `HasServerConnection()`, `"client"` si `HasClientConnection()`, sinon `"none"`. |
| `static GetLocalName()` | — | Nom du joueur local et rôle. |

### 4.3 `UR_HostSync`

Acteur invisible (`bHidden`, `bAlwaysTick` pour continuer pendant les menus), créé par `ShareMission` dans la carte de l'hôte. Il disparaît avec la carte.

| Élément | Description |
|---|---|
| `SETTLE_DELAY = 0.25` | L'historique doit rester stable 0,25 s avant un envoi (regroupe une chaîne de frames). |
| `ACK_TIMEOUT = 10` | Au-delà, on n'attend plus l'accusé de réception. |
| `bClientReady`, `bAwaitingAck`, `LastSentNumStates`, `LastSeenNumStates`, `SettleTime`, `AckWaitTime`, `NumSends` | État du contrôle de flux. |
| `OnFullHistorySent()` | Mémorise la taille envoyée, attend que le client soit prêt. |
| `OnClientReady()` | Reçu `UR_ClientReady` : la diffusion commence. |
| `OnClientLost()` | Connexion fermée : la diffusion s'arrête, la mission continue. |
| `OnHistoryAcknowledged()` | Reçu `HistoryReceived` : on peut renvoyer. |
| `Tick()` | Envoie `SendPartialHistory` si : client prêt, connexion présente, aucun accusé en attente, historique plus grand qu'au dernier envoi, stable depuis `SETTLE_DELAY`, et ruleset pas en train de construire un état (`BuildingLatentGameState`). |

### 4.4 `UR_ClientTacticalListener`

`UIScreenListener` sur `UITacticalHUD`. Le HUD apparaît avant que le ruleset ait fini de charger, d'où une attente active.

| Élément | Description |
|---|---|
| `POLL_INTERVAL = 0.5`, `MAX_POLLS = 120` | Une tentative toutes les 0,5 s pendant 60 s au plus. |
| `HUDScreen`, `NumPolls` | Écran porteur du timer, compteur. |
| `OnInit()` | Si on est client d'une mission partagée, lance le timer sur le HUD. |
| `PollStartReplay()` | Appelle `UR_NetSpike.StartClientReplay()` jusqu'au succès ou à l'abandon. |
| `OnRemoved()` | Oublie l'écran s'il est retiré. |

### 4.5 `UR_ClientRuleset`

Remplace `X2TacticalMPGameRuleset` partout (voir section 3). Tant que `bInteractive` est faux, chaque surcharge appelle simplement la version d'origine : le JcJ normal n'est pas touché.

| Élément | Description |
|---|---|
| `bInteractive` | Mis à `true` par `StartClientReplay` une fois le replay lancé. |
| `static IsCoopClientActive()` | Vrai si le ruleset actuel est un `UR_ClientRuleset` interactif. Utilisée par les autres remplacements de classes pour savoir s'ils doivent agir. |
| `CONTROL_CHECK_INTERVAL = 0.25` | Fréquence des contrôles ci-dessous. |
| `SetInteractive(bEnable)` | `true` (replay lancé) : appelle `EnsurePlayerControl` tout de suite, puis toutes les 0,25 s. `false` (connexion perdue) : arrête le timer, le ruleset redevient celui du JcJ d'origine. |
| `EnsurePlayerControl()` | Timer. Le replay ne joue jamais la logique de tour, donc le client n'obtient jamais seul « son » joueur, son unité ni ses contrôles : appelle les trois fonctions suivantes. |
| `EnsureControllingPlayer()` | Force le joueur XCOM comme `ControllingPlayer` du contrôleur (`SetControllingPlayer`, `SetTeamType`). Au chargement, le jeu prend le premier joueur non-IA sans identifiant réseau, pas forcément XCOM. Sans ça, Tab, les boutons de changement de soldat et la fin de tour ne marchent pas. |
| `EnsureInputState()` | Filet de sécurité (normalement `UR_MPTacticalController` force déjà les changements de l'interface). **Force** l'entrée à `ActiveUnit_Moving` si elle est en `Multiplayer_Inactive`, en `Cinematic` alors qu'aucune cinématique ne joue, ou en `UsingTargetingMethod` alors qu'aucun ciblage n'est ouvert (HUD baissé, pas de `TargetingMethod`). |
| `LastSelectedUnitID`, `bLastSelectedUnitCouldAct` | Dernier soldat vu sélectionné, et s'il pouvait agir à ce moment-là. |
| `EnsureSelectedUnit()` | Comme en solo : si aucun soldat n'est sélectionné (ou s'il est mort), ou si le soldat sélectionné **vient** d'utiliser sa dernière action, sélectionne le prochain soldat XCOM qui peut agir. Un soldat sans actions choisi volontairement (clic) reste sélectionné. Après une sélection, ré-entre de force dans `ActiveUnit_Moving` pour brancher l'aperçu de déplacement sur le nouveau soldat. Attend la fin des animations (`VisualizerBusy`) et des cinématiques. |
| `SubmitGameStateContext()` | Interceptée → `UR_Actions.HandleClientContext`. |
| `SubmitGameStateContexts()` | Interceptée, contexte par contexte. |
| `LatentSubmitGameStateContext()` | Interceptée (fonction native, surchargée en script), puis appelle le callback de l'interface avec `none` pour qu'elle nettoie son ciblage. |
| `SubmitGameState()` | Un état construit directement par l'interface : journalisé, nettoyé (`CleanupPendingGameState`), refusé. |

Rien n'est jamais exécuté localement : l'historique du client ne contient que des frames de l'hôte.

### 4.6 `UR_MPTacticalController`

Remplace `XComMPTacticalController` partout (voir section 3). Chaque surcharge appelle l'original, sauf si `UR_ClientRuleset.IsCoopClientActive()` est vrai (ruleset `UR_ClientRuleset` interactif : client synchronisé avec l'hôte).

| Élément | Description |
|---|---|
| `SetInputState(État, bForce)` | Force (`bForce = true`) tout changement d'état demandé par l'interface, sauf `Multiplayer_Inactive` et `''`, qui bloqueraient le joueur. Sans ça, pendant le replay, l'interface ne revient jamais à `ActiveUnit_Moving` après une capacité, une annulation ou un changement de soldat : pas d'aperçu de déplacement (l'état branche l'aperçu sur le soldat actif en y **entrant**), clics restés en mode ciblage, impossible de sélectionner un soldat au clic. |
| `PerformEndTurn(Type)` | Bouton Fin de tour du joueur : son de validation et `UR_Actions.RequestEndTurn`. Le chemin du JcJ (fenêtre de confirmation, puis vérification native « est-ce mon tour ? » dans `XGPlayer.EndTurn`) n'aboutit pas sur le client. Les fins de tour automatiques (minuteur) passent par l'original. |
| `Visualizer_SelectUnit(Unité)` | Si la sélection change pendant qu'une capacité est en train d'être visée (par exemple quand une action de l'hôte déplace le focus du client), annule d'abord le ciblage (`UITacticalHUD.CancelTargetingAction`). |

### 4.7 `UR_Action_CameraFollowUnit`

Remplace `X2Action_CameraFollowUnit` (voir section 3), l'action de visualisation qui fait suivre un déplacement par la caméra.

| Élément | Description |
|---|---|
| `state Executing` → `ShouldCameraFrameAction()` | Sur un client co-op actif : comportement solo (`!bNewUnitSelected`), donc la caméra suit aussi les ennemis. Ailleurs : l'original (en JcJ, seulement les alliés dissimulés). Le jeu n'ajoute cette caméra qu'aux déplacements visibles du joueur local (`X2VisualizerHelpers`), comme en solo. |

Restent à l'identique du JcJ, à surveiller : `X2Action_ExitCover` ne révèle jamais le brouillard de guerre en JcJ (`ShouldRevealFOW`) et ne cadre un tir ennemi que s'il est visible.

### 4.8 `UR_Actions`

Classe purement statique : format réseau des actions du joueur, côté client et côté hôte.

| Fonction | Côté | Description |
|---|---|---|
| `HandleClientContext(Context, Via)` | client | Un contexte de capacité (`XComGameStateContext_Ability`, ce qui inclut les déplacements) est encodé et envoyé en `UR_Action`. Une règle « passer le tour » (`XComGameStateContext_TacticalGameRule`, `eGameRule_SkipTurn`) passe par `RequestEndTurn` (secours : normalement `UR_MPTacticalController` intercepte le bouton avant). Les autres contextes sont journalisés `NOT SENT`. Respecte `bForwardActions`. |
| `RequestEndTurn(Via)` | client | Envoie `UR_EndTurn` à l'hôte. Respecte `bForwardActions`. |
| `EndTurnOnHost()` | hôte | Vérifie que c'est le tour XCOM (`TurnPhase_UnitActions`, joueur actif XCOM), libère la sélection de l'hôte, puis soumet la même règle `eGameRule_SkipTurn` que le bouton de l'hôte. Pour l'instant, la fin de tour d'un joueur termine le tour pour tous (tour simultané : chantier 3). |
| `OnActionResult(Message)` | client | Affiche la réponse de l'hôte dans la console ; son d'erreur si elle ne commence pas par `OK`. |
| `Encode(Context, Params)` | client | Voir le format en section 5. |
| `Describe(Context)` | client | Résumé lisible pour le log. |
| `ExecuteOnHost(Params)` | hôte | Décode, puis vérifie : la capacité existe, appartient à l'unité source, unité XCOM vivante ; l'action est dans le cache des règles (`GetGameRulesCache_Unit`) avec `AA_Success` ; la cible principale est parmi les `AvailableTargets` de l'hôte (index 0 pour une capacité visant une position, -1 sans cible). Recopie les multi-cibles du client. Appelle `ActivateAbility(...)` : **l'hôte construit son propre contexte**, avec sa propre graine aléatoire. Renvoie `OK: ...`, `refused: ...` ou `failed: ...`. |
| `AddInt`, `GetInt`, `AddTiles`, `GetTiles` | — | Encodage via `AddCommandParam_Int` / `GetCommandParam_Int`. |

Limites connues : pas encore de contrôle de propriété des unités (chantier 2) ; les multi-cibles viennent du client (à recalculer sur l'hôte) ; seul le premier chemin de déplacement est transmis.

---

## 5. Protocole réseau

Tout passe par le `XComGameStateNetworkManager` du jeu, en IP directe (port 7777 par défaut).

- **Remote commands** : `SendRemoteCommand(Nom, Octets)`, reçues par `OnRemoteCommand`. Paramètres encodés avec `AddCommandParam_Int/String`, lus dans le même ordre.
- **Historique** : `SendHistory` (complet) et `SendPartialHistory` (frames nouvelles), reçus nativement par le client.
- **Pas d'ordre garanti** entre remote commands et historique : le client attend les deux quand il en a besoin.

| Commande | Sens | Paramètres | Effet |
|---|---|---|---|
| `UR_Msg` | ↔ | string expéditeur, string texte | **(dev)** Message texte. |
| `UR_Ping` / `UR_Pong` | ↔ | int id | **(dev)** Mesure du temps aller-retour. |
| *(historique complet)* | H → C | — | Envoyé par `URShare`. |
| `UR_LoadMission` | H → C | — | Le client charge la carte de l'historique reçu. |
| `UR_ClientReady` | C → H | — | Replay du client lancé : l'hôte commence la diffusion. |
| *(historique partiel)* | H → C | — | Nouvelles frames, visualisées par le replay. |
| `HistoryReceived` | C → H | — | Envoyé **par le jeu** (ruleset JcJ) après chaque historique reçu ; sert d'accusé de réception. |
| `UR_Action` | C → H | voir ci-dessous | Action du joueur client. |
| `UR_EndTurn` | C → H | — | Le joueur client a appuyé sur Fin de tour. |
| `UR_ActionResult` | H → C | string | Réponse à `UR_Action` ou `UR_EndTurn` : `OK: …` / `refused: …` / `failed: …`. |
| `UR_MoveRequest` | C → H | int ObjectID, int dx, int dy | **(dev)** Déplacement par la console. |
| `UR_MoveResult` | H → C | string | **(dev)** Réponse. |

**Format de `UR_Action`** (que des int, dans cet ordre) :

```
AbilityID, SourceID, PrimaryTargetID,
NbMultiCibles, ObjectID × NbMultiCibles,
NbPositions, (X, Y, Z) × NbPositions        unités Unreal, arrondies
NbCasesChemin, (X, Y, Z) × NbCasesChemin    premier chemin de déplacement
NbPointsPassage, (X, Y, Z) × NbPointsPassage
```

---

## 6. Flux d'exécution

### 6.1 Connexion

1. Hôte : `URHost` → `CreateServer`. Client : `URJoin` → `CreateClient` + `ForceConnectionAttempt`.
2. Les deux enregistrent leurs délégués (`StartListening`). La connexion survit aux changements de carte.

### 6.2 Partage de la mission

1. Hôte, en mission : `URShare` → `SendHistory`, création de `UR_HostSync`, `UR_LoadMission`.
2. Client : à réception des deux → `open <Plot>?game=XComGame.XComMPTacticalGame`.
3. Le jeu crée le ruleset JcJ, remplacé par `UR_ClientRuleset`. `XComTacticalGRI.InitBattle` ne trouve pas d'état de départ en haut de l'historique → chemin `LoadGame`, comme pour une sauvegarde.
4. Le HUD apparaît → `UR_ClientTacticalListener` interroge `StartClientReplay` toutes les 0,5 s.
5. Ruleset chargé → `ResumeReplay`, `UR_ClientReady`, `SetInteractive(true)` (joueur XCOM, entrée et soldat sélectionné vérifiés toutes les 0,25 s), message « Synchronized with the host » en console.

### 6.3 Diffusion (hôte → client)

À chaque action (de l'hôte, du client ou de l'IA), l'historique de l'hôte grandit → `UR_HostSync.Tick` envoie un historique partiel une fois l'historique stable → le replay du client visualise → le ruleset du client renvoie `HistoryReceived`.

### 6.4 Action du client

1. Le joueur clique (capacité, déplacement…) → l'interface construit un `XComGameStateContext_Ability` et le soumet au ruleset.
2. `UR_ClientRuleset` l'intercepte → `UR_Actions.HandleClientContext` → `UR_Action`.
3. Hôte : `ExecuteOnHost` valide et appelle `ActivateAbility` → l'historique de l'hôte grandit → 6.3.
4. Hôte → `UR_ActionResult` → console du client, son d'erreur en cas de refus.

### 6.5 Déconnexion

`NotifyConnectionClosed` → `UR_NetSpike.OnConnectionClosed` → hôte : `UR_HostSync.OnClientLost`, la mission continue seule ; client : `UR_ClientRuleset.SetInteractive(false)`, plus d'interception. Connu : la liste des connexions garde une entrée, à nettoyer avant de pouvoir se reconnecter.

---

## 7. Règles et pièges

- **Pas de référence à un acteur dans un objet qui survit aux cartes** (`UR_NetSpike`, DLCInfo) : cela empêche le ramasse-miettes de libérer l'ancienne carte. Retrouver les acteurs avec `AllActors`.
- **Classe de jeu** : seules les classes reconnues par `XComGameInfo.SetGameType` sont acceptées dans `?game=`. Pour modifier le comportement, remplacer une classe *utilisée* par la classe de jeu (`ModClassOverrides`), pas la classe de jeu elle-même.
- **`ModClassOverrides` et sous-classes** : un remplacement ne s'applique qu'à la classe exacte que le jeu crée, pas à ses sous-classes. Le jeu JcJ crée `XComMPTacticalController`, pas `XComTacticalController` : c'est la première qu'il faut remplacer. `UR_ClientRuleset.SetInteractive` vérifie la classe du contrôleur et prévient en console.
- **Entrée pendant un replay** : `SetInputState(État)` ne fait rien tant que `bInReplay` est vrai (sauf tutoriel) ; il faut `SetInputState(État, true)`. Le jeu, lui, ne force jamais (fin d'une capacité, annulation, sélection d'un soldat) : `UR_MPTacticalController.SetInputState` force donc ces changements sur le client, et `UR_ClientRuleset.EnsureInputState` corrige ce qui aurait échappé. Entrer dans `ActiveUnit_Moving` sans soldat actif ne branche pas l'aperçu de déplacement : il faut y ré-entrer après la sélection.
- **Joueur local** : `XGPlayer.IsRemotePlayer` considère comme local tout joueur sans identifiant réseau ; dans une partie solo chargée par le client, ce n'est pas forcément XCOM. Le client force le joueur XCOM.
- **Console** : elle garde les guillemets des chaînes (→ `StripQuotes`), n'applique pas toujours les valeurs par défaut des paramètres optionnels (→ valeurs vérifiées dans le code), et coupe une IP sans guillemets au premier point.
- **Affichage** : `PlayerController.ClientMessage` n'est pas affiché par XCOM ; utiliser `UR_NetSpike.Say`.
- **Fermeture de connexion** : sans délégué `NotifyConnectionClosed`, le jeu renvoie tout le monde au menu principal.
- **Rôles** : `HasServerConnection()` est vrai sur l'hôte, `HasClientConnection()` sur le client (l'inverse de ce que les noms suggèrent).
- **Itération** : on ne peut pas faire `foreach` sur le tableau renvoyé par une fonction ; le copier dans une variable locale.
- **Paramètres `out`** : on ne peut pas passer un élément de tableau dynamique en `out` ; passer par valeur ou par une variable locale.
- **Logs** : tout est écrit sur le canal `UnitedResistance` de `Launch.log`, complet seulement quand le jeu est quitté normalement.

---

## 8. À venir (impact sur la structure)

| Chantier | Changement prévu |
|---|---|
| 1c | Fin de tour et actions spéciales (piratage…) dans `UR_Actions` / `UR_ClientRuleset`. |
| 2 | Propriété des unités : quel joueur contrôle quel soldat, vérifiée dans `ExecuteOnHost`, affichée côté client. |
| 3 | Tour XCOM simultané : l'hôte ne termine le tour que quand les deux joueurs ont fini. |
| 4 | Lancement sans console : interface (lobby, rejoindre), probablement un `UIScreenListener` sur le menu et l'écran de mission. |
| Plus tard | « Ombre » de l'autre joueur (case survolée) via nos propres remote commands ; découpage de `UR_NetSpike` en classes de connexion / partage / debug. |
