# Prototype niveau 1, chantier 1 : jouer avec l'interface normale côté client (plan)

Objectif : le client sélectionne ses soldats, vise et utilise ses capacités avec l'interface normale du jeu. Ses actions sont **envoyées à l'hôte** au lieu d'être exécutées localement. L'hôte vérifie et exécute, et le résultat revient par l'historique partiel (spike 2b).

## 1. Comment l'interface tactique lance une action

Sources : `UITacticalHUD_AbilityContainer.uc`, `XComTacticalController.uc`, `XComTacticalInput.uc`, `XComGameStateContext_Ability.uc`, `X2GameRuleset.uc`.

- **Capacité** (tir, grenade, grappin, overwatch...) : `UITacticalHUD_AbilityContainer.ConfirmAbility` récupère l'`AvailableAction`, l'index de la cible, les positions visées, le `TargetingMethod` et un éventuel chemin. Il appelle ensuite `XComGameStateContext_Ability.static.ActivateAbility(...)`, qui construit un `XComGameStateContext_Ability` et le passe à `Ruleset.LatentSubmitGameStateContext(...)`.
- **Déplacement** : `XComTacticalController.PerformPath` appelle `GameStateMoveUnitSingle`, puis `GameStateMoveUnit`. Ce dernier construit un `XComGameStateContext_Ability` (capacité de mouvement, `InputContext.MovementPaths`) et le soumet au ruleset.
- **Raccourcis clavier et interactions** (portes, objets...) : `XComTacticalInput` appelle aussi `ActivateAbility`.
- **Bilan** : toutes les actions du joueur finissent en **contexte soumis au ruleset**, par `SubmitGameStateContext`, `SubmitGameStateContexts` ou `LatentSubmitGameStateContext`. C'est **le point d'interception unique**.

Ce que l'interface vérifie, et qui fonctionne déjà côté client puisque son historique est à jour :
- `Visualizer_SelectUnit` : unité vivante, non cosmétique, non paniquée, et `TACTICALRULES.AllowVisualizerSelection()`.
- Le joueur local : `XGPlayer` associe le contrôleur local au joueur XCOM si ce joueur n'est pas « distant ». Une partie solo n'a pas d'identifiant réseau, donc **le client considère le joueur XCOM comme le sien**. C'est ce qu'on veut.
- Les actions disponibles : `TACTICALRULES.GetGameRulesCache_Unit`, calculées à partir de l'historique.
- Le mode replay ne bloque presque rien dans l'interface. Seul l'**état d'entrée** `Multiplayer_Inactive` bloque les clics. On peut le remplacer par `ActiveUnit_Moving`.

## 2. Approche

**Côté client**, le client charge la mission avec la classe de jeu JcJ standard (`XComMPTacticalGame`), et on remplace son ruleset :
- ~~`UR_ClientTacticalGame extends XComMPTacticalGame`~~ : **abandonné après test**. `XComGameInfo.SetGameType` n'accepte qu'une liste fixe de classes de jeu, la nôtre retombait sur le jeu solo (`XComTacticalGame`), sans replay ni synchro ;
- à la place : `ModClassOverrides` remplace `X2TacticalMPGameRuleset` par `UR_ClientRuleset` (`Config/XComEngine.ini`). Sans effet sur le JcJ normal, puisque l'interception ne s'active que pour un client United Resistance ;
- `UR_ClientRuleset extends X2TacticalMPGameRuleset`. On garde le replay JcJ pour visualiser ce qui arrive de l'hôte, et on surcharge :
  - `SubmitGameStateContext`, `SubmitGameStateContexts` et `LatentSubmitGameStateContext` : un contexte d'action du joueur part chez l'hôte, rien n'est exécuté localement. Les autres contextes sont journalisés pour les découvrir, puis ignorés ;
  - l'état d'entrée : on revient à `ActiveUnit_Moving` après le démarrage du replay.
- Le client charge la mission avec `?game=XComGame.XComMPTacticalGame`.

**Transport** : on n'utilise pas le `SendGameStateContext` natif, qui est prévu pour le lockstep jamais livré. On envoie une **remote command `UR_Action`** avec l'essentiel de l'`InputContext` :
- capacité (ObjectID et nom du template), unité source ;
- cible principale (ObjectID), multi-cibles ;
- positions visées (vecteurs, arrondis) ;
- chemin et points de passage (cases).

**Côté hôte**, `UR_HostActions` :
1. retrouve la capacité et l'`AvailableAction` actuelle avec `GetGameRulesCache_Unit` (comme le 2c) ;
2. vérifie que c'est une unité XCOM (et plus tard **la propriété**, chantier 2), que `AvailableCode == 'AA_Success'`, et que la cible fait partie des `AvailableTargets` ;
3. appelle `ActivateAbility(Action, TargetIndex, TargetLocations, none, PathTiles, WaypointTiles)`. **L'hôte reconstruit lui-même le contexte** : il ne fait pas confiance à celui du client, ni à sa graine aléatoire ;
4. répond `UR_ActionResult` (OK, ou la raison du refus). Le client peut afficher un message ou un son en cas de refus.

**Fin de tour** : le bouton « Fin de tour » soumet un `XComGameStateContext_TacticalGameRule`. On l'intercepte et on le transforme en `UR_EndTurnRequest`. Le vrai tour simultané à deux, c'est le chantier 3.

## 3. Risques

- **Capacités en plusieurs étapes** : piratage (écran de choix de la récompense), certaines capacités Templier ou Chosen, liens de soldats. Elles soumettent un deuxième contexte, ou un `ChangeContainer` depuis l'interface. Il faudra les découvrir grâce au journal des contextes interceptés.
- **`TargetingMethod`** : certaines capacités calculent des cibles supplémentaires côté interface (`GetAdditionalTargets`). L'hôte n'a pas de méthode de ciblage. Il faudra transmettre ces cibles, ou recalculer.
- **Interface sur un historique en retard** : pendant que le client rejoue, l'historique est positionné sur une frame passée (`SetCurrentHistoryIndex`). Une action lancée à ce moment pourrait être refusée par l'hôte, ce qui est acceptable.
- **Retour visuel** : un délai d'environ 1 à 2 s entre le clic et l'animation (spike 2b). Il faudra au moins un retour immédiat côté client (son, chemin confirmé).
- **`LatentSubmitGameStateContext` est `native`** : il faut vérifier qu'une surcharge en script est bien appelée. Sinon, on intercepte plus en amont (`ActivateAbility` est statique et ne peut pas être surchargée) ou plus en aval.

## 4. Découpage

| Étape | Contenu | Test |
|---|---|---|
| **1a+1b** (fusionnées) | Client avec `UR_ClientRuleset`, interface interactive (entrée forcée pendant le replay). Chaque action de capacité ou de déplacement part chez l'hôte, qui la valide et l'exécute. Le reste est journalisé | Le client déplace, tire, utilise ses capacités ; l'action se joue sur les deux écrans. 1er essai : pas de synchro (classe de jeu ignorée), corrigé ; 2e essai : entrée bloquée par le replay, corrigé ; 3e essai : actions OK, changement de soldat et fin de tour KO (joueur contrôlé pas XCOM), corrigé ; 4e essai : capacités OK, mais entrée coincée en ciblage (pas d'aperçu de déplacement, pas de sélection au clic) et fin de tour sans effet, corrigé par un contrôleur du mod ; 5e essai : déplacements, capacités et changement de soldat OK, mais le remplacement du contrôleur ne s'appliquait pas (classe JcJ `XComMPTacticalController`) : fin de tour KO, corrigé par `UR_MPTacticalController` ; caméra du client sur les ennemis corrigée (`UR_Action_CameraFollowUnit`), à retester |
| **1c** | Fin de tour et cas particuliers trouvés en 1a/1b (piratage, etc.) | Un tour complet joué par le client |

## 5. Notes

- 1a et 1b fusionnées : séparer ne servait à rien, l'hôte refuse proprement ce qu'il ne sait pas faire. `URForward 0` permet de revenir au mode « journal seulement ».
- Plus tard : une **« ombre »** (montrer la case survolée ou le chemin prévu par l'autre joueur). Le survol est local (`XComPathingPawn`) et ne passe pas par le ruleset : il faudra l'envoyer avec nos propres remote commands.
