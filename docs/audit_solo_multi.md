# Ce que le mode multi change au comportement solo (audit du code du jeu)

En session, le jeu se croit en partie multijoueur : `IsSinglePlayerGame()` est faux et `IsMultiplayerGame()` vrai dès qu'une connexion existe. Tout ce que le jeu réserve au solo disparaît alors, chez l'hôte comme chez le client. Cet audit recense ces tests dans le code source du jeu (`SrcOrig`, environ 340 occurrences) et les classe. Il ne couvre pas le code natif (C++), invisible ; ce qui s'y cache ne se verra qu'en jeu.

Rappel : pendant la **création** d'une mission, l'hôte ferme son serveur (`UR_NetSpike.SuspendServer`) ; les tests faits à ce moment-là voient donc une partie solo. Ce sont ceux faits **pendant** la mission (serveur rouvert) qui posent problème.

## Déjà traité par le mod

| Comportement | Où (jeu) | Traitement |
|---|---|---|
| Création de la mission : aliens, cinématiques d'arrivée, objectifs, introduction | `X2TacticalGameRuleset` (2548, 2780), `XComParcelManager` (1963), `XComGameStateContext_TacticalGameRule` (375) | Serveur fermé pendant la création |
| Chances de toucher, lance de stase, suppression, capacité de l'ombre liée | `X2AbilityToHitCalc_StandardAim`, `_StasisLance`, `X2Effect_Suppression`, `X2Effect_SpawnShadowbindUnit` | Remplacements de classes `UR_…` |
| Caméra qui suit l'unité, sortie de couvert | `X2Action_CameraFollowUnit`, `X2Action_ExitCover` | Remplacements `UR_Action_…` |
| Capacités des unités apparues en cours de mission (filtre « disponible en multi ») | `X2TacticalGameRuleset` (877) | `UR_HostRuleset` |
| Piratage | `X2Action_Hack` | `UR_UIHackingScreen` |
| Perte de connexion, messages de déconnexion | `XComTacticalController` (2690, 2760, 2961, 3042), `XComMPTacticalController` | Gestion du mod (reconnexion, retour au menu) |

## À rétablir (perdu en co-op)

Fait le 2026-12-05 : S5, les succès (`UR_Achievements`, écouteurs du mod sur les mêmes événements que le suivi du jeu, chez l'hôte en session ; chaque succès débloqué l'est aussi chez les joueurs, sauf les deux comptés dans le profil de l'hôte : 500 tués, toutes les armes lourdes ; non rétablis : pirater un Sectopode, la meilleure récompense de piratage, ceux des DLC, les morts par voiture ou mine Claymore). S1 (copie de `CheckForTutorialMoments` dans `UR_TacticalController`, test élargi ; l'hôte vérifie aussi tous les soldats XCOM toutes les 2 s pendant le tour XCOM, ceux des clients étant sélectionnés chez eux), S2 (Archonte, Codex, Avatar, cocon : déjà copiés dans `UR_Visualizations` ; ajouté : le Roi Archonte du DLC), S3 (`UR_Effect_Suppression.SyncDescriptionValue` : en session, la valeur multi lue par la description vaut celle du solo), S4 (`UR_TurnStatusListener.AddSkyrangerButton`).


| # | Comportement solo perdu | Où (jeu) | Piste |
|---|---|---|---|
| S1 ✅ | **Fenêtres d'aide « première fois »** en mission, à la sélection d'une unité : Skirmisher, Reaper, Templier, aperçu des cibles, étourdi, liens, tir de pistage… (constaté par l'utilisateur pour le Skirmisher) | `XComTacticalController.CheckForTutorialMoments` (316) | Copie de la fonction sans le test, dans `UR_TacticalController` (hôte) ; la fenêtre passe par l'historique (`XComGameStateContext_TutorialBox`), donc le client la verrait aussi |
| S2 ✅ | **Visualisations de certaines capacités ennemies** : envol de l'Archonte (Blazing Pinions), Roi Archonte (DLC), bombe psi du Codex (Cyberus), faille dimensionnelle de l'Avatar, cocon de Chryssalide (le double qui apparaît) | `X2Ability_Archon` (420), `X2Ability_DLC_60ArchonKing` (299), `X2Ability_Cyberus` (867), `X2Ability_PsiWitch` (280), `X2Ability_ChryssalidCocoon` (151) | Copies des fonctions de visualisation sans le test (comme `UR_Visualizations`) ; seulement visuel, mais l'ennemi peut sembler se téléporter |
| S3 ✅ | Texte de la pénalité de suppression : la valeur du multi dans la description | `X2AbilityTag` (189) | Corriger le texte (le mod applique déjà la valeur solo) |
| S4 ✅ | Bouton « Évacuer » de l'interface de combat, **à la manette** seulement | `UITacticalHUD` (323) | Mineur ; à faire si on joue à la manette |

## À décider

| # | Comportement | Où | Remarque |
|---|---|---|---|
| D1 → S5 ✅ | **Succès Steam** désactivés en session | `X2AchievementTracker`, `X2HackRewardTemplateManager`, DLC | Rétablis (`UR_Achievements`, voir plus haut) |
| D2 | Le menu pause ne met plus le jeu en pause | `UIPauseMenu` (88) | Décidé : on garde (pas de pause en co-op) |
| D3 | Pendant le tour ennemi, la caméra peut défiler à la souris | `X2Camera_FollowMouseCursor` (150) | Plutôt un confort |
| D4 | Pendant les cinématiques, le compteur des missions minutées reste affiché | `XComPresentationLayer` (1375) | Décidé : on garde le comportement multi |

## `WorldInfo.NetMode` : mesuré, sans objet

Une soixantaine de tests du jeu portent sur `WorldInfo.NetMode` (narration, sauvegarde depuis le menu pause, caméras de mise en scène, messages, entrées…). Mesuré le 2026-12-05 (journal « Audit: », hôte et client, Avenger et mission) : `NetMode` reste `NM_Standalone` en session (la connexion du mod passe par le gestionnaire réseau du jeu, pas par celui du moteur) ; tous ces tests se comportent comme en solo. Seuls comptent `IsMultiplayerGame` / `IsSinglePlayerGame` (vrais dès qu'une connexion existe ; chez l'hôte, au début d'une mission, le serveur est encore fermé : solo).

## Sans objet

Écrans et règles du multijoueur classé (salon, escouades à points, minuteur de tour, statistiques en ligne, abandon), personnages réservés au multi, bilan de mission (`BattleData.IsMultiplayer()` : faux en co-op, la bataille est celle du solo), `X2TacticalMPGameRuleset` chez le client (il rejoue l'historique de l'hôte : ses phases de tour et son placement des unités ne servent pas).
