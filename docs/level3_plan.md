# Niveau 3 : la couche stratégie à plusieurs (étude et plan)

Étude du 2026-12-03, à valider avec l'utilisateur avant de commencer.

## Ce que le niveau 3 apporterait

Aujourd'hui (niveau 2), les amis attendent au menu principal pendant que l'hôte gère l'Avenger ; ils ne voient que les missions. Le niveau 3 les met sur l'Avenger avec l'hôte. Proposition de périmètre, du plus utile au moins utile :

1. **Chacun gère ses soldats** : équipement, promotions, apparence, des soldats qui lui sont attribués.
2. **Écran d'escouade partagé** : tout le monde voit l'escouade se former et choisit ses soldats (remplace la version légère du niveau 2 : « SOLDATS CO-OP » chez l'hôte, « Vos soldats » dans la boîte du menu).
3. **Suivre l'hôte** : voir l'Avenger et le géoscape pendant que l'hôte décide (recherche, construction, scans, ordres de la résistance).

Les décisions de la campagne (recherche, construction, géoscape, finances) restent à l'hôte : les partager multiplierait les conflits pour un gain discutable. Le point 3 en lecture seule vient presque gratuitement avec les points 1 et 2 (voir plus bas).

## Constats dans le code du jeu

- **Le client peut probablement charger l'Avenger depuis l'historique reçu.** Au démarrage de la stratégie (`XGStrategy`, état `Initing`), un historique de plus d'un état mène au chemin du chargement de sauvegarde (`LoadGame`) : la partie est reconstruite depuis l'historique en mémoire, comme le client tactique aujourd'hui. Pas encore essayé.
- **Les écrans de la stratégie modifient la partie sans action nommée.** En tactique, une action du client est un contexte de capacité que l'hôte rejoue (`UR_Actions`). En stratégie, les écrans créent un état de jeu « fourre-tout » (`XComGameStateContext_ChangeContainer`) et le soumettent directement (`` `GAMERULES.SubmitGameState``) : 84 écrans le font (armurerie, promotions, personnalisation…). Impossible de rejouer chaque écran à la main.
- **Le réseau du jeu sait envoyer un état de jeu isolé** : `SendGameState` / `SendMergeGameState` (et `SendGameStateContext`), reçus par `OnReceiveGameState` / `OnReceiveMergeGameState`. Le salon JcJ s'en sert pour échanger les escouades (`UIMPShell_Lobby`, `UIMPShell_SquadCostPanel_RemotePlayer`).

D'où l'architecture proposée, symétrique du tactique : le client fait tourner l'Avenger sur sa copie de l'historique, avec l'interface normale du jeu ; ses soumissions d'états sont interceptées (remplacement du ruleset de la stratégie chez le client, comme `UR_ClientRuleset` en tactique) et envoyées à l'hôte, qui vérifie qu'elles ne touchent que ce que le client a le droit de modifier (ses soldats, leurs objets) puis les intègre à sa partie ; l'hôte diffuse ensuite l'historique partiel à tous, comme pendant une mission.

## Risques

- **La stratégie tourne aussi chez le client** : temps du géoscape, événements, fenêtres d'alerte, sauvegardes automatiques, narration. Il faut la figer (comme le ruleset JcJ ne fait pas jouer l'IA chez le client tactique). Inconnu : ce qui se déclenche tout seul au chargement de l'Avenger.
- **Conflits** : l'inventaire de l'Avenger est commun (équiper un soldat retire l'objet du stock). Deux joueurs qui équipent en même temps modifient le même objet. Règle à prévoir : l'hôte refuse un état construit sur une version périmée ; le client le refait.
- **Vérification des états reçus** : un état « fourre-tout » peut toucher n'importe quel objet. La liste de ce qu'un client a le droit de modifier doit être stricte, sinon un bug chez lui corrompt la campagne de l'hôte.
- **Temps de chargement** : l'historique d'une campagne avancée fait plusieurs Mo (7,3 Mo mesurés, 24 s avec `UR_HistorySender`) ; à envoyer à chaque retour à l'Avenger, ou une fois puis en partiel.
- **Écrans réservés à l'hôte** : chez le client, les écrans de décision (recherche, construction, géoscape) doivent être en lecture seule ou fermés.

## Décisions (2026-12-03, avec l'utilisateur)

- Objectif : chacun gère ses soldats ; tous partagent le même Avenger ; des actions de campagne pour les clients viendront plus tard.
- Escouade : tout le monde voit toute l'escouade (6 soldats au plus), chacun ne modifie que ses soldats (plutôt que deux escouades séparées).
- **Une sauvegarde doit rester jouable sans le mod** (un joueur qui le désinstalle continue en solo). Un objet d'état du mod la rendrait illisible : sa classe serait introuvable, et elle reste dans les anciennes images de l'historique même après `RemoveStateObject`. Un « convertisseur » devrait reconstruire tout l'historique : faisable en théorie, mais risqué. Les données du mod vont donc dans des données du jeu de base : valeurs d'unité sur les soldats (étape 3). À vérifier : charger une sauvegarde co-op avec le mod désactivé.
- Chez le client, toute modification est d'abord **bloquée à la source** (filet de sécurité), puis les boutons d'action sont **retirés ou grisés écran par écran** pour montrer ce qu'il ne peut pas faire ; ils seront remis à mesure que des actions seront permises.

## Feuille de route

| # | Étape | État |
|---|---|---|
| 1 | **Avenger identique chez le client, toute modification bloquée.** Au retour à l'Avenger, l'hôte envoie l'historique de la stratégie ; le client ouvre l'Avenger depuis cet historique ; toute soumission d'état chez lui est interceptée, refusée (« réservé à l'hôte ») et notée dans le log ; il reçoit ensuite les changements de l'hôte (historiques partiels). Mesures : chargement, temps, ce qui se déclenche tout seul (temps du géoscape, événements, alertes), écrans qui ne se rafraîchissent pas. | ✅ 2026-12-03 (test `-FromAvenger`) : Avenger identique, 1 à 2 modifications automatiques bloquées au chargement, changements de l'hôte reçus, retour au menu puis mission quand l'hôte part. Pas encore mesuré : temps du géoscape qui défile chez le client, écrans ouverts qui ne se rafraîchissent pas. |
| 2 | **Boutons d'action retirés ou grisés chez le client**, sur tous les écrans de la stratégie. | ✅ 2026-12-03 : règle générale (tout bouton, entrée de liste, emplacement, carte grisés ou désactivés ; scans cachés), sauf la navigation et la fermeture des fenêtres ; vérifié par le test sur la recherche, l'armurerie, la construction, la fabrication, le stockage, les opérations secrètes, les ordres de la résistance, le géoscape et une fenêtre de mission. À voir à l'œil : les écrans d'installation (personnel, améliorations), le rendu général. |
| 3 | **Attribution des soldats enregistrée dans la campagne** : l'identifiant du joueur de chaque soldat, en valeurs d'unité du jeu sur le soldat (pas d'objet d'état du mod, voir Décisions ; sauvegardé avec la campagne, reçu par les clients avec l'historique), remplace la répartition prévue pour la session (`PlannedUnitIDs` / `PlannedOwners`). | ✅ 2026-12-03 (test `-FromAvenger`) : plan enregistré sur les soldats après l'écran d'escouade, reçu par le client avec l'historique, toujours là au retour de mission. Pas encore vérifié : charger une sauvegarde co-op avec le mod désactivé. |
| 4 | **Armurerie : chacun gère ses soldats** (équipement, promotions, apparence). Les soumissions du client sur ses soldats partent à l'hôte (`SendMergeGameState` ou commande du mod), sont vérifiées, intégrées et rediffusées ; un état construit sur une version périmée est refusé. | ✅ 2026-12-04 : modifications des soldats du joueur (équipement, promotions, implants, améliorations et personnalisation) envoyées à l'hôte (`SendGameState`), vérifiées (seulement ses soldats, leurs objets, l'inventaire de l'Avenger avec eux ; rien de changé depuis la version de départ ; nouveaux objets seulement avec des ObjectIDs que l'hôte n'a pas donnés), appliquées et rediffusées. Testé : renommer, équiper, promotion, version périmée refusée, soldat de l'hôte refusé. « Renvoyer » reste à l'hôte. |
| 5 | **Escouade partagée** : tous voient l'écran d'escouade de l'hôte en direct, chacun modifie ses soldats ; la mission part de l'Avenger pour tout le monde. | ✅ 2026-12-04 : les clients voient l'écran d'escouade de l'hôte en direct (`UR_UISquadSelect`), mêmes mission et escouade ; leurs soldats : équipement et armurerie (envoyés à l'hôte), pas de retrait ; le reste et le lancement à l'hôte. Au lancement, les clients passent par le menu puis reçoivent la mission (comme avant). Non testé : un client qui équipe un soldat pendant que l'hôte est sur cet écran. |
| 6 | **Actions de campagne pour les clients** (plus tard). | Devenue le [niveau 4](level4_plan.md). |

Avant l'usage réel : le test avec un ami via Steam (mode Steam, DLC différents).

**Vu en test manuel (2026-12-04), à reprendre plus tard** :
- ✅ **Écran de retour de mission et écran des butins** partagés (2026-12-04, `UR_PostMission`).
- **Cinématiques de première visite d'une salle** (ex. le labo) : ne se jouent pas chez le client.
