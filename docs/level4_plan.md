# Niveau 4 : les clients agissent sur la campagne (étude et plan)

Suite du [niveau 3](level3_plan.md) (son étape 6, « actions de campagne pour les clients », devenue ce niveau). Au niveau 3, un client voit l'Avenger de l'hôte et ne touche qu'à **ses** soldats. Au niveau 4, il agit aussi sur la campagne **commune** : recherche, fabrication, installations, personnel, opérations, résistance.

## Ce qui change par rapport au niveau 3

Le niveau 3 envoie à l'hôte **l'état modifié** par le client (`UR_StrategyChanges` : un `XComGameState` copié tel quel), refusé si un objet a changé chez l'hôte depuis la version du client. Ça marche pour les soldats d'un joueur : personne d'autre n'y touche.

Pour la campagne, ça ne marche pas :

- **Tout passe par l'Avenger** (`XComGameState_HeadquartersXCom`) : ressources, file de fabrication, projets, personnel. L'hôte le modifie à chaque action, et le temps du géoscape le modifie en continu. Un état préparé par le client serait presque toujours refusé comme périmé, ou, s'il était accepté, écraserait ce que l'hôte vient de faire (ressources dépensées deux fois, projet perdu).
- **Les écrans soumettent aussi des « événements »** sans valeur de jeu (« Open Choose Research Event », « Policy Screen Init », « Trigger Event: Choose Facility ») : à ignorer chez le client, comme aujourd'hui.

**Décision proposée : des intentions, pas des états.** Le client envoie ce qu'il veut faire (« lancer la recherche `Tech_X` », « fabriquer 1 `Item_Y` », « construire `Facility_Z` dans la salle 7 ») ; l'hôte vérifie que c'est possible **maintenant** et l'exécute avec le code du jeu (le même que ses propres écrans), puis tout le monde reçoit le résultat avec l'historique. Avantages : les règles et les coûts du jeu s'appliquent tels quels, pas de conflit de version, un refus est clair (« plus assez de ressources », « déjà en cours »).

Chaque action demande donc : côté client, intercepter le geste de l'écran (comme `UR_UISquadSelect` intercepte le lancement) et envoyer l'intention ; côté hôte, une fonction qui refait ce que fait l'écran du jeu.

## Décisions (2026-12-04, avec l'utilisateur)

- **Droits** : décidés au fur et à mesure, action par action.
- **Exécution** : immédiate, dès que le droit est donné (une confirmation seulement si une action le demande vraiment).
- **Temps et missions** : en discussion, à partir du playtest du 2026-12-04 ([niveau 3, « Géoscape et temps »](level3_plan.md)).

## Questions de départ

1. **Qui a le droit de quoi ?** Proposition : un réglage de l'hôte par catégorie (recherche, fabrication, installations, personnel, opérations, résistance), désactivé par défaut. Ou bien tout ouvert, l'hôte gardant seulement le temps et les missions.
2. **Faut-il une validation par l'hôte** (fenêtre « Joueur 2 veut construire une Infirmerie : accepter / refuser ») ou une exécution directe ? Proposition : directe, avec une notification chez tous (« Joueur 2 a lancé la recherche Armure… »). La validation pourrait être une option pour les actions coûteuses.
3. **Le temps et les missions restent à l'hôte** : scanner, faire voler l'Avenger, lancer une mission. Proposition : oui (un seul temps, une seule escouade) ; au mieux, un client peut « proposer » une destination (ping sur le géoscape) sans la déclencher.

## Feuille de route proposée

Ordre : du plus simple et du moins conflictuel au plus délicat. Chaque étape : l'action, sa vérification chez l'hôte, la notification, un test automatique.

| # | Étape | Contenu | Points délicats |
|---|-------|---------|-----------------|
| 1 | **Socle des intentions** | Commande générique client → hôte (action, paramètres), réponse accepté/refusé avec la raison, notification « Joueur N a … » chez tous, réglage des droits par catégorie chez l'hôte (menu de session). Écrans du client : les commandes autorisées réactivées, les autres restent grisées (`UR_StrategyClientListener`). | Ne pas casser le blocage du niveau 3 ; refus lisible côté client |
| 2 | **Recherche** | Choisir le projet du labo (`UIChooseResearch`) ; aussi les projets du terrain d'essai (`UIChooseProject`) et l'interruption d'un projet. | Une seule recherche à la fois : le dernier choix gagne, notification |
| 3 | **Fabrication** | Fabriquer un objet (`UIInventory_BuildItems` : paiement + objet ajouté à l'inventaire), et vendre ou acheter au marché noir. | Ressources : l'hôte vérifie le coût au moment d'exécuter |
| 4 | **Installations** | Construire, améliorer, annuler (`UIChooseFacility`, `UIChooseUpgrade`, `UIFacilityUpgrade`), dégager une salle. | Énergie, ingénieurs, salle déjà prise |
| 5 | **Personnel** | Affecter ingénieurs, scientifiques et soldats aux emplacements (`UIStaffSlot` et listes de personnel) : salles, infirmerie, centre d'entraînement (réentraînement), guérison. | Un même membre du personnel demandé par deux joueurs ; soldats des autres joueurs |
| 6 | **Opérations secrètes** | Choisir une opération et y affecter des soldats, la lancer (`UICovertActions`). | Soldats de plusieurs joueurs dans une même opération |
| 7 | **Résistance** | Ordres de la résistance (cartes, `UIStrategyPolicy`), relations avec les factions. | Une seule fois par mois : qui décide |
| 8 | **Géoscape (propositions)** | Le client peut marquer un lieu ou une mission sur le géoscape (signal visible par l'hôte), sans faire voler l'Avenger ni lancer de scan. | Purement visuel ; l'hôte décide |

Plus tard, si besoin : la validation par l'hôte (question 2), un journal des actions de chacun, des droits par joueur.

## Risques

- **Volume** : chaque écran a sa logique (coûts, réductions, événements déclenchés). Refaire l'action côté hôte doit reprendre exactement le code de l'écran du jeu, écran par écran. Pour limiter les écarts : appeler les mêmes fonctions du jeu plutôt que les recopier, quand elles existent hors de l'écran.
- **Écrans ouverts chez les deux** : un écran du client montre un état qui change pendant qu'il le regarde (ressources, projet en cours) ; il faut le rafraîchir à chaque historique reçu, comme l'armurerie au niveau 3.
- **Événements et narration** : certaines actions déclenchent des dialogues ou des cinématiques chez l'hôte (première recherche, première installation) ; chez le client, à décider : rien, ou la même chose.
- **Mods de stratégie** (Long War, etc.) : des écrans remplacés par d'autres mods ne seraient pas interceptés. À signaler dans la fenêtre « contenu différent ».

## Avant de commencer

- Le niveau 3 testé en vrai (session de test en cours), puis entre deux PC via Steam.
- Tes réponses aux trois questions ci-dessus.
