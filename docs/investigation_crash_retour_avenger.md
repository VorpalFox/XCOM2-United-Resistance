# Enquête : crash de l'hôte au retour à l'Avenger après une victoire

Notes de travail, mises à jour au fil de l'enquête (pistes, résultats, état).

## Symptôme (test manuel du 2026-12-03, Gatecrasher, 1 client)

- Mission gagnée, cinématique de fin, bilan chez l'hôte, « Continuer » : court chargement puis crash de l'hôte.
- Log de crash : `Logs/XCom-SUPER-PC-FX-CL469133-2026.12.03-23.30.33-Crash/` (minidump, log, sauvegarde `..._Save-Rename-To-Save0-For-Load`).
- Juste avant : `LoadMap: Avenger_Root`, puis pour chaque carte de la mission `World <carte>.TheWorld not cleaned up by garbage collection! clearing CharacterPool and trying again`, puis `Crash Detected`.
  → un objet qui survit au changement de carte garde une référence vers un objet de la mission (acteur, composant…), le monde tactique ne peut pas être libéré : le moteur plante.
- Au même moment : envoi d'historique en cours (`HostSync: send #40`, `HistorySender: 598 history pieces taken over`, `10928/11462 pieces given`, puis `LoadMap` 0,25 s après, avant `all pieces given`).

## Pistes

| # | Piste | État |
|---|-------|------|
| 1 | `UR_HistorySender` encore en train d'envoyer au changement de carte (il garde des données ou un lien vers le gestionnaire réseau) | peu probable : il ne garde que des octets (`PendingGameData` : entiers + `array<byte>`), et c'est un acteur de la carte qui meurt avec elle |
| 2 | Un objet persistant du mod (`UR_NetSpike`, ses `FramingHolders`, délégués posés sur des modèles ou sur le gestionnaire réseau) garde une référence vers un acteur de la mission | relecture des variables membres de toutes les classes : aucune référence d'acteur dans un objet persistant. Délégués du gestionnaire réseau → `UR_NetSpike` (persistant, sans lien vers la carte). `UR_AbilityToHitCalc_StandardAim.CoopShooter` garde un état d'unité (pas un acteur), vidé en fin d'appel. Rien de trouvé |
| 5 | Reproduire avec le test auto : `autotest.ps1 -MissionEnd -CampaignEnd -SaveFile save_UR_Test_Gatecrasher` (victoire forcée, bilan, retour Avenger, client connecté) | **pas de crash** (32/32, 7/7). Même enchaînement dans le log (envoi d'historique en cours au `LoadMap`, photo du bilan) : ni l'envoi en cours ni la photo ne suffisent. Différence visible : dans le log du crash, juste avant `LoadMap`, une rafale d'avertissements de visualisation (`X2Action_MarkerInterruptEnd tried to execute out of order`, `X2Camera_Matinee: No matinees found for prefix CIN_HeroSkirmisher_Melee`, `Mismatch of FOW Viewer Update Begin/End (XComAlienPawn_0)`) : des actions de visualisation de la mission étaient encore vivantes au départ |
| 6 | Reproduire sur la vraie partie : `save_UR_PlayTest1` (sauvegarde de l'utilisateur pendant la mission, 23:13) avec le même test | **pas de crash** (32/32, 7/7). Le chargement repart d'un monde neuf : la référence qui bloque est donc créée **pendant le jeu** (actions jouées après le chargement), pas par l'état de la partie |
| 7 | Le gestionnaire réseau (`XComGameStateNetworkManager`, objet du moteur qui survit aux cartes) garde dans `ContextHistory` un contexte par action (`XComGameStateContext ContextRef`). En solo il est vide ; en co-op l'hôte a une connexion, donc le jeu se croit en multijoueur et l'alimente peut-être. En MP normal il est vidé à la fin du match (`ResetConnectionData`), jamais chez nous. Si un contexte garde un lien vers un acteur de la carte, le monde ne peut pas être libéré | **confirmée** : test standard, `ContextHistory` de l'hôte 0 → 10 → 16 contextes au fil des actions (jamais vidé). `XComGameStateContext.CachedBeginMarker` (`X2Action_MarkerTreeInsertBegin`) et `VisualizationActionMetadataInsertedInfo.LastTrackActionInserted` (`X2Action`) sont des acteurs de la carte, non transients. Le MP normal appelle `NetworkMgr.ResetConnectionData()` dans `X2TacticalMPGameRuleset.Cleanup` (sur `OnCleanupWorld`) ; notre hôte (`UR_HostRuleset`, règles solo) ne le fait pas. Explique pourquoi les tests courts passent (peu d'actions, peu ou pas de marqueurs d'interruption) et la longue partie plante (beaucoup d'actions, interruptions : `X2Action_MarkerInterruptEnd` dans le log du crash) |

## Correction

`UR_HostRuleset.OnCleanupWorld` (abonnement `SubscribeToOnCleanupWorld` dans `PostBeginPlay`) : si `ContextHistory` n'est pas vide, `ResetConnectionData()` (comme le ruleset MP), log `HostRuleset: leaving the map, the network manager kept N contexts from the mission` (`: emptied` si N > 0). La connexion reste.

Vérification (2026-12-04) : tests auto fin de mission passés (`-MissionEnd -CampaignEnd` Gatecrasher 32/32 7/7, `-MissionEnd` 33/33 8/8, `-FromAvenger` 43/43 36/36) ; le log montre l'appel au départ de la carte (0 contexte dans ces tests courts : le vidage lui-même, avec contextes, n'est pas encore passé en test) ; le crash lui-même ne se reproduit qu'après une longue partie : **à confirmer par un test manuel** (mission jouée jusqu'au bout avec un client, puis retour à l'Avenger).

Note : `..._Save-Rename-To-Save0-For-Load` du dossier de crash est l'historique de stratégie au moment du crash (« Error Report Save », `open Avenger_Root`) : il ne reproduit pas la sortie de la mission.
| 3 | Propre à Gatecrasher (première mission, intro) ou à toute victoire en co-op ? | à tester (mission normale depuis une sauvegarde) |
| 4 | Avec ou sans client connecté ? (solo avec le mod actif) | à tester |
