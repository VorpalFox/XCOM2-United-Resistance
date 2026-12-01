# Spike, étape 2 : mission partagée (plan)

Objectif : vérifier qu'un client peut **voir** une mission tactique jouée par l'hôte, puis lui **demander une action**.

## 1. Ce que fait le JcJ de base

Sources : `UIMPShell_Lobby.uc`, `X2TacticalMPGameRuleset.uc`, `XComMPReplayMgr.uc`, `XComTacticalGRI.uc`.

**Dans le lobby (menu) :**
1. L'hôte construit l'état de départ de la partie (`SetupStartState`).
2. Le client demande l'historique avec `RequestHistory`. L'hôte l'envoie avec `SendHistory`, et l'historique du client est remplacé nativement.
3. Au lancement, l'hôte envoie `NotifyLoadingMap`. Le client lui envoie son escouade avec `SendGameState`.
4. L'hôte complète l'état de départ, puis envoie `SendPartialHistory`. Le client confirme avec `HistoryConfirmed`.
5. **Chacun charge la carte de son côté** avec `open <Plot>?game=XComGame.XComMPTacticalGame`. Il n'y a pas de « voyage réseau » Unreal : la connexion du `XComGameStateNetworkManager` est rattachée au moteur et survit au changement de carte.

**En mission :**
- Au chargement de la carte, `XComTacticalGRI.InitBattle` choisit :
  - s'il y a un état de départ en haut de l'historique, `StartNewGame` (état `CreateTacticalGame`) ;
  - sinon, `LoadGame` (état `LoadTacticalGame`, le même chemin que le chargement d'une sauvegarde : tout est reconstruit depuis l'historique).
- Le ruleset JcJ (`X2TacticalMPGameRuleset`) fonctionne en **tours alternés** :
  - Le joueur actif joue, puis envoie `SendPartialHistory` à la fin de son tour.
  - Le joueur passif est en **mode replay** (`XComMPReplayMgr`, état `PlayingReplay`). À chaque tick, si l'historique a grandi (des frames reçues du réseau), il visualise les nouvelles frames.
  - Quand on reçoit un historique, `ReceiveHistory` renvoie tout seul `HistoryReceived`.
- Synchronisations : `LatentWaitingForPlayerSync` (point de synchro natif) au démarrage et entre les tours.
- Il n'y a pas d'IA ennemie en JcJ. Les deux machines créent la partie chacune de leur côté, à partir du même état de départ et des mêmes graines aléatoires.

**L'ancien mod** reprenait ce schéma : les deux machines créaient la partie, avec un ruleset copié et un replay chez le joueur inactif.

## 2. Approche retenue pour nous : « le client rejoint une partie en cours »

Plutôt que de faire créer la partie aux deux machines, ce qui suppose que la génération des ennemis donne exactement le même résultat des deux côtés, **le client charge la partie de l'hôte comme on charge une sauvegarde** :

1. L'hôte lance une mission **normalement**, en solo : Escarmouche (Skirmish) ou n'importe quelle mission. Il garde le ruleset solo, l'IA ennemie et tout le reste.
2. En mission, l'hôte fait `URHost`. Le client, au menu, fait `URJoin`.
3. Le client demande la partie. L'hôte envoie **tout son historique** (`SendHistory`), puis la commande de carte (`BattleData.m_strMapCommand`).
4. Le client ouvre la même carte, mais avec la classe de jeu JcJ (`?game=XComGame.XComMPTacticalGame`), pour avoir le ruleset JcJ et son gestionnaire de replay. Comme l'historique n'a pas d'état de départ en haut, `InitBattle` passe par **`LoadGame`** et la carte est reconstruite depuis l'historique, comme pour une sauvegarde.
5. Le client se met en **replay permanent** (`ReplayMgr.ResumeReplay()`). Il ne crée jamais d'état lui-même : `AddNewStatesAllowed()` est faux en replay.
6. L'hôte envoie un **historique partiel après chaque action**, et pas seulement en fin de tour. Le client le visualise en direct.
7. **Action du client :** le client envoie `UR_MoveUnit` (identifiant de l'unité et case visée) par remote command. L'hôte construit lui-même le mouvement, le joue, puis l'historique partiel part chez le client.

Avantages :
- l'hôte est la **seule autorité** : pas de désynchronisation de génération, et l'IA ne tourne qu'une fois ;
- c'est le même mécanisme qu'un **chargement de sauvegarde**, déjà robuste ;
- ça donne gratuitement la **reconnexion** et le **rejoindre en cours de partie** ;
- l'hôte n'a besoin d'aucun ruleset copié : on ajoute seulement un « émetteur » à côté.

Risques à vérifier par le test :
- **La carte du client est-elle identique ?** Les parcelles sont choisies à la création. Au chargement, elles sont relues depuis `BattleData.MapData`, comme pour une sauvegarde.
- **Le ruleset JcJ accepte-t-il de charger une partie solo ?** Il attend un `XComGameState_BattleDataMP`, alors qu'une partie solo a un `XComGameState_BattleData`. Plan B : garder la classe de jeu solo et passer nous-mêmes en replay.
- **Envoyer l'historique partiel pendant que l'hôte joue :** il faut attendre que le ruleset de l'hôte n'ait plus d'état en construction.
- **L'interface du client** reste en `Multiplayer_Inactive` : il voit, mais il ne peut pas cliquer. Pour l'étape 2, l'action passe par la console. L'interface viendra ensuite.

## 3. Découpage

| Étape | Contenu | Test |
|---|---|---|
| **2a** ✅ | `URShare` (hôte en mission) : envoie l'historique complet et la commande de carte. Le client charge la carte en mode replay. | Le client voit la même carte et les mêmes unités. **Validé le 2026-11-30.** |
| **2b** ✅ | L'hôte envoie automatiquement un historique partiel après chaque action. Le client le rejoue. | L'hôte déplace un soldat, le client le voit bouger |
| **2c** ✅ | `URMove <unité> <x> <y> <z>` côté client, exécuté par l'hôte | Le client fait bouger un soldat |

## 4. Résultats

- **2a (2026-11-30)** : OK. Les risques « carte identique » et « ruleset JcJ sur une partie solo » sont levés : pas d'erreur de script, le ruleset passe en `PerformingReplay` et le replay démarre. La demande de chargement (remote command) arrive avant la fin de l'historique : les deux canaux ne sont pas ordonnés entre eux, il faut toujours attendre les deux.
- **2b (2026-11-30)** : OK. Toutes les actions sont retransmises, y compris le tour ennemi. Délai perçu d'environ 2 s, confirmation en 0,3 à 0,9 s. À optimiser plus tard : envoyer dès que l'état est soumis plutôt qu'après 0,25 s de stabilité, et mesurer où passe le reste du délai. À la déconnexion du client, l'hôte retournait au menu (repli `OnNotifyConnectionClosed_NoDelegates` du gestionnaire réseau, actif quand personne n'écoute). Corrigé en écoutant `NotifyConnectionClosed`.
- **2c (2026-11-30)** : OK. Demande de mouvement du client exécutée par l'hôte avec les mêmes contrôles que le jeu : tour, points d'action (`AA_CannotAfford_ActionPoints`), case atteignable. Correctif de déconnexion vérifié : l'hôte reste en mission. `PlayerController.ClientMessage` n'apparaît pas dans la console de XCOM, il faut écrire avec `ViewportConsole.OutputTextLine`.

**Conclusion du spike** : l'architecture « hôte qui fait autorité, client qui charge l'historique comme une sauvegarde et reste en replay » fonctionne de bout en bout.
