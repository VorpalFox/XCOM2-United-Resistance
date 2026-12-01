# Multijoueur WOTC : fonctionnement interne

Sources étudiées : `XCOM 2 War of the Chosen SDK/Development/SrcOrig/XComGame/Classes/` (2 475 classes).
Fichiers clés : `XComGameStateNetworkManager.uc`, `X2GameRuleset.uc`, `X2TacticalGameRuleset.uc`, `X2TacticalMPGameRuleset.uc`, `XComGameStateContext.uc`, `XComMPReplayMgr.uc`, `XComCheatManager.uc`.

## TL;DR

- Le moteur a **deux modes de synchronisation**, choisis par `bPauseGameStateSending` (config `XComGame.ini`, section du NetworkManager) :
  - **`true` (le mode du PvP livré)** : le joueur actif joue en local. À la fin de son tour, il envoie un **historique partiel**, que l'adversaire rejoue avec le ReplayMgr. C'est un tour par tour strict.
  - **`false` (mode « live », non utilisé par le PvP livré)** : chaque **action d'un joueur** (son *context*) est envoyée **immédiatement, avec la graine aléatoire**. La machine distante la ré-exécute (`bNetworkAdded`) et obtient le même résultat. Le moteur gère en natif la validation de synchronisation, la détection de désync et une tentative de réparation.
- **Tout est accessible depuis UnrealScript** : envoi et réception d'historique, de GameState, de context et de commandes, plus des délégués de réception.
- Il y a des **commandes console de debug MP**, dont **`MPCreateServer` / `MPCreateClient` en IP directe, sans Steam**. On pourra tester sans passer par le matchmaking, peut-être même avec deux instances sur une seule machine (à vérifier).

---

## 1. `XComGameStateNetworkManager` (natif, macro `` `XCOMNETMANAGER``)

### Transport

| Fonction | Rôle |
|---|---|
| `CreateServer(URL, out Error)` / `CreateClient(URL, out Error)` / `ForceConnectionAttempt()` / `Disconnect()` | Connexion. Net drivers `MPListenServer` / `MPClient`, Steam sockets si `?steamsockets` dans l'URL |
| `HasServerConnection()` / `HasClientConnection()` / `HasConnections()` | Rôle local |
| `SendHistory` / `SendPartialHistory(History, EventMgr)` | Historique complet, ou delta binaire (`BaseHistoryData`, `eGDT_HistoryDelta`) |
| `SendGameState(GameState, HistoryIndex)` / `SendMergeGameState(GameState)` | Un GameState |
| `SendGameStateContext(Context)` / `QueueContextForSending(Context, HistoryIndex)` | **Une action** (context) |
| `SendRemoteCommand(string, bytes)` + `AddCommandParam_String/Int/Bool` / `GetCommandParam_*` | Commandes libres |
| `SendSyncPoint(int)`, `SendPlayerReady()`, `SendLoadTacticalMap()` | Synchronisation de phases |
| `SendValidateConnection()`, `SendValidateGameState()`, `RequestMirrorHistory()`, `GenerateValidationReport()` | **Détection et diagnostic de désync** |

Chaque envoi a son délégué de réception (`Add…Delegate` / `Clear…Delegate`) : `ReceiveHistory`, `ReceivePartialHistory`, `ReceiveGameState`, `ReceiveMergeGameState`, `ReceiveGameStateContext`, `ReceiveRemoteCommand`, `ReceiveSyncPoint`, `ReceivePlayerReady`, `ReceiveMirrorHistory`, `PlayerJoined`, `PlayerLeft`, `NotifyConnectionClosed`…

Côté natif : les données sont découpées en *bunches*, avec accusés de réception et renvoi (`NetworkResendTimeout`), heartbeat, et un suivi par connexion de ce qui a été envoyé et reçu (`ContextHistory`, `LastSendHistoryContextIndex`, `LastRecvHistoryContextIndex`). Une connexion passe par les états `eCVS_Validated` → `eCVS_Desynchronized` → `eCVS_RepairingSynch`…

`event SubmitContextToRuleset(Context)` est appelé par le natif quand un context distant arrive. Il le soumet au ruleset tactique si `AddNewStatesAllowed()`.

### Le mode « live » en détail (`X2GameRuleset.SubmitGameStateContext`)

```
if (Context.bNetworkAdded)        // vient du réseau
    Context.SetEngineRandSeedFromContext();   // rejoue avec la même graine
else {
    Context.SetContextRandSeedFromEngine();   // mémorise la graine locale
    if (NetworkMgr.HasConnections() && Context.bSendGameState) {
        Context.SetSendGameState(false);
        NetworkMgr.QueueContextForSending(Context, HistoryIndex);
    }
}
```

`SetSendGameState(true)` est posé sur les **entrées joueur** : capacités dans `UITacticalHUD_AbilityContainer`, mouvement dans `XComTacticalInput`, fin de tour dans `XComTacticalController`. Les contexts générés par l'IA ou les règles ne sont **pas** envoyés : ils sont censés être régénérés de façon identique de l'autre côté. C'est du **lockstep déterministe**.

## 2. Le PvP livré (`X2TacticalMPGameRuleset`)

- `bPauseGameStateSending=true` dans `DefaultGame.ini` et `XComGame.ini`.
- Les états : `TurnPhase_MPGameStart` → `TurnPhase_BeginPlayerTurn` → `TurnPhase_MPUnitActions` → `TurnPhase_EndPlayerTurn` → `TurnPhase_PlayerSync` (envoi de l'historique partiel, `HistoryReceived`, puis `SwitchTurn`). Le joueur passif est en `PerformingReplay`.
- **« Qui est distant ? »** : `GameStatePlayerOrGroupIsRemote()` compare le `UniqueNetId` du `PlayerReplicationInfo` local à `XComGameState_Player.GetGameStatePlayerNetId()`. **Chaque joueur humain a donc son propre `XComGameState_Player`**, identifié par son ID réseau. Les AIGroups sont rattachés au joueur de leur équipe.
- Seulement 3 commandes texte : `HistoryReceived`, `SwitchTurn`, `EndTacticalGame` (+ `ForfeitMatch`, `ResetTime`, `EnteredEndTacticalGame`). C'est bien plus propre que l'ancien mod.
- `XComGameState_BattleDataMP` étend BattleData pour le MP.

## 3. Restrictions « Multiplayer » des capacités

- `X2DataTemplate.TemplateAvailability` est un bitfield (`BITFIELD_GAMEAREA_Multiplayer = 8`), qui vaut tout par défaut.
- Le filtrage se fait dans `X2TacticalGameRuleset.InitializeUnitAbilities()` (static) : si `Engine.IsMultiPlayerGame()` est vrai, les capacités sans le bit MP **ne sont pas données à l'unité**.
- Les capacités retirées en MP sont l'**évacuation** (`X2Ability_AbortMission` : Abort et placement de la zone d'évac), le **portage d'unité** (`X2Ability_CarryUnit`), plusieurs capacités des **Chosen** (`X2Ability_Chosen`, `X2Ability_ChosenWarlock`), et diverses capacités des DLC 2 et 3 (SPARK, Shen, Alien Rulers). Cela concerne 15 fichiers en tout. Le pillage et le piratage, que l'ancien mod débloquait, sont à revérifier.
- `IsMultiPlayerGame()` dépend probablement du NetMode (natif). **Pour nous, il sera vrai** dès qu'une connexion existe : il faudra rouvrir ces capacités, soit en ajoutant le bit MP aux templates au chargement (OPTC), soit via un hook Highlander.

## 4. Commandes console de debug (`XComCheatManager`)

Elles demandent la console dev (lancer le jeu avec `-allowconsole`).

| Commande | Usage pour nous |
|---|---|
| `MPCreateServer [Port=7777] [bSteam=false]` | **Serveur en IP directe**, sans lobby Steam |
| `MPCreateClient <IP> [Port=7777]` | Client en IP directe |
| `MPForceConnectionAttempt`, `MPCheckConnections`, `MPDisconnect`, `MPResetConnectionData` | Connexion |
| `MPSendHistory`, `MPLoadTacticalMap`, `MPReadTacticalGameStartState` | Transfert d'état et chargement de map |
| `MPSetPauseGameStateSending <bool>` | Bascule entre le mode « tour par tour » et le mode « live » |
| `MPValidateConnections`, `X2MPRequestValidationReport`, `X2MPGenerateValidationReport`, `X2MPOfflineReport` | **Diagnostic de désync** : compare deux historiques |
| `MPToggleGSNetworkDebugging`, `X2PrintNetworkDebug`, `X2PrintHistory`, `UnsuppressMP` | Logs |

Le LAN existe aussi dans le code (`eMPNetworkType_LAN`, `bIsLanMatch`).

---

## 5. Conséquences pour notre architecture

### Option A : lockstep natif (`bPauseGameStateSending=false`)
Chaque machine exécute toutes les actions de son côté, et seules les entrées des joueurs transitent.
- ✅ Peu de bande passante, et tout est déjà câblé dans le moteur, y compris la détection de désync.
- ❌ Ce mode n'a jamais été livré, donc il est probablement peu testé.
- ❌ L'IA doit être parfaitement déterministe des deux côtés, ce qui est fragile, d'autant plus avec des mods.
- ❌ **Si les deux joueurs agissent en même temps**, les actions peuvent être appliquées dans un ordre différent sur chaque machine, ce qui donne une désync.

### Option B : l'hôte fait autorité (recommandée)
- Le **client ne soumet rien localement**. Il intercepte ses propres contexts d'entrée et les envoie à l'hôte (`SendGameStateContext`), ou les laisse partir par `QueueContextForSending` sans les exécuter.
- L'**hôte** reçoit le context (`SubmitContextToRuleset`), le valide (l'unité appartient-elle bien au client ?) et le soumet. C'est le seul à exécuter les règles et l'IA.
- L'**hôte diffuse les résultats** au client. Variante B1 : un historique partiel après chaque action, robuste. Variante B2 : le context avec sa graine, que le client rejoue, plus léger mais il faut le déterminisme.
- Le client visualise avec un ReplayMgr permanent, sur le modèle de `PerformingReplay`.
- ✅ Un ordre unique, une seule source de vérité, et l'IA ne tourne qu'à un endroit.
- ✅ Le tour XCOM **simultané** devient possible, puisque l'hôte sérialise les actions.
- ❌ Un aller-retour réseau avant de voir son action. C'est acceptable en tour par tour.
- On réutilise les briques natives : transport de contexts, graines, outils de validation.

### Propriété des unités
Le PvP donne un `XComGameState_Player` par humain. En co-op, les deux humains sont dans `eTeam_XCom`. Il reste à vérifier dans les règles de tour (`TurnPhase_UnitActions`, `CachedUnitActionPlayerRef`) si **deux joueurs XCOM** sont gérables. Sinon, on garde **un seul joueur XCOM** et une propriété par unité (`UnitValue 'CoOpOwner'` contenant l'ID réseau). Avec l'option B, c'est la solution la plus simple : l'hôte reste le seul « joueur actif » côté règles.

## 6. Prochaines vérifications

1. **Test réel** du JcJ de base (Steam), et de `MPCreateServer`/`MPCreateClient` en IP directe, si possible avec deux instances sur une même machine.
2. Écrire le **spike technique** du niveau 1 :
   - deux jeux connectés en IP directe ;
   - l'hôte lance une mission (Tactical Quick Launch ou Escarmouche) et envoie l'historique ;
   - le client clique sur une action, le context part chez l'hôte, l'hôte l'exécute et renvoie l'historique partiel, et le client le visualise.
3. Lire en détail `X2TacticalGameRuleset` (`TurnPhase_UnitActions`, `SubmitGameStateContext_Internal`, `AddNewStatesAllowed`) et `XComMPReplayMgr` pour l'implémentation de l'option B.
4. Recenser précisément les capacités hors MP (§3).
