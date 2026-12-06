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
+ModClassOverrides=(BaseGameClass="X2Action_PlaySoundAndFlyOver", ModClass="UnitedResistance.UR_Action_PlaySoundAndFlyOver")
+ModClassOverrides=(BaseGameClass="X2Action_ExitCover", ModClass="UnitedResistance.UR_Action_ExitCover")
+ModClassOverrides=(BaseGameClass="UIUnitFlag", ModClass="UnitedResistance.UR_UIUnitFlag")
+ModClassOverrides=(BaseGameClass="UIHackingScreen", ModClass="UnitedResistance.UR_UIHackingScreen")
+ModClassOverrides=(BaseGameClass="X2AbilityToHitCalc_StandardAim", ModClass="UnitedResistance.UR_AbilityToHitCalc_StandardAim")
+ModClassOverrides=(BaseGameClass="X2AbilityToHitCalc_StasisLance", ModClass="UnitedResistance.UR_AbilityToHitCalc_StasisLance")
+ModClassOverrides=(BaseGameClass="X2Effect_Suppression", ModClass="UnitedResistance.UR_Effect_Suppression")
+ModClassOverrides=(BaseGameClass="X2Effect_SpawnShadowbindUnit", ModClass="UnitedResistance.UR_Effect_SpawnShadowbindUnit")
+ModClassOverrides=(BaseGameClass="XComAutosaveMgr", ModClass="UnitedResistance.UR_AutosaveMgr")
+ModClassOverrides=(BaseGameClass="X2TacticalGameRuleset", ModClass="UnitedResistance.UR_HostRuleset")
```

**Piège** : l'en-tête `[Engine.Engine]` doit rester seul sur sa ligne. Un commentaire collé derrière (`[Engine.Engine]; …`) rend la section méconnaissable, et **tous** les remplacements sont ignorés sans aucun message. C'est arrivé une fois ; le test automatique le détecte (contrôleur et ruleset du mod vérifiés des deux côtés).

- `NonNativePackages` : charge notre package de script.
- `ModClassOverrides` : chaque fois que le jeu crée un `X2TacticalMPGameRuleset` (ruleset du JcJ), il crée un `UR_ClientRuleset` à la place.
  - **Pourquoi** : le client doit charger la mission avec `?game=XComGame.XComMPTacticalGame`. `XComGameInfo.SetGameType` n'accepte qu'une liste fixe de classes de jeu ; toute autre classe (par exemple une sous-classe à nous) retombe silencieusement sur `XComTacticalGame`, le jeu solo, sans replay ni synchro. On ne peut donc pas changer la classe de jeu, seulement son ruleset.
  - **Effet sur le JcJ normal** : aucun. `UR_ClientRuleset` se comporte exactement comme l'original tant qu'un client United Resistance ne l'a pas rendu « interactif ».
- Deuxième `ModClassOverrides` : le contrôleur du joueur de la classe de jeu JcJ (`XComMPTacticalController`, celle que le client utilise) devient `UR_MPTacticalController`.
  - **Pourquoi** : certaines fonctions de l'interface passent par le contrôleur, pas par le ruleset (changement d'état d'entrée, bouton Fin de tour). Voir section 4.6.
  - **Attention** : remplacer `XComTacticalController` ne suffit pas. Le jeu JcJ crée directement sa sous-classe `XComMPTacticalController`, et un remplacement ne s'applique qu'à la classe exacte créée.
  - **Effet ailleurs** : aucun. L'hôte (jeu solo) utilise `XComTacticalController`, remplacé à part par `UR_TacticalController` (section 4.11), sans effet sur cette classe-ci. Sur le client, chaque surcharge appelle l'original sauf si le ruleset est un `UR_ClientRuleset` interactif.
  - **Compatibilité** : un autre mod qui remplace aussi cette classe entrerait en conflit (un seul remplacement par classe). Le client l'affiche en console au lancement du replay s'il le détecte.
- Remplacements « fidélité au solo » (sections 4.7 et 4.8) : `IsMultiPlayerGame()` devient vrai dès qu'une connexion existe, chez l'hôte comme chez le client (section 7). Le jeu applique alors des règles et des visuels JcJ, y compris dans la partie solo de l'hôte. Chacun de ces remplacements reprend le comportement solo seulement pendant une session co-op (`UR_Session.IsCoopSessionActive()`), et appelle l'original partout ailleurs (solo sans réseau, vrai JcJ).
  - Visuel : `X2Action_CameraFollowUnit` → `UR_Action_CameraFollowUnit` (caméra qui suit un déplacement ; en JcJ seulement les alliés dissimulés), `X2Action_PlaySoundAndFlyOver` → `UR_Action_PlaySoundAndFlyOver` (message au-dessus d'une unité ; en JcJ seulement si l'unité est visible), `X2Action_ExitCover` → `UR_Action_ExitCover` (début d'un tir ; en JcJ ni dévoilement du brouillard de guerre ni cadrage d'un tireur ennemi caché).
  - Gameplay : `X2AbilityToHitCalc_StandardAim` → `UR_AbilityToHitCalc_StandardAim` (coup critique en flanc), `X2AbilityToHitCalc_StasisLance` → `UR_AbilityToHitCalc_StasisLance` (skulljack), `X2Effect_Suppression` → `UR_Effect_Suppression`, `X2Effect_SpawnShadowbindUnit` → `UR_Effect_SpawnShadowbindUnit`, `X2TacticalGameRuleset` → `UR_HostRuleset` (capacités des unités apparues en cours de mission).
  - **Limite des `ModClassOverrides`** : ils s'appliquent aux objets créés avec `Spawn` et `new` pendant le jeu, mais pas aux sous-objets déclarés dans les `defaultproperties` (exemple : `X2Ability.SimpleStandardAim`, partagé par les tirs standard). Ceux-là sont remplacés directement dans les modèles de capacités au démarrage (`X2DownloadableContentInfo_UnitedResistance.PatchStandardAimTemplates`). Le test automatique vérifie, capacité par capacité, quelle classe est réellement utilisée.
  - **Audit** : les 33 tests `IsMultiplayerGame()` du jeu ont été passés en revue. Ceux du gameplay ne concernent que l'hôte (jeu solo). Côté client, restent à l'identique du JcJ : pas de pause ni de sauvegarde (voulu), chat JcJ, minuteur de piratage JcJ (`X2Action_Hack`, à voir avec le piratage), libellé de tour du compteur de tours, défilement de caméra autorisé pendant le tour ennemi, calcul des « observateurs locaux » de l'aperçu de déplacement (marqueurs de dissimulation).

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
| `UR_ClientRuleset` | `X2TacticalMPGameRuleset` | client | une mission | Intercepte les actions de l'interface du client ; (test automatique) remplace les pièces d'apparence des DLC avant de créer les unités (`UR_DlcParts`, voir TESTING section 5) |
| `UR_MPTacticalController` | `XComMPTacticalController` | client | une mission | Débloque l'interface du client pendant le replay, envoie la fin de tour |
| `UR_Action_CameraFollowUnit` | `X2Action_CameraFollowUnit` | client (et JcJ normal, sans effet) | une action de visualisation | La caméra suit les déplacements visibles, ennemis compris, comme en solo |
| `UR_Action_PlaySoundAndFlyOver` | `X2Action_PlaySoundAndFlyOver` | client (et JcJ normal, sans effet) | une action de visualisation | Messages au-dessus des unités et caméra qui les regarde, comme en solo |
| `UR_Action_ExitCover` | `X2Action_ExitCover` | client (et JcJ normal, sans effet) | une action de visualisation | Début d'un tir : brouillard dévoilé et cadrage, comme en solo |
| `UR_Session` | `Object` (statique) | hôte + client | — | Dit si une session co-op est active, et de quel côté |
| `UR_UIHackingScreen` | `UIHackingScreen` | hôte + client | un piratage | Piratage en co-op : le joueur qui pirate choisit, l'hôte tire le résultat |
| `UR_AutosaveMgr` | `XComAutosaveMgr` | hôte + client (n'agit que chez l'hôte en session) | une carte | Sauvegarde rapide F5 chez l'hôte pendant une session (missions et Avenger) |
| `UR_Ownership` | `Object` (statique) | hôte + client | — | Chantier 2 : table de propriété des soldats, répartition, envoi |
| `UR_TacticalController` | `XComTacticalController` | hôte (tout jeu solo, n'agit qu'en session) | une mission | L'hôte ne sélectionne que ses soldats |
| `UR_UIUnitFlag` | `UIUnitFlag` | hôte + client | un drapeau d'unité | Repère « PARTENAIRE » / « JOUEUR n » sur les soldats des autres joueurs, à la couleur du joueur |
| `UR_TurnSync` | `Object` (statique) | hôte + client | — | Chantier 3 : le tour XCOM se termine quand les deux joueurs sont prêts |
| `UR_ShellListener`, `UR_HostTacticalListener`, `UR_PauseMenuListener`, `UR_TurnStatusListener` | `UIScreenListener` | hôte + client | toute la partie | Chantier 4 : session co-op au menu principal (Héberger, Rejoindre, joueurs, Quitter), partage automatique, entrée « Co-op » du menu pause, ligne de fin de tour |
| `UR_StrategyListener`, `UR_StrategyMarker`, `UR_ServerProbe` | `UIScreenListener`, `Actor` | hôte | toute la partie / une carte | Campagne : retour à l'Avenger après une mission partagée, vérification que le serveur a survécu (section 4.14) |
| `UR_HQGame` | `XComHeadquartersGame` | les deux (Avenger) | une carte | Niveau 3 : chez un client, ouvre l'Avenger de l'hôte depuis l'historique reçu, en lecture seule (section 4.16) ; identique au jeu chez l'hôte |
| `UR_StrategyClientRuleset`, `UR_StrategyClientListener` | `X2StrategyGameRuleset`, `UIScreenListener` | client (Avenger) | une carte / toute la partie | Niveau 3 : bloque toute modification de la campagne, sauf celles des soldats du joueur, envoyées à l'hôte (UR_StrategyChanges) ; ligne « consultation seulement », écrans grisés, sauf l'armurerie et la personnalisation des soldats du joueur (section 4.16) |
| `UR_HistorySender` | `Actor` | hôte | une carte | Envoi au goutte-à-goutte des historiques (complets, et partiels quand ils sont gros) : sans lui, l'historique d'une campagne est perdu en route |
| `UR_UICoopScreen`, `UR_UIWaitPlayers` | `UIScreen` | hôte + client / hôte | un écran | Écran « Co-op » (joueurs, soldats, attribution par l'hôte) ; attente des joueurs au premier partage d'une mission |
| `UR_Settings` | `Object` (config) | hôte + client | — | Dernière adresse saisie, identifiant de joueur |
| `UR_Players` | `Object` (statique) | hôte + client | — | Plusieurs joueurs : liste des joueurs et places, adressage des commandes, appel après une fermeture |
| `UR_ContentCheck` | `Object` (statique) | hôte + client | — | DLC et mods de chaque côté (`Helpers.GetInstalledDLCNames` / `GetInstalledModNames`), échangés à la connexion : une fenêtre, une fois (client : par hôte ; hôte : par joueur), un paragraphe par gravité : bloquant (raison du refus), mods différents (un mod de gameplay d'un seul côté peut désynchroniser), DLC cosmétiques différents (sans effet). Couleur de la fenêtre : rouge si bloquant, jaune si des mods diffèrent |
| `UR_PostMission`, `UR_UIAfterAction` | `Object` (statique), `UIAfterAction` | hôte + client (Avenger) | — | Niveau 3 : les écrans du retour de mission chez les clients. L'hôte envoie son étape (`UR_PostMission`, `CMD_POST_MISSION` : après-mission, butins, terminé) à chaque changement et à chaque partage (la campagne est partagée pendant l'après-mission) ; le client, qui ouvre l'Avenger comme une sauvegarde chargée (le jeu saute ces écrans), ouvre les mêmes et les ferme avec les effets visibles de l'hôte (l'escouade quitte la ligne, `PostMissionDone`). Sur le client, l'après-mission est `UR_UIAfterAction`, ouvert par `UR_PostMission` (pas un remplacement de classe : le jeu cherche ces écrans par leur classe exacte, `IsInStack` ; l'hôte garde les originaux) : « Continuer » grisé et sans effet ; les entrées de ses propres soldats (promotion) restent actives. Les butins : l'écran d'origine, avec les objets envoyés par l'hôte (`HostLootKey` : la liste de l'Avenger est vidée juste après l'ouverture), fermable par le client. Recherche des écrans par `GetFirstInstanceOf` (`GetScreen` veut la classe exacte, pas nos sous-classes) |
| `UR_AlertSync` | `Object` (statique) | hôte + client (Avenger) | — | Niveau 3, géoscape G1 : les alertes de l'hôte (`UIAlert` : mission trouvée, recherche terminée, demande de la résistance...) chez les clients. L'hôte envoie le nom et les propriétés (`DynamicPropertySet`, écrit champ par champ, tableaux imbriqués compris ; pas le rappel, qui reste chez lui) quand une alerte s'ouvre (`UR_Alert`), et prévient quand elle se ferme (`UR_AlertClose`) ; le client l'ouvre avec `CallUIAlert` (ses boutons ne font que fermer sa copie) et la ferme avec l'hôte. G2, les fenêtres de mission (`UIMission_*`) : l'hôte envoie la mission affichée (`UR_MissionWin` ; chaque choix d'une opération de guérilla), le client l'ouvre comme le jeu (`OnMissionSelected` : la bonne fenêtre pour la source de la mission ; `SelectMission` pour un autre choix), lancement grisé, fermée avec celle de l'hôte. G4 : d'autres écrans du géoscape ouverts par une fonction du jeu à paramètres simples (fin de mois, Élus, factions ; `HostScreenParams`, `UR_HostScreen`) : le client appelle la même fonction. |
| `UR_GeoscapeSync` | `Object` (statique) | hôte + client (Avenger) | — | Niveau 3, règle du 2026-12-05 : le temps est celui de l'hôte, qui agit librement sur son géoscape ; le client y va quand il veut, en lecture seule (son temps en pause, l'horloge de l'hôte, lieux et scans sourds) ; tant que l'hôte y est et pas lui, une ligne « <hôte> est sur le géoscape » (`UR_StrategyClientListener.UpdateJoinButton`). Le client dit quand il y est (`UR_OnGeoscape` : journal et tests). G3 : l'hôte envoie ses aéronefs en vol 4 fois par seconde (`UR_Movers`), le client les y fait glisser. |
| `UR_PostMission` (géoscape) | — | hôte + client (Avenger) | — | Niveau 3 : le géoscape est celui de l'hôte. Étape `STAGE_GEOSCAPE` (`HQPRES.StrategyMap2D`, `none` une fois fermé : l'écran reste caché dans la pile) : le client peut y aller tant que l'hôte y est (`UR_GeoscapeSync`) et le ferme avec l'hôte (`UIStrategyMap.CloseScreen` : `ExitStrategyMap` seul laisse l'écran) ; s'il y va alors que l'hôte n'y est pas, il est refermé. Temps du client toujours en pause (`XGGeoscape.m_fTimeScale = 0` à chaque image : sinon sa propre IA, son calendrier et son horloge tournent), horloge de l'hôte (`CMD_GEOSCAPE_TIME` : année, mois, jour, secondes ; `m_kDateTime`, `STRATEGYRULES.GameTime`, `EARTH.SetTime`). Lieux de la carte (`UIStrategyMapItem`) sans souris chez le client (`UR_StrategyClientListener.DisableMapItems`). |
| `UR_UISquadSelect` | `UISquadSelect` | client (Avenger) | une carte | Niveau 3, étape 5 : l'écran d'escouade de l'hôte chez les clients (ouvert par `UR_PostMission`, pas un remplacement de classe) (étape `STAGE_SQUAD` de `UR_PostMission`, ouvert une fois l'historique du client au niveau de celui de l'hôte). L'escouade de l'hôte n'est dans son historique qu'au lancement (copie en attente de l'écran) : l'hôte l'envoie avec son étape (`HostSquadKey`), le client l'écrit dans sa copie de l'Avenger et la remet quand un historique de l'hôte la remplace. Chez le client : pas de copie en attente (`CreatePendingStates`, `StoreGameStateChanges`, `IsUnitOnSquad` remplacées : l'écran pointait sinon sur une copie abandonnée, escouade vide), places réparties entre les joueurs (`UR_Ownership.SquadSlotOwner` : l'hôte d'abord, `places / joueurs` chacun, le reste aux premiers) ; sur ses places, le client retire et choisit parmi ses soldats (`ChangeSlot` envoie `UR_SquadSlot` à l'hôte, qui vérifie la place et le soldat puis l'applique sur son écran) ; les places des autres verrouillées et estompées ; lancement à l'hôte. Chez l'hôte (`UR_StrategyClientListener.HostApplyTo`), les places des clients verrouillées, leurs soldats grisés dans la liste de choix. Chez l'hôte : un changement d'un client appliqué pendant cet écran fait d'abord enregistrer la copie en attente de l'écran (`UR_StrategyChanges` : sinon elle remettrait l'inventaire d'avant). |
| `UR_UIPersonnel_SoldierListItem` | `UIPersonnel_SoldierListItem` (remplacement de classe) | hôte + client (Avenger, en session) | — | Le nom du soldat dans la couleur de son joueur (`UR_Ownership.OwnerSlotOf`), dans toutes les listes de soldats. Entrée de liste, pas un écran : le jeu ne la cherche pas par sa classe exacte. |
| `UR_NarrativeSync` | `Object` (statique) | hôte + client (Avenger) | — | Niveau 3 : les moments narratifs de l'hôte (cinématiques de première visite d'une salle, répliques des conseillers, vidéos ; déclenchés par les objectifs de la campagne, qui ne tournent que chez l'hôte) joués chez les clients. L'hôte regarde à chaque tick les files de son gestionnaire de narration (`UINarrativeMgr` : `PendingConversations`, `m_arrConversations`, `m_arrVOOnlyConversations`) et envoie chaque nouveau moment (`UR_Narrative` : chemin de l'objet, conversation) ; le client le charge (`DynamicLoadObject`) et l'ajoute à son gestionnaire (créé s'il manque : le jeu ne le crée qu'en partie solo), sans les rappels de l'hôte. |
| `UR_UISquadSelect_ListItem` | `UISquadSelect_ListItem` (remplacement de classe) | hôte + client (Avenger, en session) | — | Le nom du soldat de chaque place dans la couleur de son joueur (la couleur du texte du jeu remplacée). |
| `UR_SquadReady` | `Object` (statique) | hôte + client (Avenger) | — | Niveau 3 : la mission part quand tout le monde est prêt. Sur l'écran d'escouade en session, un bouton « PRÊT » (`UR_ReadyButton`) et une ligne (`UR_ReadyLine`) pour chacun, le lancement du jeu caché ; le client envoie `UR_Ready` (1/0), l'hôte renvoie l'état (`UR_ReadyState` : joueurs prêts, joueurs attendus : l'hôte et les clients sur son Avenger) ; tous prêts : `UISquadSelect.OnLaunchMission` chez l'hôte (`bSquadLaunched`, envoyé avec l'étape : les clients le suivent au géoscape). Nouvel écran d'escouade : personne n'est prêt. |
| `UR_UITransfer` | `UIScreen` | client (menu principal) | — | Écran noir « en route avec l'hôte » posé sur le menu principal pendant un transfert (`UR_NetSpike.TransferKind` : 1 vers la mission, 2 retour), mis par `UR_ShellListener.OnInit`, retiré par `UpdateTransferScreen` (reconnexion échouée, hôte sur son menu : `UR_Players.CMD_HOST_PLACE`, 4 min) ou avec le menu au chargement suivant. Touches sans effet. |
| `UR_SoldierBonds`, `UR_UISoldierBondConfirmScreen` | `Object` (statique), `UISoldierBondConfirmScreen` | hôte + client (Avenger) | — | Premier lien entre deux soldats en session : confirmé par les joueurs des deux soldats. Le client envoie sa confirmation (`UR_Bond`), l'hôte la garde (`UR_NetSpike.BondConfirms`, « soldat|soldat|joueur ») et forme le lien quand chaque joueur concerné a confirmé (comme `UISoldierBondConfirmScreen.ConfirmClicked`) ; chacun est prévenu par une fenêtre (`UR_BondNotice` : en attente, proposé, formé, refusé). Hors session et niveaux 2 et 3 (emplacement de salle) : la confirmation du jeu. |
| `UR_AbilityRules` | `Object` (statique) | hôte | — | Règle du piratage qui retrouve `UR_UIHackingScreen` |
| `UR_Visualizations` | `Object` (statique) | hôte + client | — | Copies de fonctions de visualisation du jeu, avec le comportement solo en session (mise en overwatch) |
| `UR_HostRuleset` | `X2TacticalGameRuleset` | hôte (tout jeu solo) | une mission | Capacités des unités apparues en cours de mission, comme en solo ; serveur fermé pendant la création d'une nouvelle mission |
| `UR_AbilityToHitCalc_StandardAim`, `UR_AbilityToHitCalc_StasisLance` | les classes du jeu | hôte + client | tout le jeu (modèles de capacités) | Coup critique en flanc, skulljack, comme en solo |
| `UR_Effect_Suppression`, `UR_Effect_SpawnShadowbindUnit` | les classes du jeu | hôte + client | tout le jeu (modèles de capacités) | Suppression, Ombre-liée, comme en solo |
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
| `URHost`, `URJoin`, `URLeave`, `URSend`, `URPing`, `URStatus` | Connexion et tests réseau → `UR_NetSpike`. `URJoin` passe par `StartJoin`, comme le bouton du menu (`UR_Hello`, nouvelles tentatives). |
| `URResendHistory` | **(dev)** Hôte en mission partagée : renvoie l'historique complet à tous les clients (`UR_NetSpike.ResendFullHistory`), sans demande de chargement. Étude du multi (`docs/multiplayer_plan.md`). |
| `URShare`, `URClientGame`, `URReplay` | **(dev)** Partage de mission → `UR_NetSpike` (le partage est automatique, `URShare` le force). `URHost` ouvre une session comme le bouton du menu, aussi en mission ; `URLeave` la quitte comme le bouton QUITTER. |
| `URUnits`, `URMove` | **(dev)** Déplacement par la console (spike 2c). `URUnits` affiche aussi, pour le diagnostic du contrôle : rôle, place locale, session hôte/client active, classe du contrôleur, et pour chaque soldat son propriétaire et s'il est contrôlé sur cette machine. |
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
| `PlayerIds`, `PlayerNames`, `PlayerStates`, `PlayerStateTimes` | hôte (noms et états copiés chez les clients) | Liste des joueurs, indexée par place (section 4.15). |
| `bWaitForPlayers` | hôte | Premier partage de la mission : l'écran d'attente reste tant qu'un joueur charge (`StopWaitingForPlayers`). |
| `AutoShareElapsed`, `NumLateJoins` | hôte | Temps depuis lequel un joueur attend la mission (`HostAutoShare`) ; joueurs arrivés pendant une mission déjà partagée (test automatique). |
| `bMissionEnded` | client | L'hôte a quitté la mission partagée (`UR_MissionEnd`) : retour au menu principal en restant dans la session. |
| `LastSessionMessage` | les deux | Pourquoi la session a échoué ou s'est fermée, affiché par la boîte du menu principal. |
| `LocalSlot` | les deux | Notre place : 0 chez l'hôte, donnée par l'hôte chez un client (`-1` avant). |
| `RollCallAnswers`, `RollCallDeadline` | hôte | Appel en cours après une fermeture de connexion. |
| `bHelloSent`, `HelloElapsed`, `HelloToken`, `JoinRefusal` | client | `UR_Hello` envoyé pour cette connexion, temps depuis le dernier envoi, jeton tiré à chaque connexion ; raison d'un refus de l'hôte. |
| `PlayerTokens` | hôte | Par place, le jeton de la connexion sur laquelle le joueur s'est présenté. |
| `bHostingServer` | hôte | `CreateServer` réussi, jusqu'à `Leave` : la session co-op de l'hôte. |
| `EndTurnReadySlots` | hôte (copie chez les clients) | Places des joueurs prêts à finir le tour (section 4.12). |
| `NumReshares` | hôte | Nombre de re-partages à des joueurs revenus (lu par le test automatique). |
| `bRejoinPending` | client | La connexion à l'hôte a été perdue en mission : rejoindre de nouveau depuis le menu principal. |

**Fonctions**

| Fonction | Côté | Description |
|---|---|---|
| `Host(Port)` | hôte | Ouvre une session : `CreateServer` sur le port, et écoute ; renvoie faux en cas d'échec (port pris : raison dans `LastSessionMessage`). Refuse si on est déjà dans la session d'un autre, et s'il héberge déjà (`bHostingServer`) : un deuxième `CreateServer` n'arrive pas à prendre le port et laisse deux pilotes réseau ; le jeu a planté à la fermeture de connexion suivante (« Other object in slot »). |
| `Join(Address, Port)` | client | Enlève les guillemets, applique les valeurs par défaut, `CreateClient` puis `ForceConnectionAttempt`. |
| `GetLocalSteamId()`, `AddSteamSockets(URL)`, `IsSteamId(Texte)` | les deux | **Steam (expérimental)**, la méthode du jeu (`UIMPShell_Lobby.CreateServer`, `XComCheatManager.MPCreateServer`) : un serveur créé avec l'option `steamsockets` accepte les connexions par Steam, le client se connectant à `steam.<identifiant Steam 64 bits de l'hôte>` (Steam trouve l'hôte : pas de port à ouvrir). Un tel serveur **n'accepte plus l'IP directe** (mesuré par le test automatique) : c'est l'un ou l'autre, au choix de l'hôte (`UR_Settings.bUseSteamSockets`, bouton MODE de la boîte, IP par défaut). `Join` reconnaît un identifiant Steam (17 chiffres). Pas encore essayé entre deux comptes Steam. |
| `OnHostLeftMission()`, `OnServerProbeDone()`, `RestartServer()` | hôte | Arrivée sur une carte hors mission (menu principal, Avenger) : fin de la mission partagée, puis relance du serveur s'il est mort (section 4.14). `RestartServer` : `Disconnect` puis `CreateServer` sur `HostPort`, la session gardée. |
| `LeaveSession()`, `IsInSession()` | les deux | Bouton QUITTER (et `URLeave`) : l'hôte ferme sa session, un client quitte celle de l'hôte ou arrête de se connecter. |
| `Leave()` | les deux | `Disconnect` et arrêt de l'écoute ; chez l'hôte, la liste des joueurs et la table des soldats sont vidées. Au menu principal, lève d'abord `bIgnoreNetworkMessages` du contrôleur (le drapeau du jeu prévu pour ça) : sinon le jeu prend la fermeture pour une erreur, affiche « retour à l'écran titre : le profil actif a changé » et recharge le menu. `StartJoin` le remet à faux. |
| `LogStatus()` | les deux | Rôle, connexions, état de validation. |
| `HostAutoShare(Delta)` | hôte | Toutes les 0,5 s (`UR_HostTacticalListener`), en session et en mission : s'il y a des joueurs hors de la mission (arrivés : `STATE_LOBBY`, revenus : `STATE_RETURNING`) depuis `AUTO_SHARE_DELAY = 2` s, pendant la phase d'actions du tour XCOM et quand rien ne se joue, `ShareMission`. |
| `ShareMission()` | hôte | Vérifie qu'on héberge et qu'on est en mission. Les joueurs hors de la mission (`STATE_LOBBY`, `STATE_RETURNING`) la reçoivent. Premier partage de la mission (`bOwnershipSet` faux) : tous les soldats à l'hôte (`FinalizeAtShare`), `bWaitForPlayers`. Ensuite : la répartition est gardée (seules les nouvelles unités sont attribuées), `NumReshares` (joueur revenu) ou `NumLateJoins` (joueur arrivé). Les joueurs visés passent en `STATE_LOADING`. Envoie la table, l'historique complet (`SendHistory`, à toutes les connexions), prépare `UR_HostSync` (`OnFullHistorySent`), puis `UR_LoadMission` à chaque joueur visé et la liste des joueurs. |
| `StopWaitingForPlayers()` | hôte | Fin de l'attente (plus personne ne charge, ou bouton « JOUER SANS ATTENDRE »). |
| `OnMissionEnd()`, `ReturnToMenuAfterMissionEnd()` | client | `UR_MissionEnd` : en mission, contrôles coupés et retour au menu 2 s plus tard (`UR_ClientRuleset.ReturnToMainMenu`) ; pendant le chargement, une fois la carte là (`StartClientReplay`). |
| `ResendFullHistory()` | hôte | **(dev)** `URResendHistory`. |
| `OnReceiveHistory()` | client | Délégué : historique complet reçu (le code natif a déjà remplacé notre historique). Ignoré si on est déjà en mission. |
| `TryLoadSharedMission()` | client | Attend d'avoir **et** la demande **et** l'historique (ils arrivent dans un ordre quelconque), puis `open <PlotMapName>?game=<ClientGameClass>`. |
| `StartClientReplay()` | client | Appelée par le listener jusqu'à ce qu'elle renvoie `true`. Attend que le ruleset ait fini `LoadTacticalGame` (si l'hôte a quitté la mission entre-temps : retour au menu), lance `XComMPReplayMgr.ResumeReplay()`, envoie `UR_ClientReady`, puis rend le ruleset interactif (`UR_ClientRuleset.SetInteractive(true)`). Affiche une erreur en console si le replay JcJ ou notre ruleset manque. |
| `SetClientGameClass()` | client | **(dev)** Change `ClientGameClass`. |
| `OnReceivePartialHistory()` | client | Délégué : écrit la taille de l'historique dans le log (le ruleset JcJ fait le reste). |
| `OnConnectionClosed()` | les deux | Délégué. Hôte : appel des joueurs (`UR_Players.StartRollCall`). Client en mission partagée : contrôles coupés, `bRejoinPending`, retour au menu principal 3 s plus tard (`UR_ClientRuleset.ReturnToMainMenu`). Sa simple présence empêche le jeu de renvoyer au menu principal. |
| `OnBackToMainMenu()` | client | Appelée par `UR_ShellListener` à chaque menu principal. Au retour d'une mission partagée : oublie la mission et sa table des soldats. Si l'hôte l'a terminée (`bMissionEnded`, connexion toujours là) : reste dans la session et envoie `UR_InMenu`. Sinon ferme la connexion, et si `bRejoinPending`, relance `StartJoin` avec la même adresse. |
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
| `static GetLocalPlayerName()` | — | Nom du joueur local (envoyé dans `UR_Hello`). |

### 4.3 `UR_HostSync`

Acteur invisible (`bHidden`, `bAlwaysTick` pour continuer pendant les menus), créé par `ShareMission` dans la carte de l'hôte. Il disparaît avec la carte. Il diffuse à toutes les connexions (le jeu n'envoie pas à une seule) ; le code natif suit pour chaque connexion où elle en est.

| Élément | Description |
|---|---|
| `SETTLE_DELAY = 0.25` | L'historique doit rester stable 0,25 s avant un envoi (regroupe une chaîne de frames). |
| `ACK_TIMEOUT = 10` | Au-delà, on n'attend plus les accusés de réception. |
| `bAwaitingAck`, `AcksExpected`, `LastSentNumStates`, `LastSeenNumStates`, `SettleTime`, `AckWaitTime`, `NumSends` | État du contrôle de flux. Un accusé par client synchronisé (ils ne disent pas de qui ils viennent : on les compte). |
| `OnFullHistorySent()` | Mémorise la taille envoyée. |
| `OnClientReady(Place)` | Reçu `UR_ClientReady` : le joueur passe en `STATE_SYNCED`, liste des joueurs et table des soldats renvoyées, drapeaux redessinés. |
| `OnClientLost(Place)` | Le joueur est parti (appel) : la mission continue ; plus d'accusé attendu s'il ne reste personne. |
| `OnHistoryAcknowledged()` | Reçu `HistoryReceived` : un accusé de moins ; à zéro, on peut renvoyer. |
| `Tick()` | `UR_Players.UpdatePresence` (fin de l'appel, délais de chargement), puis envoie `SendPartialHistory` si : au moins un client synchronisé, **aucun client en train de charger** (sinon les frames sont retenues : sa carte est construite à partir de l'historique complet reçu, et les frames envoyées ensuite sont visualisées une fois son replay lancé ; les autres les voient avec ce retard), aucun accusé en attente, historique plus grand qu'au dernier envoi, stable depuis `SETTLE_DELAY`, et ruleset pas en train de construire un état. |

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
| `PerformEndTurn(Type)` | Bouton Fin de tour du joueur : son de validation et `UR_Actions.RequestEndTurn` (le client est alors prêt, voir section 4.12). Le chemin du JcJ (fenêtre de confirmation, puis vérification native « est-ce mon tour ? » dans `XGPlayer.EndTurn`) n'aboutit pas sur le client. Les fins de tour automatiques (minuteur) passent par l'original. |
| `NotifyDisconnect(Commande)` | L'original bloque la commande `disconnect` (pour la fin de partie JcJ). Sur un client co-op (`bIsSharedMissionClient`), on la laisse passer : c'est le retour au menu principal (section 4.14). |
| `Visualizer_SelectUnit(Unité)` | Si la sélection change pendant qu'une capacité est en train d'être visée (par exemple quand une action de l'hôte déplace le focus du client), annule d'abord le ciblage (`UITacticalHUD.CancelTargetingAction`). |

### 4.7 Actions de visualisation : `UR_Action_*`

Chacune remplace une action de visualisation du jeu (voir section 3). Pendant une session co-op, chez l'hôte comme chez le client (`UR_Session.IsCoopSessionActive()`), elle reprend le comportement solo ; ailleurs, elle appelle l'original.

| Classe → fonction | Description |
|---|---|
| `UR_Action_CameraFollowUnit` → `state Executing` → `ShouldCameraFrameAction()` | Comportement solo (`!bNewUnitSelected`) : la caméra suit aussi les ennemis. Original JcJ : seulement les alliés dissimulés. Le jeu n'ajoute cette caméra qu'aux déplacements visibles du joueur local (`X2VisualizerHelpers`), comme en solo. Incrémente aussi `UR_AutoTest.EnemyCameraFollows` (test automatique). |
| `UR_Action_PlaySoundAndFlyOver` → `ShouldPlayFlyover()` | Comportement solo : toujours pour nos unités, jamais pour un ennemi dissimulé, sinon oui. Original JcJ : seulement si le pion de l'unité est visible. Cette action porte souvent une caméra `X2Camera_LookAtActorTimed` qui va regarder l'unité (exemple : cocons de Chryssalide hors de vue pendant le tour ennemi). |
| `UR_Action_ExitCover` → `state Executing` → `ShouldRevealFOW()`, `ShouldFrameCamera()` | Comportement solo : dévoile le brouillard de guerre autour du tireur (sauf `bSkipFOWReveal`) et cadre le tir (sauf `bDoNotAddFramingCamera`). Original JcJ : jamais de dévoilement, cadrage d'un ennemi seulement s'il est visible. |

### 4.8 Règles de jeu : `UR_Session`, `UR_HostRuleset`, `UR_AbilityToHitCalc_*`, `UR_Effect_*`

| Classe → fonction | Description |
|---|---|
| `UR_Session` (statique) → `IsCoopHostActive()` | Hôte : ruleset solo (pas un `X2TacticalMPGameRuleset`) et serveur réseau créé (`HasServerConnection`). |
| `UR_Session` → `IsCoopClientActive()` | Client : `UR_ClientRuleset` interactif. |
| `UR_Session` → `IsCoopSessionActive()` | L'un ou l'autre : utilisée par tous les remplacements « fidélité au solo ». |
| `UR_HostRuleset` → `static InitializeUnitAbilities()` | Remplace le ruleset solo (`X2TacticalGameRuleset`, celui de l'hôte). En session, initialise les capacités d'une unité apparue en cours de mission sans le filtre « non disponible en JcJ » (évacuation, fouille, porter un soldat, capacités des Élus, des Tirailleurs, des SPARK…). Le jeu l'appelle par l'instance du ruleset (`` `TACTICALRULES.InitializeUnitAbilities``), donc la version statique de la sous-classe est utilisée. |
| `UR_HostRuleset` → état `CreateTacticalGame` (`BeginState`) | Création d'une **nouvelle** mission (pas le chargement d'une sauvegarde, état `LoadTacticalGame`) : ferme d'abord le serveur de l'hôte (`UR_NetSpike.SuspendServer`). Avec une connexion, `IsSinglePlayerGame()` est faux et cette création saute les étapes du solo : aliens (`StartStateSpawnAliens`), objectifs (`XComParcelManager.GenerateMapUpdatePhase4`), intro de mission (`AddDropshipStreamingCinematicMaps`, `XComGameStateContext_TacticalGameRule`), intérieur du Skyranger (`ShowDropshipInterior`). Mesuré : la première mission d'une nouvelle campagne restait bloquée sur l'écran de chargement (elle attend son intro), et une mission lancée depuis l'Avenger n'avait aucun alien. `UR_HostTacticalListener` rouvre le serveur (`ResumeServer`, même port, session gardée) quand le ruleset quitte `CreateTacticalGame`, après l'intro ; les joueurs reviennent seuls (reconnexion, section 4.13) et reçoivent la mission. |
| `UR_AbilityToHitCalc_StandardAim` → `GetHitChance()`, `AddModifier()` | En session, `GetHitChance` mémorise le tireur, et `AddModifier` remplace la valeur du seul modificateur « bonus de flanc » (coup critique) par la stat `eStat_FlankingCritChance` du tireur, au lieu de `MP_FLANKING_CRIT_BONUS` (30). |
| `UR_AbilityToHitCalc_StandardAim` → `static CopyFrom()` | Copie des 13 champs d'instance d'un `X2AbilityToHitCalc_StandardAim`, pour `PatchStandardAimTemplates`. |
| `UR_AbilityToHitCalc_StasisLance` → `GetHitChance()` | En session, version solo : la chance de base (`BASE_CHANCE`) est ajoutée. En JcJ elle ne l'est pas et la chance vaut 0 : le skulljack échoue toujours, sauf sur les cibles forcées à 100. |
| `UR_Effect_Suppression` → `GetToHitModifiers()` | En session, version solo : −50 si le suppresseur est XCOM (`SoldierTargetAimPenalty`), −35 sinon, au lieu de −35 toujours. |
| `UR_Effect_SpawnShadowbindUnit` → `OnSpawnComplete()` | En session, l'ombre créée par l'Ombre-liée garde ses points d'action, que la version JcJ retire au tour de son apparition. |
| `X2DownloadableContentInfo_UnitedResistance` → `static PatchStandardAimTemplates()` | Au démarrage (`OnPostTemplatesCreated`) : chaque modèle de capacité dont le calcul de tir est exactement un `X2AbilityToHitCalc_StandardAim` reçoit une copie `UR_AbilityToHitCalc_StandardAim` (une par objet d'origine, pour garder le partage). Mesuré : 13 modèles, 4 objets. |

| `UR_Visualizations` → `static OverwatchAbility_BuildVisualization()` | Copie de la visualisation de la mise en overwatch (`X2Ability_DefaultAbilitySet`) : la caméra cadre l'unité même si elle n'est pas visible du joueur local, comme en solo (en JcJ : seulement si elle est visible ; concerne surtout un ennemi caché qui se met en overwatch). Hors session, identique à l'original. |
| `X2DownloadableContentInfo_UnitedResistance` → `static PatchVisualizationTemplates()` | Au démarrage : met cette copie dans les modèles qui utilisaient l'original, repérés par la liste `OverwatchVisualizationTemplates` (`Overwatch`, `PistolOverwatch`, `SniperRifleOverwatch`, `LongWatch`, `DarkEventAbility_Overwatch`) et par comparaison de délégué. Mesuré : 5 modèles. |

| `UR_AutosaveMgr` → `DoQuicksave()` | Remplace `XComAutosaveMgr` (`ModClassOverrides`). Chez l'hôte en session, version solo de la sauvegarde rapide F5 (sans le test JcJ). Le client ne sauvegarde jamais (sa partie est une copie de celle de l'hôte) ; le chargement rapide F9 reste bloqué en session des deux côtés (il désynchroniserait le client). |

| `UR_Visualizations` → `static BlazingPinionsStage1_BuildVisualizationSync()`, `PsiBombStage1_BuildAffectedVisualization()`, `DimensionalRift1_BuildAffectedVisualization()`, `Cocoon_BuildVisualizationSyncDelegate()` (+ `AddDelayedAreaWarning()`) | Copies des visualisations de **synchronisation** (reconstruites au chargement d'une partie, donc quand le client rejoint une mission) de l'Archonte en vol, des zones retardées du Cyberus et de l'Avatar, et du cocon de Chryssalide. En JcJ l'original ne fait rien. Test : `UR_Session.IsCoopSessionOrLoading()`, vrai aussi pendant que le client charge la mission partagée (son ruleset n'est pas encore interactif). Mises par `PatchVisualizationTemplates` dans `BlazingPinionsStage1` (pas `BlazingPinionsStage1MP`, la version du vrai JcJ), `PsiBombStage1`, `PsiDimensionalRiftStage1`, `CocoonGestationTimeStage1`. Non vérifié à l'image (il faut ces ennemis dans une sauvegarde). |
| `UR_Session` → `IsCoopSessionOrLoading()` | `IsCoopSessionActive()`, ou client qui charge la mission partagée (`UR_NetSpike.bIsSharedMissionClient` et ruleset `UR_ClientRuleset`). Réservée aux visualisations de synchronisation : le contrôleur, lui, ne doit pas forcer les contrôles pendant le chargement. |

| `UR_Visualizations` → `static WrapFramingTemplates()`, `CoopFraming_BuildVisualization()`, `ShouldFrameAbilitySolo()`, `AddSoloSourceLookAt()` ; `UR_VisualizationHolder` | Cadrage des capacités dont la source n'est pas vue par le client (section 7, `ShouldFrameAbility`). Au démarrage, la fonction de visualisation de chaque capacité qui peut être cadrée (`FrameAbilityCameraType` autre que `eCameraFraming_Never` ; mesuré : 386 modèles, overwatch compris, après leur remplacement) est enveloppée : l'original est gardé dans un `UR_VisualizationHolder` (listes `FramingTemplateNames` / `FramingHolders` de `UR_NetSpike`, qui vit toute la partie ; les variables `default.` sont en lecture seule dans une fonction statique). L'enveloppe appelle l'original, puis, chez le client en session, ajoute juste après le début de l'arbre le `X2Action_CameraLookAt` que le jeu solo aurait ajouté (`InsertSourceUnitLookAtAction`, privée) quand la règle JcJ l'a retiré : source contrôlée par l'IA, `ShouldFrameAbility()` faux mais `ShouldFrameAbilitySolo()` vrai (la même sans le bloc JcJ), source visible ou capacité `bFrameEvenWhenUnitIsHidden`. Chaque ajout est écrit dans le log (`CoopFraming: camera on …`) et compté (`NumFramingLookAts`). Mesuré dans le test : 4 caméras sur une Chryssalide cachée qui s'enterre, comme chez l'hôte. |

### 4.9 `UR_Actions`

Classe purement statique : format réseau des actions du joueur, côté client et côté hôte.

| Fonction | Côté | Description |
|---|---|---|
| `HandleClientContext(Context, Via)` | client | Un contexte de capacité (`XComGameStateContext_Ability`, ce qui inclut les déplacements) est encodé et envoyé en `UR_Action`. Une règle « passer le tour » (`XComGameStateContext_TacticalGameRule`, `eGameRule_SkipTurn`) passe par `RequestEndTurn` (secours : normalement `UR_MPTacticalController` intercepte le bouton avant). Les autres contextes sont journalisés `NOT SENT`. Respecte `bForwardActions`. |
| `RequestEndTurn(Via)` | client | Envoie `UR_EndTurn` à l'hôte. Respecte `bForwardActions`. |
| `EndTurnOnHost()` | hôte | Vérifie que c'est le tour XCOM (`TurnPhase_UnitActions`, joueur actif XCOM), libère la sélection de l'hôte, puis soumet la même règle `eGameRule_SkipTurn` que le bouton de l'hôte. Pour l'instant, la fin de tour d'un joueur termine le tour pour tous (tour simultané : chantier 3). |
| `OnActionResult(Message)` | client | Affiche la réponse de l'hôte dans la console ; son d'erreur si elle ne commence pas par `OK`. |
| `Encode(Context, Params)` | client | Voir le format en section 5. |
| `Describe(Context)` | client | Résumé lisible pour le log. |
| `ExecuteOnHost(Params)` | hôte | Décode, puis vérifie : la capacité existe, appartient à l'unité source, unité XCOM vivante ; l'action est dans le cache des règles (`GetGameRulesCache_Unit`) avec `AA_Success` ; la cible principale est parmi les `AvailableTargets` de l'hôte (index 0 pour une capacité visant une position, -1 sans cible). Capacité visant une position (grenade, cône, ligne) : vérifie la portée (`CheckTargetLocationsOnHost`) puis **calcule lui-même** les unités touchées (`XComGameState_Ability.GatherAdditionalAbilityTargetsForLocation`, comme l'IA du jeu) ; les multi-cibles envoyées par le client ne sont que journalisées pour comparaison. Capacité visant une unité : les cibles secondaires sont celles du cache des règles de l'hôte. Appelle `ActivateAbility(...)` : **l'hôte construit son propre contexte**, avec sa propre graine aléatoire. Renvoie `OK: ...`, `refused: ...` ou `failed: ...`. |
| `AddInt`, `GetInt`, `AddTiles`, `GetTiles` | — | Encodage via `AddCommandParam_Int` / `GetCommandParam_Int`. |

| `CheckTargetLocationsOnHost(Capacité, Unité, Positions)` | hôte | Pour une capacité ciblée au curseur (`X2AbilityTarget_Cursor`) avec une portée : chaque position doit être à moins de `GetCursorRangeMeters` (+ `RANGE_TOLERANCE_UNITS` = 1,5 case) de l'unité. Renvoie la raison du refus, ou une chaîne vide. |
| `SendRawLocationAction(Capacité, Source, Position)` | client | **(dev)** Envoie un `UR_Action` construit à la main (test automatique : l'hôte doit refuser une grenade hors de portée). |

| `IsHackAbility(Nom)`, `IsSecondStepAbility(Nom)` | les deux | Capacités en deux temps (piratage, skulljack…) : la première a un `FinalizeAbilityName` ; la seconde est le `FinalizeAbilityName` ou le `CancelAbilityName` d'un modèle. Le client n'envoie jamais une seconde étape en `UR_Action` (l'hôte la refuse aussi) : c'est l'écran de piratage qui envoie le choix. Quand le client envoie une première étape, il retient l'unité (`UR_NetSpike.PendingClientHackUnitID`) ; quand l'hôte l'exécute, il la retient aussi (`PendingRemoteHackUnitID`). |
| `SendHackChoice(Unité, Option)`, `SendHackCancel(Unité)` | client | Envoient `UR_HackChoice` / `UR_HackCancel` (voir `UR_UIHackingScreen`). |

Limites connues : seul le premier chemin de déplacement est transmis ; la vérification de position ne couvre que la portée (pas la visibilité exigée par certains lance-grenades, `bRestrictToSquadsightRange`).

### 4.10 `UR_UIHackingScreen` (piratage)

Remplace `UIHackingScreen` (`ModClassOverrides`). Un piratage se joue en deux temps : la capacité « pirater » est exécutée, sa visualisation (`X2Action_Hack`) ouvre cet écran et **attend** ; le joueur choisit une récompense, l'écran soumet `FinalizeHack`, dont la règle **lit le choix directement sur l'écran ouvert** (`X2HackRewardTemplateManager.AcquireHackRewards` via `` `SCREENSTACK.GetScreen(class'UIHackingScreen')``) puis tire le résultat. Chez un client en replay, l'écran d'origine lance le piratage tout seul après l'intro (`StartScaryComputerLoopAkEvent`) : notre ruleset aurait alors envoyé un `FinalizeHack` à l'hôte. En session co-op, l'écran s'ouvre sur les deux machines ; son mode est fixé à l'ouverture :

| Mode | Où, quand | Comportement |
|---|---|---|
| `eURHack_Normal` | hors session, ou l'hôte qui pirate avec son propre soldat | Inchangé. |
| `eURHack_ClientOwn` | client, piratage lancé par ce client (`PendingClientHackUnitID`) | Le joueur choisit et peut annuler. `InitiateHack` envoie `UR_HackChoice` au lieu de soumettre ; `OnCancel` envoie `UR_HackCancel` et ferme. L'écran attend (`PollHostResult`) la frame `FinalizeHack` de l'hôte pour cette unité et affiche **son** tirage (`ShowHostResult`, même affichage que la fin de `InitiateHack`). Le joueur ferme l'écran, comme en solo. À la fermeture (`HackEnded`, aussi après une annulation), `PendingClientHackUnitID` est remis à 0. |
| `eURHack_ClientSpectator` | client, piratage lancé par l'hôte | Boutons Pirater et Annuler cachés (`OnInit`, `CanCancel`). Aucune entrée, aucun lancement automatique. Affiche le résultat de l'hôte dès que sa frame arrive, puis se ferme (2,5 s). Si l'hôte annule (`CancelHack`), se ferme. |
| `eURHack_HostRemote` | hôte, piratage lancé par le client (`PendingRemoteHackUnitID`) | Boutons Pirater et Annuler cachés (`OnInit`, `CanCancel`), clavier et souris de l'hôte ignorés. À l'arrivée de `UR_HackChoice` (`HostApplyClientChoice`, ou après l'ouverture si le choix est arrivé avant : `PendingRemoteHackOption`), applique l'option et lance le `InitiateHack` d'origine : la règle lit donc le choix du client sur cet écran. Se ferme seul (2 s). `UR_HackCancel` lance l'annulation d'origine. |

**Attention, `GetScreen`** : `ScreenStack.GetScreen(Classe)` ne trouve que la classe **exacte**. La règle du jeu `X2Ability_DefaultAbilitySet.FinalizeHackAbility_BuildGameState` y cherche `UIHackingScreen` : avec `UR_UIHackingScreen` elle ne trouverait rien, et le piratage réussirait toujours avec la plus petite récompense. `UR_AbilityRules.FinalizeHackAbility_BuildGameState` est une copie qui utilise `GetFirstInstanceOf` ; `PatchAbilityRules` la met au démarrage dans les 8 modèles concernés (`FinalizeHack`, les 3 piratages du mode Défi, `FinalizeSKULLJACK`, `FinalizeSKULLMINE`, `FinalizeIntrusion`, `FinalizeHaywire`).

**Non testé en jeu** pour l'instant (il faut une sauvegarde avec une cible à pirater à portée).

---

### 4.11 `UR_Ownership`, `UR_TacticalController` (chantier 2 : propriété des unités)

Quel joueur contrôle quel soldat XCOM. La table vit dans `UR_NetSpike` (`OwnedUnitIDs`, `OwnedUnitOwners` : tableaux parallèles, propriétaire = place du joueur, section 4.15), survit aux changements de carte, et utilise les ObjectID des unités, identiques des deux côtés. Au premier partage d'une mission, tous les soldats sont à l'hôte ; la table est envoyée (`UR_Ownership`) avant `UR_LoadMission`, puis à chaque changement, et de nouveau à chaque joueur qui finit de charger (`UR_HostSync.OnClientReady` : une commande qui arrive pendant le chargement d'une carte est perdue). Une unité absente de la table appartient à l'hôte.

| Élément | Description |
|---|---|
| Répartition par l'hôte | Avec l'écran « Co-op » du menu pause (`UR_UICoopScreen`, section 4.13), pendant la mission. `CycleOwner(Unité)` donne le soldat au joueur suivant parmi `GetAssignableSlots` (l'hôte, puis les clients au salon, en chargement, synchronisés ou qui reviennent ; pas les absents) ; `GiveTo(Unité, Place)` écrit la table et, une fois la mission lancée (`UR_NetSpike.bOwnershipSet`), l'envoie aux joueurs, redessine les drapeaux et change la sélection de l'hôte si besoin. |
| `GetPlannedOwner`, `SetPlannedOwner`, `CyclePlannedOwner`, `GetSquadUnits`, `SendPlan` / `ReceivePlan` | Répartition prévue (campagne, écran d'escouade) : joueur prévu de chaque soldat (l'hôte par défaut, ou si ce joueur est parti), escouade de la prochaine mission (`XComGameState_HeadquartersXCom.Squad`), envoi aux clients des noms prévus pour chacun (commande `UR_Plan`, hors mission seulement). `GiveTo` met aussi la répartition prévue à jour. **Enregistrée dans la campagne** (niveau 3, étape 3), sur les soldats eux-mêmes : identifiant du joueur (`UR_Settings.CoopPlayerId`, 16 chiffres hexadécimaux) en 4 valeurs d'unité du jeu de base `UR_CoopPlayer0` à `3` (16 bits chacune, `eCleanup_Never` ; aucune pour l'hôte), lu par `GetStoredPlayerId` et converti en place de la session (`PlayerIdToSlot`) : un joueur retrouve ses soldats d'une session à l'autre, même à une autre place. Pas d'objet d'état du mod, pour qu'une sauvegarde reste lisible par le jeu sans le mod. Écrite par l'hôte en stratégie (`StorePlannedPlayers`, un `ChangeContainer` ; les clients sur l'Avenger la reçoivent avec l'historique partiel suivant). En mission, gardée à part (`UR_NetSpike.PendingPlanUnitIDs` / `PendingPlanPlayerIds`, avec la campagne `PendingPlanCampaign`, `XComGameState_CampaignSettings.StartTime`), puis écrite au retour à l'Avenger (`FlushPendingPlans`, par `X2DownloadableContentInfo.OnPostMission`) : les objets de la stratégie reviennent de la mission avec leurs changements (`XComGameStateContext_StrategyGameRule.CreateStrategyGameStartFromTactical`). |
| `UR_Ownership.FinalizeAtShare()` | Hôte, au premier partage d'une mission : **chaque** soldat XCOM figure dans la table, à son joueur prévu (`GetPlannedOwner`), sinon à l'hôte (sinon `AssignNewUnits` prendrait les soldats de l'hôte pour des nouvelles unités) ; les entrées d'une mission précédente sont oubliées. Puis `bOwnershipSet`. La table est vidée à chaque nouvelle session (`UR_Players.ResetRoster`) et à la fin de chaque mission partagée (`UR_Players.EndSharedMission`). |
| `UR_Ownership.ComputeAutomaticSplit()` | (test automatique) La répartition que le test fait en cliquant dans l'écran Co-op : un soldat chacun son tour, le premier au premier client (la grenadière de la sauvegarde de test), et les soldats qui peuvent pirater tout de suite au premier client. |
| `SetOwner`, `GetOwner`, `GetLocalOwner`, `IsLocallyControlled(Unité)`, `IsHeldForAbsentPlayer(Unité)` | Lecture / écriture de la table ; joueur local (`UR_NetSpike.LocalSlot`) ; vrai hors session. L'hôte contrôle aussi les soldats des joueurs absents (`IsHeldForAbsentPlayer` : leur joueur n'est ni synchronisé ni en train de charger). |
| `SendTable()` / `ReceiveTable()` | Commande `UR_Ownership` : nombre, puis paires (ObjectID, propriétaire). Le client remplace sa table. |
| `LogTable(Pourquoi)` | Écrit la table (log et console). `URUnits` affiche aussi le propriétaire. |
| Application chez l'hôte | `UR_Actions.ExecuteOnHost` refuse une action du client sur une unité qui n'est pas au client (`refused: … is controlled by the host`). |
| `UR_TacticalController` | Remplace `XComTacticalController` (contrôleur du jeu solo, celui de l'hôte). En session, `Visualizer_SelectUnit` refuse les soldats XCOM du client : clic, Tab et sélection automatique passent tous par là, et le passage au soldat suivant essaie simplement le suivant. Diagnostic : quand l'hôte sélectionne quand même un soldat d'un autre joueur (joueur absent, ou anomalie), une ligne `TacticalController: the host selects ...` est écrite dans le log. `SelectOwnUnitIfNeeded()` : après la répartition, si l'hôte avait un soldat du client sélectionné, passe au suivant. |
| Application chez le client | `UR_MPTacticalController.Visualizer_SelectUnit` refuse les soldats XCOM de l'hôte ; `UR_ClientRuleset.EnsureSelectedUnit` ne garde et ne choisit que des soldats du client (si le replay sélectionne un soldat de l'hôte, il en choisit un à lui). |

| `UR_Ownership.AssignNewUnits()`, `FindObtainingOwner(Unité)` | Hôte, dans `UR_HostSync.Tick` juste avant chaque envoi de frames : une unité XCOM absente de la table (contrôle mental, VIP escorté, soldat apparu…) va au propriétaire du soldat XCOM dont la dernière capacité la visait (cible principale ou multi-cible, 200 dernières frames), sinon à l'hôte. La table modifiée est renvoyée **avant** les frames qui montrent l'unité. Non testé en jeu (aucun cas dans la sauvegarde de test). |
| `UR_UIUnitFlag` | Remplace `UIUnitFlag`. En session (ou pendant le chargement du client), `SetNames` ajoute au surnom des soldats de l'autre joueur le repère localisé `m_strPartnerTag` (« PARTENAIRE » / « PARTNER », `Localization/UnitedResistance.fra` / `.int`), écrit à la couleur du propriétaire (`UR_Players.ColorForSlot`, balise HTML `<font>` : hôte bleu foncé, joueur 2 jaune, joueur 3 vert, joueur 4 violet). `RefreshAll()` réécrit les noms de tous les drapeaux quand la table change (hôte : après la répartition et après une nouvelle unité ; client : à la réception de la table). |

À venir : en campagne, la répartition dans l'écran d'escouade avant la mission (synchronisé avec les clients).

### 4.12 `UR_TurnSync` (chantier 3 : tour XCOM simultané)

Tous les joueurs jouent le tour XCOM en même temps ; le tour ne se termine que quand **tous** (l'hôte et les clients synchronisés ; un joueur qui charge ou absent ne compte pas) ont appuyé sur Fin de tour. Quand plus aucun soldat XCOM ne peut agir, le jeu termine le tour tout seul, comme en solo (inchangé). Un joueur prêt ne peut pas annuler : quand il appuie avant les autres, l'hôte retire les points d'action des soldats qu'il contrôle (`ConsumeActionPoints`), il ne peut donc plus jouer ce tour.

| Élément | Description |
|---|---|
| `UR_NetSpike.EndTurnReadySlots`, `ReadyTurnIndex` | Hôte : places des joueurs prêts, et pour quel tour (index du dernier début de tour XCOM dans l'historique). Copie chez les clients. |
| `OnHostEndTurn()` | Hôte, appelée par `UR_TacticalController.PerformEndTurn` (bouton de l'hôte, en session, pendant le tour XCOM). Marque l'hôte prêt ; si tout le monde l'est, le tour se termine normalement, sinon l'hôte est prévenu et `UR_TurnStatus` part aux clients. |
| `OnClientEndTurn(Place)` | Hôte, à la réception de `UR_EndTurn`. Marque le joueur prêt ; si tout le monde l'est, termine le tour (`UR_Actions.EndTurnOnHost`), sinon répond `OK: ready, waiting for the host to end its turn` (l'hôte n'est pas prêt) ou `… waiting for the other players …`. |
| `OnPlayerLeft()` | Hôte, quand un joueur part : si tous ceux qui restent sont prêts, le tour se termine. |
| `ConsumeActionPoints(Place)` | Hôte : le joueur est prêt avant les autres. Ses soldats (pour l'hôte : les siens et ceux des joueurs absents) perdent leurs points d'action par un état de jeu (`XComGameStateContext_ChangeContainer`), envoyé aux clients comme les autres frames. Les points de réserve (overwatch posé) restent. Quand les derniers soldats n'ont plus rien, le jeu termine le tour tout seul, comme en solo. |
| `HostPoll()` | Hôte, appelée par `UR_TurnStatusListener` : si le tour s'est terminé sans le bouton (plus aucun soldat ne pouvait agir), oublie les prêts et prévient les clients. |
| `AllReady()`, `IsReady(Place)`, `SetReady(Place)`, `SendStatus()` | Tests et envoi de la liste des prêts. |
| `OnStatusReceived()` | Client : liste des prêts, message en console. La liste vide (renvoyée à chaque fin de tour) efface l'affichage. |
| `ResetIfNewTurn()`, `Reset()` | Les drapeaux appartiennent à un tour : ils sont oubliés quand un nouveau tour XCOM commence, et remis à zéro quand le tour se termine. |
| `CheckXComTurn()` | `""` pendant la phase d'actions du tour XCOM, sinon le refus. |
| `FindTurnBegin(Après, bXCom)` | Index du dernier début de tour (XCOM ou non) dans l'historique (aussi utilisée par le test automatique). |

À l'écran : `UR_TurnStatusListener` (section 4.13) affiche en haut du HUD « Prêts à finir le tour : joueur 2 » tant qu'on joue, puis « Tour terminé : en attente de l'hôte, joueur 3 » une fois prêt, chaque nom à la couleur du joueur.

### 4.13 Menus (chantier 4 : lancer sans la console)

La session co-op n'est pas liée à une mission : on la rejoint au menu principal, puis l'hôte lance une escarmouche ou charge une sauvegarde de façon normale, et chaque mission qu'il joue est partagée toute seule avec les joueurs de la session. Un joueur peut aussi rejoindre pendant une mission : il la reçoit dès qu'il est connecté.

| Classe | Écran | Rôle |
|---|---|---|
| `UR_ShellListener` | menu principal (`UIShell` et sous-classes) | Boîte `UR_CoopBox` en haut à droite. Titre « United Resistance <version> » (`MOD_VERSION` du DLCInfo). Hors session : boutons HÉBERGER (`UR_NetSpike.Host`) et REJOINDRE (boîte d'adresse `UIInputDialog`, `IP`, `IP:port` ou identifiant Steam, dernière adresse retenue ; pré-remplie avec un identifiant Steam trouvé dans le presse-papiers ; puis `StartJoin`), bouton MODE (IP directe / Steam, seulement si Steam tourne) ; en session chez l'hôte en mode Steam, son identifiant Steam et COPIER L'ID STEAM (`CopyToClipboard`) ; et la raison de la fin de la dernière session (refus, échec, hôte parti, quittée). En session : « Session hébergée (port 7777) » ou « Connecté à … (joueur n) » (ou connexion, chargement), les joueurs un par ligne dans leur couleur (`UR_Players.RosterLines`, « (vous) », « (chargement) », « (absent) »), chez un client « Vos soldats : » et les soldats prévus pour lui (`UR_Plan`), un par ligne, bouton QUITTER (`LeaveSession`). Une ligne par texte, position calculée en comptant les lignes (`LINE_HEIGHT`), place réservée pour les messages hors session. Chez un client en session, les boutons de jeu du menu (nouvelle partie, charger, JcJ, défi, escarmouche…) sont grisés (`UpdateMenuButtons`, `SetDisabled` avec une raison) : une partie lancée par un client le faisait planter ; seuls ceux qu'elle a grisés sont rendus. En session, lève `bIgnoreNetworkMessages` du contrôleur : une connexion fermée (l'hôte part) ne renvoie pas à l'écran titre. Mise à jour toutes les 0,5 s, reconstruite seulement quand ce qu'elle montre change. Au retour d'une mission : `UR_NetSpike.OnBackToMainMenu` (client), `UR_Players.EndSharedMission` (hôte). `GetShownRoster`, `GetShownStatus`, `FindBoxButton` servent au test automatique. |
| `UR_NetSpike.StartJoin()`, `PollJoin()`, `IsJoiningOrConnected()`, `StartReconnect()` | — | La connexion elle-même : nouvelle tentative toutes les 10 s, abandon après 60 s. Un client accueilli qui perd la connexion au menu principal (l'hôte crée une mission, serveur fermé ; ou une longue cinématique : mesuré, le jeu de l'hôte ne fait pas tourner le réseau pendant l'intro de la campagne et la connexion expire au bout de 60 s) rejoint de lui-même la même session (`StartReconnect`, état « reconnecting », « Reconnexion à l'hôte… », abandon après `RECONNECT_TIMEOUT` = 600 s), sauf si l'hôte a annoncé la fin de la session (`UR_Closed`, envoyé par QUITTER). L'hôte l'accepte à sa place (`STATE_ENDING`, voir `UR_Players.SuspendPlayers`). Dans `UR_NetSpike` (aucune référence d'écran), l'écouteur ne fait qu'afficher. |
| `UR_Settings` | — | Config utilisateur `XComUnitedResistanceUser.ini` (`SaveConfig` ; **pas** de fichier par défaut dans le mod : avec un, dès que celui du mod était plus récent, le jeu ne lisait plus les valeurs du joueur et tirait un nouvel identifiant à chaque lancement) : `LastJoinAddress`, `CoopPlayerId` (identifiant de joueur tiré au hasard la première fois, `GetPlayerId` ; `NewPlayerId` en tire un autre), `bUseSteamSockets` (mode de l'hôte, `SetUseSteamSockets`). |
| `UR_BuildInfo` | — | **Généré à chaque compilation** par `tools/write_build_info.ps1` (appelé par `.scripts/build.ps1`, donc par `build.cmd` et par ModBuddy ; hors git) : `BUILD_ID`, le commit git, plus la date si les fichiers du mod ont des changements non commités. Envoyé dans `UR_Hello` ; l'hôte refuse un joueur dont la build diffère (« different version of the mod »). |
| `UR_Players.GameplayDlcs()` | — | **DLC de gameplay** installés (identifiants des `X2DownloadableContentInfo` donnés par `GetDLCInfos`) : `DLC_2` (Alien Hunters), `DLC_3` (Shen's Last Gift), `TLE` (Tactical Legacy Pack). Envoyés dans `UR_Hello` ; l'hôte refuse un joueur dont la liste diffère (« different DLCs (host: …; yours: …) »), car une unité, un objet ou une carte que le jeu du client ne connaît pas casse la mission. Les DLC cosmétiques (`XCom_DLC_Day0` : Resistance Warrior Pack, `DLC_1` : Anarchy's Children) peuvent différer : le jeu ignore une pièce d'apparence qu'il ne connaît pas (`XComHumanPawn`, commentaire du jeu) et remplace les pièces principales manquantes à la création du pion (`CharacterPoolManager.FixAppearanceOfInvalidAttributes`). Pas encore vérifié avec un joueur qui n'a pas un DLC cosmétique. |
| `UR_HostTacticalListener` | HUD tactique de l'hôte, en session | À la création du HUD (nouvelle carte) : la mission partagée d'avant est terminée (`UR_Players.EndSharedMission`). Toutes les 0,5 s : `UR_Players.UpdatePresence`, `UR_NetSpike.HostAutoShare` (partage automatique), écran d'attente au premier partage (`UR_UIWaitPlayers`, tant que `bWaitForPlayers`), puis une ligne « Co-op : Joueur 2 charge la mission » (`UR_HostStatusText`) quand un joueur arrive ou revient en cours de mission. |
| `UR_UIWaitPlayers` | écran sur la mission, chez l'hôte | « EN ATTENTE DES JOUEURS » et qui charge la mission, chacun dans sa couleur. Bloque l'entrée de l'hôte (`eInputState_Consume`) jusqu'à ce que plus personne ne charge (il se ferme tout seul), ou jusqu'au bouton « JOUER SANS ATTENDRE ». La diffusion retient de toute façon les frames pendant un chargement (section 4.3) : l'attente évite seulement aux joueurs une mission commencée sans eux. Au plus `LOADING_TIMEOUT` : un joueur qui ne finit pas de charger passe absent. |
| `UR_PauseMenuListener` | menu pause, en session (hôte et clients) | Ajoute l'entrée « Co-op » en 2e position, juste après « Retour au jeu » (`UR_CoopItem`, `COOP_ITEM_POSITION`, déplacée comme `UIList.MoveItemToTop`) et branche le clic de la liste sur sa propre fonction : notre entrée ouvre l'écran Co-op, les autres vont à `UIPauseMenu.OnChildClicked`. Le menu exécute ses entrées par leur position (`m_optSave`, `m_optLoad`…) : celles qui suivent la nôtre sont décalées d'un cran (`ShiftGameOptions`), sinon le clavier et les clics ouvriraient l'entrée voisine. `MAX_OPTIONS` agrandi pour la navigation au clavier ; la touche Entrée sur notre entrée passe par le jeu (`UIPauseMenu.OnUnrealCommand` appelle `OnChildClicked` directement) et ne fait rien, le clic marche. Pas corrigé : il faudrait remplacer la classe `UIPauseMenu`, or le jeu teste si le menu est ouvert par sa classe exacte (`XComPresentationLayerBase.IsPauseMenuRaised` : `GetScreen(class'UIPauseMenu')`, section 7). Hors mission chez l'hôte, il remet aussi la pause (le jeu la saute pendant une session). |
| `UR_UICoopScreen` | écran Co-op (depuis le menu pause) | Les joueurs (comme la boîte du menu) et un rang par soldat XCOM : son nom et son joueur dans sa couleur. Chez l'hôte, le nom est un bouton : un clic donne le soldat au joueur suivant (`UR_Ownership.CycleOwner`, table envoyée tout de suite) ; le texte est mis à jour sur place (retirer le bouton pendant son propre clic serait risqué). Chez un client, en lecture seule. Reconstruit quand les soldats, leurs joueurs ou les joueurs changent (signature comparée toutes les 0,5 s) ; RETOUR, Échap ou clic droit le ferment ; fermé tout seul si la session s'arrête. |
| `UR_TurnStatusListener` | HUD tactique, hôte et clients | Ligne `UR_TurnStatusText` en haut du HUD, mise à jour toutes les 0,5 s : qui est prêt à finir le tour, ou qui on attend une fois prêt (section 4.12). Cachée quand personne n'est prêt. Chez l'hôte, appelle aussi `UR_TurnSync.HostPoll`. `GetShownText()` sert au test automatique. |

Textes : `Localization/UnitedResistance.int` (anglais) et `.fra` (français, **en UTF-16** : sinon les accents sont perdus).

**Règle des écouteurs d'écran** : un `UIScreenListener` est créé une fois et vit **toute la partie**. Il ne doit garder **aucune** référence à un écran, un panneau ou un acteur : sinon la carte de cet écran ne peut plus être libérée au changement de carte et le jeu plante (`World ... not cleaned up by garbage collection`). Les écouteurs du mod retrouvent l'écran à chaque appel (`ScreenStack.GetFirstInstanceOf`, `GetChildByName`) et posent leurs minuteurs sur l'écran (ils meurent avec lui). Constaté au premier essai du bouton « Rejoindre » (plantage de l'hôte et du client au chargement de la mission).

### 4.14 Déconnexion et reconnexion

Un joueur client qui perd la connexion (réseau, plantage, sortie) peut revenir dans la même mission ; pendant son absence, l'hôte continue seul avec toute l'escouade.

| Côté | Étape | Éléments |
|---|---|---|
| hôte | Connexion fermée | `UR_NetSpike.OnConnectionClosed` → appel (`UR_Players.StartRollCall`, section 4.15). Un joueur de la mission qui ne répond pas passe en `STATE_AWAY` (`UR_Players.OnPlayerLost`) : l'hôte contrôle ses soldats (`IsHeldForAbsentPlayer`), sans repère, il ne compte plus pour la fin de tour (si tous les autres sont prêts, le tour se termine), son piratage en attente est annulé. La table de propriété est **gardée**. |
| client | Connexion perdue en mission | `OnConnectionClosed` : contrôles coupés (`SetInteractive(false)`), `bRejoinPending`, puis 3 s plus tard `UR_ClientRuleset.ReturnToMainMenu` : ferme d'abord la connexion morte, `bIgnoreNetworkMessages` levé (laissée ouverte, elle se fermait juste après le chargement du menu, avant que `UR_ShellListener` lève le drapeau du menu, et le jeu renvoyait à l'écran titre, « le profil actif a changé »), puis commande `disconnect`, que `UR_MPTacticalController.NotifyDisconnect` laisse passer. Au menu, une tentative de connexion fermée sans réponse de l'hôte (`bJoinAttemptClosed`, hors de notre propre `Leave`) est retentée par `PollJoin`. `UR_ClientRuleset.OnNotifyConnectionClosed` saute la réaction JcJ du jeu (fin de partie classée, statistiques, fenêtre « déconnecté », menu JcJ). |
| client | Menu principal | `UR_ShellListener.OnInit` → `UR_NetSpike.OnBackToMainMenu` : oublie la mission, ferme l'ancienne connexion et relance la connexion (`StartJoin`, mêmes tentatives et même délai que le bouton REJOINDRE). Si le joueur a quitté la mission lui-même, la connexion est seulement fermée. Un client qui a planté relance le jeu et clique sur REJOINDRE. |
| hôte | Joueur connu de nouveau connecté | Son `UR_Hello` porte un identifiant de la liste : `STATE_RETURNING`. `UR_NetSpike.HostAutoShare` : après 2 s, au tour XCOM, `ShareMission` → table renvoyée (soldats rendus, unités arrivées entre-temps attribuées comme d'habitude), historique complet, `UR_LoadMission` pour lui seul. Il charge la mission comme au premier partage ; pendant ce temps la diffusion est retenue (section 4.3). Si le joueur revient pendant le tour ennemi, le partage attend le tour XCOM. Un **nouveau** joueur arrivé pendant la mission est traité de même (`STATE_LOBBY`), sans soldat. |

**Fin d'une mission partagée** : quand l'hôte quitte la mission (retour au menu principal, ou chargement d'une autre mission), `UR_Players.EndSharedMission` (appelée par `UR_ShellListener` ou `UR_HostTacticalListener` sur la nouvelle carte) oublie les soldats et les prêts, retire les absents, passe les autres en `STATE_ENDING` (au plus `ENDING_TIMEOUT = 120` s, ignorés par l'appel) et envoie `UR_MissionEnd`. **Piège** (mesuré par le test `-MissionEnd`) : quitter une mission passe par la commande `disconnect` du jeu (`UIPauseMenu.Disconnect`), qui éteint aussi le serveur de l'hôte ; les connexions des clients se ferment et plus personne ne peut se connecter. Sur la nouvelle carte hors mission (menu principal : `UR_ShellListener` ; Avenger en campagne : `UR_StrategyListener`, une fois par carte grâce à l'acteur `UR_StrategyMarker`), l'hôte appelle `UR_NetSpike.OnHostLeftMission` : s'il n'y a personne dans la session, il relance son serveur tout de suite (`RestartServer`, sur le même port en gardant la session) ; sinon il fait l'appel (`UR_RollCall`) et `UR_ServerProbe` (qui tourne aussi pendant les pauses, `bAlwaysTick` : le bilan de l'Avenger met le jeu en pause) regarde 4 s plus tard si une commande d'un client est arrivée depuis (`bHeardFromClient`, pas seulement les réponses à cet appel : un appel suivant les efface ; un drapeau et non une heure, car `RealTimeSeconds` repart de 0 à chaque carte) : rien, le serveur est mort, il est relancé ; quelque chose, il a survécu et n'est pas touché (le relancer éjecterait les joueurs). Si l'acteur ne peut pas être créé, le serveur est relancé. Retour à l'Avenger (`servertravel`) : le serveur a survécu à chaque mesure fiable ; une mesure plus ancienne, qui le disait éteint, est douteuse (faite avec une vérification boguée depuis corrigée). L'appel règle les deux cas. Un chargement de sauvegarde depuis la mission garde le serveur (mesuré par le test `-LoadInMission`) ; c'est `UR_HostTacticalListener` qui le traite, seulement après une mission partagée (`OnHostLeftMission(true)`). Côté client, le retour au menu (commande `disconnect`) coupe sa propre connexion : il rejoint alors l'hôte de lui-même (`bMissionEnded` sans connexion vaut `bRejoinPending`). Les clients les clients, qui ont perdu la connexion, reviennent au menu et rejoignent d'eux-mêmes (chemin de reconnexion), et l'hôte reconnaît un joueur en `STATE_ENDING` : `STATE_LOBBY`, même place. Ils reçoivent la mission suivante. Si la connexion survit (chargement d'une autre mission depuis la mission : pas encore essayé), `UR_MissionEnd` ramène le client au menu (`UR_NetSpike.OnMissionEnd`) et `UR_InMenu` le repasse en `STATE_LOBBY`.

Vérifié par le test automatique (scénario du client, étapes 30-31 ; `docs/TESTING.md`) : le client coupe sa connexion, revient au menu, se reconnecte, recharge la mission et retrouve ses soldats.

### 4.15 `UR_Players` (plusieurs joueurs)

Jusqu'à 4 joueurs (`MAX_PLAYERS`) : l'hôte et 3 clients. Plan et choix : `docs/multiplayer_plan.md`.

- **Identifiant** : chaque jeu tire une fois un identifiant (`UR_Settings.GetPlayerId`) : le jeu n'en donne pas de fiable (un client sans Steam s'appelle `SteamworksNotInitialized#<utilisateur>@<PC>`). Deux jeux peuvent avoir le même si une config a été copiée : une boîte Sandboxie lit le `Documents` de l'hôte tant qu'elle n'a pas écrit sa propre copie. L'hôte refuse alors avec `REASON_DUPLICATE_ID`, et le client tire un nouvel identifiant et renvoie `UR_Hello` de lui-même. Ce refus ne vaut que pour l'identifiant de l'hôte : un joueur du menu (`STATE_LOBBY`) qui se représente sur une nouvelle connexion est le même joueur qui s'est reconnecté avant que l'appel ait retiré l'ancienne (mesuré pendant l'intro de la campagne : il revenait en « Joueur 3 ») ; il reprend sa place.
- **Places** : l'hôte attribue à chaque joueur une place (0 hôte, 1 à 3 clients). Liste dans `UR_NetSpike` (`PlayerIds`, `PlayerNames`, `PlayerStates`, indexés par place).
- **Session ouverte** : la liste est la session co-op, de HÉBERGER à QUITTER. Un joueur peut arriver à tout moment, au menu ou pendant une mission (il la reçoit alors, sans soldat). Un joueur parti pendant une mission garde sa place et ses soldats jusqu'à la fin de la mission. Seul refus : la partie est pleine (ou un identifiant déjà pris, voir plus haut ; le jeu n'a pas de fonction pour fermer une seule connexion : c'est le mod du joueur refusé qui se déconnecte).

| États (`STATE_*`) | Sens |
|---|---|
| `EMPTY` | Place libre. |
| `LOBBY` | Connecté, pas dans la mission de l'hôte (au menu ; en mission, l'hôte va la lui partager). |
| `LOADING` | Mission envoyée, `UR_ClientReady` attendu (au plus `LOADING_TIMEOUT = 150` s, sinon absent ; l'hôte affiche alors 15 s « Co-op : Joueur n n'a pas pu charger la mission » : un jeu qui charge ne répond pas au réseau, un plantage pendant le chargement ne se voit pas plus tôt). |
| `SYNCED` | Synchronisé. |
| `AWAY` | Parti pendant la mission (soldats tenus par l'hôte). |
| `RETURNING` | Revenu, l'hôte va re-partager la mission. |
| `ENDING` | L'hôte a quitté la mission, le joueur revient au menu (puis `UR_InMenu` : `LOBBY`). |
| `AVENGER` | Niveau 3 : sur l'Avenger de l'hôte, en lecture seule (`UR_NetSpike.ShareStrategy`) ; passe en `ENDING` quand l'hôte crée une mission ; ignoré par l'appel (il charge l'Avenger) ; peut recevoir des soldats (écran Co-op en préparation). |

| Fonction | Côté | Description |
|---|---|---|
| `ResetRoster()` | hôte | À `UR_NetSpike.Host` : seul l'hôte dans la liste, table des soldats vide. |
| `OnHello(Id, Nom)` | hôte | Accepte (nouvelle place, joueur revenu au menu après la mission `ENDING` → `LOBBY`, ou joueur connu de la mission → `RETURNING`), sinon refuse (pleine, ou identifiant déjà pris : celui de l'hôte ou d'un joueur au menu, `REASON_DUPLICATE_ID`). Répond `UR_Welcome` / `UR_Refused`, renvoie la liste (`UR_Roster`). |
| `EndSharedMission()`, `OnBackInMenu(Place)` | hôte | Fin d'une mission partagée (section 4.14) ; `UR_InMenu` reçu. |
| `RosterLines(PlaceLocale)` | — | Les joueurs un par ligne, pour la boîte du menu et l'écran Co-op. |
| `SendHello()` | client | Dès que la connexion existe (`UR_NetSpike.PollJoin`). |
| `ReceiveRoster()` | client | Noms et états de chaque place (repères des soldats). |
| `StartRollCall()`, `OnPresent(Place)`, `UpdatePresence()` | hôte | Une fermeture de connexion ne donne qu'un index de connexion, sans lien avec nos places : l'hôte fait l'appel (`UR_RollCall`), les clients répondent `UR_Present`. Après `ROLL_CALL_DELAY = 3` s, un joueur qui n'a pas répondu est retiré (au menu, ou hors de la mission) ou absent (`OnPlayerLost`). Un joueur en train de charger ne peut pas répondre : il est surveillé par le délai de chargement. Un joueur dont l'état a changé depuis l'appel (`RollCallStart`) n'est pas compté absent : il s'est reconnecté entre-temps, et l'appel est parti vers son ancienne connexion (constaté par le test `-LoadInMission` : le client revenu était retiré de la session). |
| `OnPlayerLost(Place)` | hôte | `STATE_AWAY`, liste des joueurs renvoyée aux autres (`SendRoster`), fin de tour (`UR_TurnSync.OnPlayerLeft`), piratage en attente annulé, drapeaux, message. |
| `SendToHost(Cmd, Params)`, `SendToSlot(Place, Cmd, Params)`, `ReadIsForMe(Params)` | — | Adressage : une commande d'un client commence par sa place ; une commande de l'hôte par la place visée (`ALL_SLOTS = -1` : tous). Un client ignore ce qui n'est pas pour lui. |
| `IsClientCommand(Cmd)`, `IsHostCommand(Cmd)` | — | Quelles commandes portent ce préfixe (lu par `UR_NetSpike.OnRemoteCommand`, qui ignore aussi une commande d'une place inconnue). |
| `GetState`, `SetState`, `CountClients(État)`, `GetPlayingSlots`, `IsPresent(Place)`, `SlotName(Place)` | — | Lecture de la liste. |
| `SlotHtmlColor(Place)`, `ColorForSlot(Texte, Place)`, `ColoredSlotLabel(Place)`, `RosterText(PlaceLocale)` | — | Couleur de chaque joueur (hôte bleu foncé, joueur 2 jaune, joueur 3 vert, joueur 4 violet), nom à l'écran (« Hôte », « Joueur 2 », localisés), liste des joueurs pour les salons (« (vous) », « (absent) »). |

Repère sur les soldats (`UR_UIUnitFlag`) : « PARTENAIRE » à deux joueurs, « JOUEUR n » au-delà.

### 4.16 Niveau 3 : l'Avenger partagé (étapes 1 et 2)

Feuille de route : [level3_plan.md](level3_plan.md).

| Élément | Rôle |
|---|---|
| `UR_NetSpike.HostStrategyTick` (appelé par `UR_StrategyMarker`, `bAlwaysTick`) | Hôte sur l'Avenger, serveur ouvert, pas de vérification du serveur en cours : un joueur au menu (`LOBBY`) depuis 2 s reçoit la campagne (`ShareStrategy` : historique complet par `SendHistoryThrottled`, puis `UR_LoadStrategy`, état `AVENGER`). Ensuite, chaque fois que l'historique grandit et reste stable 0,5 s, un historique partiel part aux joueurs sur l'Avenger (gros : `UR_HistorySender`). |
| `UR_NetSpike.TryLoadStrategy` | Client : `UR_LoadStrategy` et l'historique reçus, `bIsStrategyClient`, puis `open Avenger_Root`. Le paramètre `game=` est ignoré pour cette carte (`XComGameInfo.SetGameType` impose `XComHeadquartersGame`) : d'où le remplacement de classe `UR_HQGame`. |
| `UR_HQGame.StartMatch` | Chez le client (`bIsStrategyClient`) : comme le chargement d'une sauvegarde mais sans fichier (`XComHeadquartersGame.StartMatch` sans `FinishLoadGame`) : `XGStrategy.OnLoadedGame`, état `LoadingGame`, qui reconstruit géoscape, base et équipage depuis l'historique en mémoire (mesuré : 435 770 états, Avenger identique à celui de l'hôte). Lève `bIgnoreNetworkMessages` : la fermeture de la connexion quand l'hôte part en mission ne doit pas renvoyer à l'écran titre (mesuré : le message « profil changé » apparaissait même plus tard, dans la mission). `GetGameRulesetClass` : `UR_StrategyClientRuleset`. Chez l'hôte : le jeu d'origine. |
| `UR_StrategyClientRuleset` | Filet de sécurité : tous les écrans de la stratégie modifient la partie par `` `GAMERULES.SubmitGameState`` (états `ChangeContainer`), qui aboutit à `SubmitGameStates` ; ici, refusé, noté dans le log, compté (`NumStrategyBlocked`). Seuls le lancement de mission et le menu principal écrivent directement dans l'historique. Mesuré : au chargement, le jeu tente seul 1 à 2 modifications (« Pre Mission End UI Sequence Hook », une alerte en file). Les historiques partiels de l'hôte, eux, sont ajoutés par la couche réseau. `ReturnToMainMenu` : la connexion perdue (l'hôte crée une mission, serveur fermé), retour au menu 1 s plus tard (connexion morte fermée d'abord, comme en mission), où `OnBackToMainMenu` rejoint de nouveau la session. |
| `UR_StrategyClientListener` | Ce que le client ne peut pas faire, sur **tous** les écrans de la stratégie (réappliqué toutes les 0,25 s : les écrans reconstruisent leurs commandes). Ligne en haut de chaque écran « AVENGER DE L'HÔTE : CONSULTATION SEULEMENT », remplacée 3 s par « Réservé à l'hôte » après un clic refusé. Règle générale (`DisableControls`, parcours de l'arbre des panneaux par `ChildPanels`, en ne descendant que dans les vrais enfants, `ParentPanel` : un parcours sans cette garde a fait planter le jeu par récursion sans fin) : boutons (`UIButton` et dérivés : grands boutons, entrées du personnel) grisés (le jeu ignore leur clic ; un clic montre l'avertissement), entrées de liste (`UIListItemString`, `UIMechaListItem`) grisées et clics de leur liste remplacés par l'avertissement, commandes sans état grisé (emplacements de personnel, cartes des ordres de la résistance, objets de l'équipement, capacités de promotion) souris coupée et à demi transparentes, emplacements des opérations secrètes (`DisableAllSlots`), boutons de scan affichés (jauge du scan, à l'heure de l'hôte) mais sourds à la souris (ils font voler l'Avenger et scanner). Restent utilisables, pour regarder ou fermer : la grille de l'Avenger et sa barre de raccourcis, l'aide de navigation (retour), alertes et boîtes de dialogue, menu pause et options, la carte du géoscape et ses boutons d'information, les listes de soldats qui ne font que montrer un soldat (caserne, armurerie), les boutons qui ferment une fenêtre (annulation d'une fenêtre de mission : `Button2`, `LockedButton`, `IgnoreButton` ; texte « Annuler », « Retour », « Ignorer »). Rien n'est touché pendant les 5 premières secondes sur la carte, ni un panneau pas encore initialisé (un client a planté quand c'était fait pendant le chargement de l'Avenger). **Soldats du joueur** (identifiant stocké sur le soldat, étape 3) : leurs écrans d'armurerie (UIArmory et dérivés : menu, équipement, promotions, implants, améliorations d'armes) et de personnalisation (UICustomize et dérivés : apparence, nom, nationalité, voix, arme) restent actifs, « Renvoyer » compris ; leurs modifications partent chez l'hôte (UR_StrategyChanges ; le renvoi, un ordre du QG et non un état, est intercepté par `UR_StrategyClientRuleset.SubmitGameStateContext` et envoyé en commande `UR_Dismiss`). Réappliqué quand le soldat affiché change (flèches du bas : `ArmorySoldierChanged`, `EnableControls`). **Chez l'hôte** (`HostApplyTo`, en session) : la même règle pour les soldats des clients (armurerie et personnalisation grisées, rendues en arrivant sur un des siens) ; sur la fiche d'un soldat, le bouton « JOUEUR : … » (`UR_GiveSoldier`) le donne au joueur suivant (`UR_Ownership.CyclePlannedOwner`) ; écran d'escouade : places des clients verrouillées, leurs soldats grisés dans la liste de choix (`LockOthersInPicker`). **Réactivité** (`RefreshOpenScreens`, appelée à chaque historique partiel reçu par le client et après chaque changement d'un client appliqué par l'hôte) : chaque écran ouvert reconstruit par sa fonction du jeu, copie de l'Avenger relue, sélection gardée : armurerie (`PopulateData`/`UpdateData`), après-mission (`UpdateData`, pions gardés), `UISimpleCommodityScreen` (`GetItems` + `PopulateData` : recherche, projets), ingénierie et stockage (`PopulateData`), recrues (`UpdateData`), personnel (`RefreshData`), installations (`RealizeStaffSlots`), ressources (`UIAvengerHUD.UpdateResources`). Personnalisation (`RefreshCustomization`) : soldat d'un autre joueur seulement, rechargé dans le gestionnaire de personnalisation (`XComCharacterCustomization.Refresh`, donné en « précédent » le nouvel état : pas de `CommitChanges`) et pion refait. |

## 5. Protocole réseau

Tout passe par le `XComGameStateNetworkManager` du jeu, en IP directe (port 7777 par défaut).

- **Remote commands** : `SendRemoteCommand(Nom, Octets)`, reçues par `OnRemoteCommand`. Paramètres encodés avec `AddCommandParam_Int/String`, lus dans le même ordre.
- **Historique** : `SendHistory` (complet) et `SendPartialHistory` (frames nouvelles), reçus nativement par le client.
- **Pas d'ordre garanti** entre remote commands et historique : le client attend les deux quand il en a besoin.
- **Tout est envoyé à toutes les connexions.** Adressage (section 4.15) : les commandes C → H commencent par un int, la place de l'expéditeur ; les commandes H → C par un int, la place visée (`-1` : tous). Les paramètres ci-dessous viennent après ce préfixe. Exceptions sans préfixe : `UR_Msg`, `UR_Ping` / `UR_Pong`, `UR_Hello` et `HistoryReceived` (envoyé par le jeu).

| Commande | Sens | Paramètres | Effet |
|---|---|---|---|
| `UR_Msg` | ↔ | string expéditeur, string texte | **(dev)** Message texte. |
| `UR_Ping` / `UR_Pong` | ↔ | int id | **(dev)** Mesure du temps aller-retour. |
| `UR_Hello` | C → H | string identifiant, string nom, string jeton, string build, string DLC de gameplay | Le client se présente (sans préfixe : il n'a pas encore de place). La connexion existe dès `CreateClient`, mais une commande envoyée avant que l'hôte l'ait acceptée est perdue : le client répète `UR_Hello` toutes les 2 s (`HELLO_RETRY_INTERVAL`) jusqu'à la réponse, 60 s au plus. Même identifiant et même jeton : l'hôte répond de nouveau `UR_Welcome`, sans rien changer. |
| `UR_Welcome` | H → C (tous) | string identifiant, int place | Accepté : le client dont c'est l'identifiant prend cette place. |
| `UR_Refused` | H → C (tous) | string identifiant, string raison | Refusé : ce client (s'il n'a pas encore de place) se déconnecte et affiche la raison. Pour `REASON_DUPLICATE_ID`, il tire un nouvel identifiant et renvoie `UR_Hello`. |
| `UR_ContentC` / `UR_ContentH` | C → H avant `UR_Hello` / H → C avant `UR_Welcome` ou `UR_Refused` | string identifiant, string DLC (`|` entre eux, sans ceux de gameplay), string mods | Listes de DLC et de mods de chaque côté, comparées par `UR_ContentCheck` (même connexion : l'ordre est gardé) |
| `UR_Roster` | H → C (tous) | int nombre, puis (string nom, int état) par place | Liste des joueurs. |
| `UR_RollCall` / `UR_Present` | H → C (tous) / C → H | — | Appel après une fermeture de connexion. |
| `UR_Summary` | H → C (tous) | — | Le bilan de mission de l'hôte est à l'écran (`UR_HostSync.CheckSummaryShown`, une fois par mission) : le client affiche le sien (`UR_ClientRuleset.CheckMissionEnd`, dès qu'il a reçu la fin de la mission ; sinon au bout de `MISSION_END_MAX_WAIT = 45` s). |
| `UR_MissionEnd` | H → C (tous) | — | L'hôte a quitté la mission partagée : les clients reviennent au menu en restant dans la session. |
| `UR_InMenu` | C → H | — | Le client est de retour au menu après la mission. |
| `UR_Closed` | H → C (tous) | — | L'hôte a quitté la session (QUITTER) : les clients ne cherchent pas à se reconnecter. |
| *(historique complet)* | H → C | — | Envoyé au partage (à toutes les connexions). |
| `UR_LoadMission` | H → C (un joueur) | — | Le client charge la carte de l'historique reçu. |
| `UR_ClientReady` | C → H | — | Replay du client lancé : l'hôte commence la diffusion. |
| *(historique partiel)* | H → C | — | Nouvelles frames, visualisées par le replay. |
| `HistoryReceived` | C → H | — | Envoyé **par le jeu** (ruleset JcJ) après chaque historique reçu ; sert d'accusé de réception. |
| `UR_Action` | C → H | voir ci-dessous | Action du joueur client. |
| `UR_EndTurn` | C → H | — | Le joueur client a appuyé sur Fin de tour (chantier 3 : il est prêt ; le tour se termine quand l'hôte l'est aussi). |
| `UR_ActionResult` | H → C | string | Réponse à `UR_Action` ou `UR_EndTurn` : `OK: …` / `refused: …` / `failed: …`. |
| `UR_HackChoice` | C → H | int unité, int option de récompense | Choix fait sur l'écran de piratage du client (section 4.10). Pas de réponse : le résultat arrive par l'historique. |
| `UR_HackCancel` | C → H | int unité | Le client annule son piratage. |
| `UR_TurnStatus` | H → C (tous) | int nombre, puis les places des joueurs prêts | Chantier 3 : qui est prêt à finir le tour. |
| `UR_LoadStrategy` | H → C (place) | — | Niveau 3 : ouvrir l'Avenger depuis l'historique complet envoyé juste avant (`UR_NetSpike.TryLoadStrategy`). |
| `UR_Plan` | H → C (tous) | int nombre, puis (int place, string nom du soldat) | Campagne : les soldats de la prochaine escouade prévus pour chaque client (écran d'escouade), affichés dans sa boîte du menu. |
| `UR_Ownership` | H → C (tous) | int nombre, puis (int ObjectID, int place du propriétaire) | Table de propriété des soldats (section 4.11), envoyée au partage avant `UR_LoadMission`, à chaque changement et quand un joueur a fini de charger. |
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

1. Hôte : HÉBERGER (ou `URHost`) → `CreateServer`. Client : REJOINDRE (ou `URJoin`) → `CreateClient` + `ForceConnectionAttempt`, puis `UR_Hello` → `UR_Welcome`.
2. Les deux enregistrent leurs délégués (`StartListening`). La connexion survit aux changements de carte.

### 6.2 Partage de la mission

1. Hôte, en mission, des joueurs de la session hors de la mission : `HostAutoShare` → `ShareMission` → `SendHistory`, création de `UR_HostSync`, `UR_LoadMission` ; premier partage : écran d'attente.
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

`NotifyConnectionClosed` → `UR_NetSpike.OnConnectionClosed` → hôte : appel, les absents perdent leurs soldats au profit de l'hôte ; client : retour au menu principal et reconnexion automatique ; l'hôte re-partage la mission au joueur revenu (section 4.14).

---

## 7. Règles et pièges

- **Valeurs d'énumération globales** : en UnrealScript, les valeurs d'une énumération de n'importe quelle classe du jeu sont visibles partout, sans tenir compte de la casse, et l'emportent sur une constante du même nom dans la classe. Notre `STATE_READY` valait ainsi 1 (`TcpLink.STATE_Ready`) à l'intérieur de `UR_Players`, mais 3 via `class'UR_Players'.const.STATE_READY` : un joueur synchronisé était compté absent. Renommée `STATE_SYNCED`. Avant de nommer une constante, chercher le nom (sans tenir compte de la casse) dans `SrcOrig`.
- **Pas de référence à un acteur dans un objet qui survit aux cartes** (`UR_NetSpike`, DLCInfo) : cela empêche le ramasse-miettes de libérer l'ancienne carte. Retrouver les acteurs avec `AllActors`.
- **Classe de jeu** : seules les classes reconnues par `XComGameInfo.SetGameType` sont acceptées dans `?game=`. Pour modifier le comportement, remplacer une classe *utilisée* par la classe de jeu (`ModClassOverrides`), pas la classe de jeu elle-même.
- **`IsMultiPlayerGame()` devient vrai dès qu'une connexion existe** (mesuré par le test automatique) : chez l'hôte dès `CreateServer`, chez le client dès `CreateClient`, alors que `NetMode` reste `NM_Standalone`. La fonction est native et se base sur la couche réseau : impossible de l'éviter avec notre transport, et inverser les rôles réseau ne change rien. Essayé aussi : remplacer la classe du moteur (`GameEngine=` vers une sous-classe du mod qui redéfinit `IsMultiPlayerGame`, ce que le compilateur accepte). Depuis la config du mod, la ligne est ignorée. Depuis la config de l'utilisateur, le moteur est créé avant que les paquets des mods soient trouvables (`Failed to find object 'Class UnitedResistance.UR_Engine'`) et le jeu ne démarre pas. Abandonné. Conséquence : **la partie solo de l'hôte applique certaines règles JcJ pendant qu'il héberge**. Inventaire (33 appels dans le jeu) :
  - gameplay de l'hôte : bonus de coup critique en flanc fixe (`MP_FLANKING_CRIT_BONUS=30` au lieu de la stat `eStat_FlankingCritChance`, `X2AbilityToHitCalc_StandardAim`) ; pénalité de suppression toujours −35 (au lieu de −50 si le suppresseur est XCOM, `X2Effect_Suppression`) ; chance de base de la Lance de stase (`X2AbilityToHitCalc_StasisLance`) ; unités Ombre-liée sans points d'action au tour de leur apparition (`X2Effect_SpawnShadowbindUnit`) ; unités apparues en cours de mission privées des capacités interdites en JcJ (évacuation, fouille, porter un soldat, capacités des Élus, des Tirailleurs, des SPARK… : `X2TacticalGameRuleset.InitializeUnitAbilities`, statique) ;
  - sauvegarde de l'hôte : autosave et sauvegarde rapide désactivées (`XComAutosaveMgr`) ; menu pause sans pause (`UIPauseMenu`) ;
  - visuel de l'hôte **et** du client : caméras et messages filtrés comme en JcJ (`X2Action_CameraFollowUnit`, `X2Action_PlaySoundAndFlyOver`, `X2Action_ExitCover`, caméra de l'overwatch dans `X2Ability_DefaultAbilitySet`, visualisations retardées de l'Archonte, du Cyberus, de l'Avatar et du cocon de Chryssalide) ; texte de la pénalité de suppression (`X2AbilityTag`) ;
  - réseau : `XComTacticalController.LostConnection` / `LinkStatusChange` réagissent comme en JcJ si la connexion en ligne tombe.
  Rétablies (section 4.8, vérifiées par le test automatique) : coup critique en flanc, suppression, Lance de stase, Ombre-liée, capacités des unités apparues en cours de mission, et les visuels `CameraFollowUnit` / `PlaySoundAndFlyOver` / `ExitCover` des deux côtés. L'autosave et la sauvegarde depuis le menu pause marchent chez l'hôte (pas de test JcJ) ; la pause n'est pas faite, ce qui convient au co-op. Rétablie aussi : caméra de la mise en overwatch (`UR_Visualizations`). Rétablie aussi : sauvegarde rapide F5 chez l'hôte (`UR_AutosaveMgr`). Rétablies aussi : visualisations de synchronisation de 4 ennemis rares (`UR_Visualizations`). Restent : réactions JcJ de `XComTacticalController` à une perte de connexion en ligne.
- **`ShouldFrameAbility` et le ruleset JcJ** : `XComGameStateContext_Ability.ShouldFrameAbility` ne cadre une capacité que si sa source (et ses cibles) sont vues par le joueur local dès que le ruleset est un `X2TacticalMPGameRuleset`, ce qui est le cas de `UR_ClientRuleset`. En solo, une capacité marquée `bFrameEvenWhenUnitIsHidden` (173 dans le jeu de base) est cadrée même si l'unité est cachée : c'est la caméra que l'hôte montre sur les ennemis hors de vue pendant « Activité extraterrestre ». Les contextes viennent de l'hôte et ne peuvent pas être remplacés (et un contexte du mod se retrouverait dans les sauvegardes) : ce sont les fonctions de visualisation des capacités qui sont enveloppées (section 4.8, `UR_Visualizations.WrapFramingTemplates`). `UR_Action_ExitCover` et `UR_Action_PlaySoundAndFlyOver` rétablissent déjà le solo pour leur propre cadrage.
- **Comparer des délégués** : `Template.BuildVisualizationFn == MaVariable` ne reconnaît une fonction que si elle a été liée de la même façon. Les modèles créés dans la classe qui définit la fonction (`X2Ability_DefaultAbilitySet`) ne sont pas reconnus quand on compare avec `class'X2Ability_DefaultAbilitySet'.static.Fonction` ; ceux qui l'assignent ainsi (`LongWatch`) le sont. Pour remplacer une visualisation, compléter par une liste de noms de modèles. Comparer directement un délégué à `class'X'.static.Fonction` ne compile pas : passer par une variable `delegate<X2AbilityTemplate.BuildVisualizationDelegate>`.
- **`GetScreen` et classes remplacées** : `ScreenStack.GetScreen(class'X')` ne trouve que la classe exacte `X` : un écran remplacé par une sous-classe du mod n'est plus trouvé par le code du jeu qui le cherche ainsi. Avant de remplacer un écran, chercher `GetScreen(class'X')` dans le jeu (cas du piratage, section 4.10). Dans le mod, toujours utiliser `GetFirstInstanceOf`.
- **Écouteurs d'écran** : jamais de référence à un écran ou un acteur (section 4.13).
- **`SendHistory` sans contrôle de flux** (mesuré avec une sauvegarde de campagne) : le jeu découpe l'historique en morceaux de 608 octets (`PendingGameData`, `TotalBunches` / `BunchOffset`) et les met tous dans `XComGameStateNetworkManager.OutGameData`, que le code natif vide en une fraction de seconde. Un historique d'escarmouche (207 Ko, 350 morceaux) arrive ; celui d'une campagne (7,3 Mo, 444 160 états, 12 273 morceaux) arrive à 51 morceaux, puis plus rien, et l'hôte le croit envoyé. Ce n'est pas le débit (relever `MaxClientRate`, `ConfiguredInternetSpeed`… ne change rien ; « Client netspeed is 400000 » confirmé) : c'est l'envoi en rafale. `UR_HistorySender` retire les morceaux de la file (elle est lisible et modifiable depuis le script) et les rend à 300 Ko/s, 64 au plus dans la file : 24 s pour la campagne, reçue entière. Les historiques partiels gros (929 Ko après une victoire en campagne) passent de même. Essayé avant : `XComGameStateHistory.ArchiveHistory` ne réduit pas l'historique (444 160 → 444 161 états) et fait planter l'hôte à l'envoi.
- **`ModClassOverrides` et sous-classes** : un remplacement ne s'applique qu'à la classe exacte que le jeu crée, pas à ses sous-classes. Le jeu JcJ crée `XComMPTacticalController`, pas `XComTacticalController` : c'est la première qu'il faut remplacer. `UR_ClientRuleset.SetInteractive` vérifie la classe du contrôleur et prévient en console.
- **Entrée pendant un replay** : `SetInputState(État)` ne fait rien tant que `bInReplay` est vrai (sauf tutoriel) ; il faut `SetInputState(État, true)`. Le jeu, lui, ne force jamais (fin d'une capacité, annulation, sélection d'un soldat) : `UR_MPTacticalController.SetInputState` force donc ces changements sur le client, et `UR_ClientRuleset.EnsureInputState` corrige ce qui aurait échappé. Entrer dans `ActiveUnit_Moving` sans soldat actif ne branche pas l'aperçu de déplacement : il faut y ré-entrer après la sélection.
- **Joueur local** : `XGPlayer.IsRemotePlayer` considère comme local tout joueur sans identifiant réseau ; dans une partie solo chargée par le client, ce n'est pas forcément XCOM. Le client force le joueur XCOM.
- **Console** : elle garde les guillemets des chaînes (→ `StripQuotes`), n'applique pas toujours les valeurs par défaut des paramètres optionnels (→ valeurs vérifiées dans le code), et coupe une IP sans guillemets au premier point.
- **Affichage** : `PlayerController.ClientMessage` n'est pas affiché par XCOM ; utiliser `UR_NetSpike.Say`.
- **Fermeture de connexion** : sans délégué `NotifyConnectionClosed`, le jeu renvoie tout le monde au menu principal.
- **Fermeture et liste des connexions** : pendant la notification `NotifyConnectionClosed`, `Connections` contient encore l'entrée qui se ferme ; elle est retirée juste après. Ne pas en conclure qu'un client est encore là. De toute façon, l'index de connexion ne dit pas quel joueur est parti : d'où l'appel (section 4.15).
- **Rôles** : `HasServerConnection()` est vrai sur l'hôte, `HasClientConnection()` sur le client (l'inverse de ce que les noms suggèrent).
- **Itération** : on ne peut pas faire `foreach` sur le tableau renvoyé par une fonction ; le copier dans une variable locale.
- **Paramètres `out`** : on ne peut pas passer un élément de tableau dynamique en `out` ; passer par valeur ou par une variable locale.
- **Logs** : tout est écrit sur le canal `UnitedResistance` de `Launch.log`, complet seulement quand le jeu est quitté normalement.

---

## 8. À venir (impact sur la structure)

| Chantier | Changement prévu |
|---|---|
| Campagne | **Mesuré** (tests `-CampaignEnd` et standard sur des sauvegardes de campagne) : la mission de campagne est partagée et le client s'y synchronise (historique de 727 Ko en 2 s, de 7,3 Mo en 24 s pour une campagne finie, grâce à `UR_HistorySender`) ; le scénario de jeu complet passe ; une action envoie un historique partiel de 90 à 570 morceaux (environ 50 à 300 Ko), confirmé par le client en 0,6 à 1,4 s ; fin de mission ordinaire : bilan, Avenger, serveur relancé, le client revient au menu et dans la session. Départ depuis l'Avenger (test `-FromAvenger`, campagne sans mods) : mission choisie sur le géoscape, escouade, chargement, partage, victoire, retour, client de nouveau dans la session ; le serveur a cette fois survécu au retour (l'appel règle les deux cas). Reste : écran d'escouade synchronisé. L'hôte héberge depuis le menu principal puis charge sa campagne : chaque mission est partagée toute seule, comme une escarmouche ; les clients ne voient que le tactique et attendent au menu entre deux missions. Analyse du code (2026-12-02) : la couche stratégie ne teste nulle part `IsMultiPlayerGame` ; l'autosave (Ironman compris) n'est pas bloquée ; Avenger → mission par `open` (comme une escarmouche, la session survit), mission → Avenger par `servertravel` (non mesuré, géré par l'appel, section 4.14) ; l'écran de fin de mission teste `BattleData.bMultiplayer` (vrai seulement en JcJ), pas la connexion. Rétablis : F5 pendant toute la session (`UR_AutosaveMgr.IsHostingSession`), pause du menu pause de l'hôte hors mission (`UR_PauseMenuListener` : sinon le temps du géoscape défilerait menu ouvert). F9 reste bloqué (fonctions privées du jeu). **À essayer** avec une sauvegarde de campagne : partage d'une mission de campagne, chargement chez le client, retour à l'Avenger. |
| Campagne / 2 | **Fait, version légère** : sur l'écran d'escouade, l'hôte prépare la répartition (bouton « SOLDATS CO-OP », `UR_SquadSelectListener` → `UR_UICoopScreen` en mode préparation hors mission) ; elle est enregistrée dans la campagne, sur les soldats (niveau 3, étape 3, section 4.11 ; mise à jour aussi par les changements faits en mission) et appliquée au premier partage (`UR_Ownership.FinalizeAtShare`) ; les clients, au menu, voient « Vos soldats : … » (`UR_Plan`). Un vrai écran d'escouade partagé (les amis le voient, choisissent, équipent) relève du niveau 3 : ne pas aller plus loin ici. |
| 4 | **Invitations Steam** (à faire, après un premier essai réussi du mode Steam entre deux comptes : sans lui, rien à inviter). Le jeu fournit les lobbys Steam (`OnlineGameInterfaceXCom`, paquet `OnlineSubsystemSteamworks`) : `CreateLobby`, `JoinLobby`, `SetLobbySetting`, `GetLobbyAdmin`, `InviteToLobby`, `OnLobbyInvite(Lobby, Ami, bAcceptée)` (invitation reçue ou acceptée dans l'overlay Steam), `GetLobbyFromCommandline` (jeu lancé depuis une invitation), et `ShowInviteUI` (fenêtre d'invitation de l'overlay, `OnlineSubsystemSteamworks`). Plan : en mode Steam, HÉBERGER crée aussi un lobby réservé aux amis (identifiant Steam de l'hôte et build en données du lobby) ; un bouton INVITER ouvre l'overlay ; chez l'ami, une invitation acceptée (jeu ouvert : `OnLobbyInvite` ; jeu lancé par l'invitation : `GetLobbyFromCommandline` au menu principal) rejoint le lobby, lit l'identifiant de l'hôte et appelle `StartJoin`. Risques à vérifier : que les invitations de lobby ne déclenchent pas aussi la gestion des invitations du JcJ du jeu (`XComOnlineEventMgr.OnGameInviteAccepted`, qui renvoie au menu JcJ en cas d'échec) ; qu'un jeu lancé par Steam depuis une invitation charge bien les mods. Aujourd'hui : identifiant Steam (mode Steam, expérimental) ou IP directe. |
| Publication | Version de test publiable en « Amis uniquement » ([PUBLICATION.md](PUBLICATION.md), ModBuddy Tools → Publish). Avant une publication publique : nettoyage (commandes console de développement, test automatique). |
| Plus tard | « Ombre » de l'autre joueur (case survolée) via nos propres remote commands ; découpage de `UR_NetSpike` en classes de connexion / partage / debug ; annuler « prêt » en fin de tour (aujourd'hui impossible : les points d'action sont retirés). |
