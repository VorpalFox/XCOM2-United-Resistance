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

**Fin du niveau 3 (2026-12-06, décision de l'utilisateur)** : une version jouable de bout en bout. Il faut les liens entre soldats et le test Steam sur deux PC ; la personnalisation réactive passe au niveau 3.5.

- **Liens entre soldats** (`UR_SoldierBonds`, `UR_UISoldierBondConfirmScreen`) : le premier lien (« LIER LES SOLDATS ») se décide entre les joueurs des deux soldats. Deux soldats d'un même joueur : ce joueur confirme seul. Deux joueurs : chacun confirme, dans n'importe quel ordre, le lien se forme à la deuxième confirmation ; une fenêtre dit à chacun où on en est (en attente de l'autre, proposé par l'autre, formé). L'hôte garde les confirmations et forme le lien. Les niveaux suivants se forment par la formation au centre de rétablissement (emplacements de salle : à l'hôte), inchangés.
- **Bilan de fin de mission chez le client** : l'interface de combat (barre d'actions, drapeaux des unités, bandeau de tour) revenait sous le bilan ; elle est remasquée à chaque image tant que le bilan est affiché.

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
- ✅ **Cinématiques de première visite d'une salle** (ex. le labo) et autres moments narratifs (répliques des conseillers, vidéos) : joués chez le client avec l'hôte (2026-12-05, `UR_NarrativeSync`, voir ARCHITECTURE).

## Playtest du 2026-12-04 (retour de l'utilisateur, `TESTING.md` section 7)

Bilan : la boucle complète marche (mission avec un soldat donné au client, fin de mission, retour, après-mission, butins, Avenger, labo avec sa cinématique sans perte de connexion, recherche, ingénierie, construction, armurerie, commandement, recrutement, géoscape, escouade, mission suivante). Ce qu'il faut reprendre :

### Bugs

| # | Constat | Piste |
|---|---------|-------|
| B1 ✅ | **Bilan de mission** : le client peut appuyer sur « Continuer », ce qui cache seulement son bilan. | Le cacher ou le griser chez le client (l'hôte fait avancer tout le monde). |
| B2 🔶 | **Après-mission** : les promotions faites par l'hôte n'arrivent pas chez le client (son icône « promouvoir » reste). | Rafraîchir l'écran à chaque historique reçu. |
| B3 🔶 | **Après-mission** : en revenant de l'écran de promotion, tous les modèles 3D ont disparu (chez les deux). | À vérifier en solo sans le mod (bug du jeu ?). |
| B4 ✅ | **Butins** : vides chez le client (« No items recovered »), pleins chez l'hôte. | Les butins sont lus au moment de l'ouverture : chez le client, l'état n'est pas encore là, ou déjà vidé. |
| B5 ✅ | **Armurerie** : la ligne « AVENGER DE L'HÔTE : CONSULTATION SEULEMENT » apparaît deux fois, superposée. | Ne l'afficher que sur l'écran du dessus. |
| B6 ✅ | **Armurerie** : en passant d'un soldat à l'autre avec les flèches du bas, d'un soldat d'un autre joueur vers le sien, les boutons ont l'air actifs mais restent bloqués. | Réappliquer le grisage quand le soldat affiché change (vérifier aussi chez l'hôte : bug du jeu ?). |
| B7 ✅ | **Conflit d'équipement** : client puis hôte sur le même medikit : la liste de l'hôte ne se met pas à jour, les deux l'équipent (deux medikits équipés ; au déséquipement, le stock n'augmente pas : pas de duplication durable, mais un état faux). | Rafraîchir les écrans de l'hôte quand il applique un changement d'un client ; refuser chez l'hôte un objet qui n'est plus dans l'inventaire. |
| B8 🔶 | **Géoscape** : le client peut y aller seul, faire défiler le temps (horloges désynchronisées), lancer un scan (le temps défile chez lui, le scan ne progresse pas), cliquer un lieu (le client reste bloqué jusqu'au déplacement suivant de l'hôte). Les événements de l'hôte (enquêtes, mission qui apparaît, combat) n'apparaissent pas chez le client. | Voir « Géoscape et temps » : à décider. |
| B9 | Un soldat sans bras chez le client. | Probablement le client de test (pièces de DLC retirées, `UR_DlcParts`) : à confirmer avec un vrai joueur. |

Corrigés le 2026-12-04 : B1 (boutons du bilan retirés chez le client), B4 (l'hôte envoie les objets de son écran de butins : la liste de l'Avenger est vidée juste après l'ouverture), B5 (ligne sur l'écran du dessus seulement), B6 (commandes rendues en arrivant sur un soldat à soi), B7 (l'hôte rafraîchit ses écrans d'armurerie après un changement d'un client). B3 : cause probable trouvée, à revérifier en jeu : les écrans d'escouade, d'après-mission et de butins étaient remplacés pour tout le monde (`ModClassOverrides`), or le jeu les cherche par leur classe exacte (`IsInStack`, `GetScreen` : écran de promotion, liens, liste du personnel...) ; l'hôte garde maintenant les originaux, le client ouvre lui-même nos sous-classes. Le client peut aussi fermer l'écran des butins quand il veut.

### Réactivité (le défaut le plus fréquent)

Fait le 2026-12-05 (`UR_StrategyClientListener.RefreshOpenScreens`) : à chaque historique de l'hôte reçu (client) ou changement d'un client appliqué (hôte), les écrans ouverts sont reconstruits par leur propre fonction du jeu, la sélection de leur liste gardée : armurerie, après-mission (promotions de l'autre : B2), recherche et projets, ingénierie, stockage, recrues, listes du personnel, personnel des installations, ressources en haut. Personnalisation : un soldat d'un autre joueur, regardé en lecture seule, est rechargé avec son pion quand ce joueur le change (testé : l'hôte voit le renommage du client sans quitter) ; pas le soldat qu'on modifie soi-même (sa modification en cours est gardée). Testé : la caserne ouverte chez le client reconstruite au retour de sa promotion.

Constat d'origine :

Chez le client, un écran ouvert ne se met pas à jour quand l'hôte change quelque chose : recherche choisie, achat, construction, recrue, apparence d'un soldat. Il faut quitter et revenir. Pareil chez l'hôte pour un changement du client (apparence, équipement : d'où B7). À traiter en une fois : à chaque historique reçu (client) ou changement d'un client appliqué (hôte), rafraîchir l'écran ouvert (chaque écran a sa fonction de mise à jour ; à défaut, le fermer et le rouvrir).

### Qui contrôle quels soldats

Fait le 2026-12-05 (test `-FromAvenger`, à revoir en jeu) :
- **Noms en couleur** : dans toutes les listes de soldats, le nom dans la couleur de son joueur (`UR_UIPersonnel_SoldierListItem`, entrée de liste remplacée : sans risque, le jeu ne la cherche pas par sa classe).
- **L'hôte ne modifie plus les soldats des clients** : leur armurerie et leur personnalisation sont grisées chez lui (rendues en passant sur un des siens), comme chez le client pour ceux des autres. Le renvoi reste à l'hôte.
- **Renvoi d'un soldat** (décision du 2026-12-05) : réservé à son joueur. Chez le client, « Renvoyer » est actif sur ses soldats ; l'ordre du jeu (`FireStaff`) est intercepté et envoyé à l'hôte (`UR_StrategyChanges.CMD_DISMISS`), qui vérifie le joueur et renvoie le soldat. L'hôte ne peut pas renvoyer ceux des clients (leur armurerie est grisée chez lui).
- **Bouton « JOUEUR : … »** sur la fiche d'un soldat, chez l'hôte : donne le soldat au joueur suivant (`UR_Ownership.CyclePlannedOwner`). Le bouton « SOLDATS CO-OP » de l'écran d'escouade reste pour l'instant.
- **Places d'escouade par joueur** (`UR_Ownership.SquadSlotOwner`, réparties comme ci-dessous) : chacun retire et choisit les soldats de ses places, parmi ses soldats ; les places des autres sont verrouillées et estompées, leurs soldats grisés dans la liste de choix. Le choix du client part à l'hôte (`UR_StrategyChanges.CMD_SQUAD_SLOT`), qui vérifie place et soldat puis l'applique sur son écran.

Décisions d'origine :

- **Liste des soldats** (armurerie, caserne) : le nom de chaque soldat dans la couleur de son joueur. Plus tard, pour deux joueurs seulement : deux colonnes.
- **L'hôte ne modifie plus les soldats des clients** (armurerie, escouade, promotions, renvoi), comme les clients pour les siens. Le renvoi d'un soldat : à son joueur ?
- **Attribuer un soldat depuis sa fiche** : un bouton avant « Renvoyer » qui le donne au joueur suivant. Remplacerait le bouton « SOLDATS CO-OP » de l'écran d'escouade.
- **Escouade : des places par joueur.** Les places de l'escouade sont réparties entre les joueurs présents, l'hôte d'abord, puis chaque client, au plus juste (4 places, 2 joueurs : hôte, hôte, client 1, client 1 ; 3 joueurs : hôte, hôte, client 1, client 2 ; 5 places, 3 joueurs : hôte, hôte, client 1, client 1, client 2). Chacun retire et choisit les soldats de **ses** places, parmi **ses** soldats (les autres absents de la liste de choix, ou grisés). Calcul : chaque joueur reçoit `places / joueurs` places, les `places % joueurs` restantes vont aux premiers (l'hôte d'abord).

### Géoscape et temps

Fait le 2026-12-05 (`UR_PostMission`, étape `STAGE_GEOSCAPE`) : le géoscape est celui de l'hôte. Le client y entre et en sort avec l'hôte ; seul, il en est ressorti (« Réservé à l'hôte ») ; son temps reste en pause (`XGGeoscape.m_fTimeScale`), l'horloge affichée est celle de l'hôte (`CMD_GEOSCAPE_TIME`, toutes les 0,5 s quand elle change) ; les lieux de la carte ne répondent plus à sa souris. Reste : les fenêtres de l'hôte sur le géoscape (mission trouvée, enquête, combat) chez le client ; vérifier en jeu le défilement de l'horloge (la sauvegarde de test est à la mission finale : le jeu n'y fait pas avancer le temps) et le vol de l'Avenger.

**Le temps attend tout le monde (décidé et fait le 2026-12-05, `UR_GeoscapeSync`)** : sur le géoscape, le temps de l'hôte reste en pause tant qu'un joueur présent sur son Avenger n'y est pas (« TEMPS EN PAUSE, EN ATTENTE DE : … » chez l'hôte) ; chaque client voit « REJOINDRE LE GÉOSCAPE » (ou prend le chemin habituel, permis tant que l'hôte y est) et rejoint quand il a fini ; « FORCER » chez l'hôte emmène les joueurs manquants et laisse le temps courir ; un joueur qui ressort remet le temps en pause. Le client n'est plus emmené d'office (sauf « Forcer »).

**Plan du géoscape (2026-12-05)** : ce qu'il reste pour que le client vive le géoscape de l'hôte.

| # | Étape | Contenu |
|---|-------|---------|
| G1 ✅ | **Alertes de l'hôte** | Presque toutes les fenêtres du géoscape (mission trouvée, demande de la résistance, recherche terminée, installation construite, événement…) sont un même écran, `UIAlert`, construit à partir d'un nom d'alerte et d'un jeu de propriétés (`DynamicPropertySet` : noms, nombres, textes). L'hôte l'envoie quand il ouvre une alerte ; le client ouvre la même, en lecture seule (ses boutons d'action grisés, il peut la fermer), et elle se ferme chez lui quand l'hôte ferme la sienne. |
| G2 ✅ | **Fenêtres de mission** | Quand l'hôte ouvre une mission sur la carte (`UIMission_*` : guérilla, conseil, retaliation…), la même fenêtre chez le client, en lecture seule, fermée avec celle de l'hôte ; le lancement mène à l'écran d'escouade (déjà partagé). |
| G3 🔶 | **Mouvement** | Le vol de l'Avenger et la progression d'un scan chez le client : aujourd'hui son temps est en pause, il voit l'Avenger arriver d'un coup à destination. À étudier : envoyer la position et la progression, ou laisser son géoscape avancer en « visuel seulement ». |
| G4 🔶 | **Autres écrans du géoscape** | Ceux qui ne sont pas des `UIAlert` (rapport de la résistance en fin de mois, opérations ADVENT, cinématiques des Élus…) : recenser en jeu, puis traiter comme G1 ou G2. |
| G5 | **Vérification en jeu** | Horloge qui défile, scan, vol, alertes, mission lancée depuis le géoscape. |

G3 fait (2026-12-05, à vérifier en jeu) : l'hôte envoie 4 fois par seconde la place et le cap de ses aéronefs en vol (Avenger, Skyranger, OVNI : le jeu ne les déplace que si le temps tourne, `XComStrategyMap.UpdateMovers`) ; le client les y fait glisser (`UR_GeoscapeSync`). Le test ne fait pas voler l'Avenger (à l'arrivée, le jeu enchaîne ses écrans). Progression d'un scan : calculée par le jeu à partir de la fin du scan (dans l'historique) et de l'heure, celle de l'hôte chez le client ; les boutons de scan, autrefois cachés chez le client, restent affichés (leur jauge) mais ne répondent plus à la souris. À vérifier en jeu.

G4 en partie (2026-12-05) : les écrans de fin de mois (opérations ADVENT, événements des Élus et des factions, ordres de la résistance, récapitulatif des récompenses), la montée en niveau d'un Élu, un fragment d'Élu récupéré et la fenêtre d'une faction s'ouvrent chez le client avec l'hôte (`UR_AlertSync.HostScreenParams` : la même fonction du jeu, mêmes paramètres) et se ferment avec lui ; testé : opérations ADVENT.

À recenser au prochain playtest (un ou deux mois de jeu sur le géoscape, noter ce qui s'affiche chez l'hôte et pas chez le client). Candidats connus : rapport de fin de mois (résistance, ordres), opérations ADVENT (événements sombres), rapports d'opération secrète, marché noir, écrans des factions, embuscades et apparitions des Élus ; dialogues et cinématiques du géoscape (Bradford, Central, Élus) ; la caméra de l'hôte (aller sur un lieu) ; l'affichage du géoscape (ressources, objectifs, événements à venir, projet Avatar) qui ne se met peut-être à jour qu'au rafraîchissement.

Ordre : G1 (le plus visible : les alertes arrivent sans cesse), G2, G5 (un playtest), puis G3 et G4 selon ce que le playtest montre.

Proposition d'origine :

Constat : le géoscape n'est pas partagé du tout (voir B8). Proposition : le temps et le géoscape appartiennent à l'hôte ; le client voit le géoscape de l'hôte quand l'hôte y est (comme l'écran d'escouade), en lecture seule : pas de scan, pas de déplacement, pas de défilement du temps, l'horloge de l'hôte ; les fenêtres de l'hôte (mission trouvée, enquête, combat) affichées chez lui, sans action. Le client ne va plus seul sur le géoscape (ou y va en lecture seule, l'horloge figée sur celle de l'hôte). Le niveau 4 pourra ensuite lui permettre de proposer une destination.

**Bilan de mission chez le client** (2026-12-05) : il s'affichait au bout d'un délai fixe, une seconde avant la cinématique de fin. Maintenant l'hôte prévient quand son bilan s'affiche (`UR_HostSync.CheckSummaryShown`, commande `UR_Summary`) et le client affiche le sien à ce moment ; le délai (45 s) ne sert plus que de secours.

### Fluidité et confort (plus tard)

- Les passages mission → Avenger et Avenger → mission font passer le client par le menu principal : à supprimer (charger directement).
- Au lancement d'une mission : chez le client, pas de vol ni d'écran de confirmation, les animations d'attente rechargées.
- Les butins : un écran en lecture seule, que le client pourrait fermer quand il veut, sans attendre l'hôte.
- Les cinématiques de première visite d'une salle ne se jouent pas chez le client ; les discussions de l'équipage (aléatoires) diffèrent entre les deux : à synchroniser si possible.
- Les boutons du bas de l'écran d'escouade (fabrication, « rendre dispo ») restent accessibles au client, mais ce qu'ils ouvrent est grisé : acceptable.
## Playtest du 2026-12-05 (retour de l'utilisateur, `TESTING.md` section 7, « Retour de test 2 »)

Bilan : fin de mission, butins, cinématique du labo, temps du géoscape qui attend, escouade par places : bons. Ce qu'il faut reprendre :

### Bugs

| # | Constat | Piste |
|---|---------|-------|
| C1 ✅ | **Après-mission** : l'hôte peut promouvoir tous les soldats, pas seulement les siens. | Griser chez l'hôte les entrées de l'après-mission des soldats des clients (comme l'armurerie). |
| C2 ✅ | **Butins** : le client ne peut pas appuyer sur « Continuer » (on avait dit : il le ferme quand il veut). | Le bouton est grisé par la règle générale du client : l'exclure. |
| C3 ✅ | **Avenger** : les raccourcis vers les salles en bas (recherche, ingénierie…) ne répondent pas chez le client. | Navigation : les exclure de la règle générale. |
| C4 ✅ | **Réactivité** : après une recherche choisie par l'hôte, la liste suit chez le client mais pas la barre du bas (recherche en cours, alerte orange) tant qu'il ne sort pas. | Appeler les fonctions de rafraîchissement du jeu (barre de raccourcis, en-têtes), comme un clic invisible : laisser le jeu remettre ses valeurs. Chercher l'équivalent pour les autres écrans. |
| C5 ✅ | **Armurerie** : la liste « Voir un soldat » n'a pas la couleur du joueur. | Cette liste utilise une autre entrée (`UIPersonnel_SoldierListItemDetailed` ?) : la remplacer aussi. |
| C6 ✅ | **Escouade** : pas de couleur des joueurs sur les soldats de l'escouade. | Nom en couleur dans `UISquadSelect_ListItem`. |
| C7 ✅ | **Escouade** : le jeu remplit les places du client avec les meilleurs soldats, pas les siens. | À l'ouverture chez l'hôte : place d'un joueur occupée par un soldat d'un autre → un soldat de ce joueur (le meilleur disponible) ou vide. |
| C8 ✅ | **Escouade** : le bouton Retour du client le ramène à l'Avenger (l'hôte reste sur l'écran d'escouade). | Retirer Retour chez le client. |
| C9 ✅ | **Géoscape** : le client peut cliquer la salle ou le raccourci du géoscape : l'animation se joue puis il revient à l'Avenger. | Voir « Géoscape, nouvelle règle ». |
| C10 ✅ | **Géoscape** : l'hôte qui attend les joueurs peut cliquer un lieu : le vol démarre puis se bloque. | Caduc avec la nouvelle règle (plus d'attente), sinon bloquer la carte pendant l'attente. |
| C11 ✅ | **Alertes** : chez le client, boutons pas grisés ; « Enquêter » ne fait rien ; « Nouvelle recherche » ne fait rien (il devrait mener au labo). | Par alerte : bouton à effet seulement local (aller au labo) → le laisser agir ; bouton à conséquence → retiré, et un bouton « Fermer » qui ferme juste la fenêtre. |
| C12 ✅ | **Alertes manquantes chez le client** : 2e « recherche terminée », « nouvel objet disponible ». | À chercher : ouvertes hors du géoscape, ou en file pendant une autre ? |
| C13 ✅ | Une fenêtre d'événement est arrivée peu après la sortie du géoscape, temps arrêté. | Vérifier qu'aucun temps ne tourne en cachette. |
| C14 | **Après-mission** : modèles 3D disparus après une promotion (B3). | Pas revu chez l'hôte à ce playtest (correct) ; à surveiller aux prochains tests. |
| C15 | Bras manquant chez le client seulement (B9). | Client de test (pièces de DLC retirées) : probablement pas un bug réel. |

### Géoscape, nouvelle règle (décidée le 2026-12-05)

L'Avenger et le géoscape sont trop liés (allers-retours constants) pour forcer tout le monde à y être ensemble. Proposition : les clients peuvent aller au géoscape quand ils veulent, sans rien pouvoir y faire ni faire tourner le temps ; l'hôte y agit librement ; en haut, à la place du bouton « Rejoindre », un message « <joueur> est sur le géoscape ». Les fenêtres de l'hôte arrivent aux clients où qu'ils soient. L'attente de tous les joueurs, « Rejoindre » et « Forcer » disparaissent.

**Règle des fenêtres superposées** (décidée le 2026-12-05 : alertes, butins…) : chez le client, l'ouverture suit l'hôte, la fermeture est libre.

Fait le 2026-12-05 (test `-FromAvenger` : hôte 57/0, client 82/0) : C1 à C11 et la nouvelle règle du géoscape. C3 : en quittant le labo, le jeu demande d'abord à la salle s'il faut interrompre (`CheckForInterrupt`, qui enregistre son rappel dans un état : bloqué chez le client) ; chez le client, les raccourcis vont directement à la salle. C5 : la liste utilise bien notre entrée colorée (vérifié par le test) ; la couleur elle-même reste à voir en jeu. C11 : les alertes qui ne font qu'emmener quelque part (recherche, objet, projet, installation, amélioration, salle déblayée, formation, entraînement psi terminés) gardent leur action, par le rappel du jeu ; les autres alertes à deux boutons perdent leur action, l'autre bouton devient « FERMER ». Pas encore vu en jeu.

**« Prêt » et C12, C13** (2026-12-05, test : hôte 59/0, client 85/0) : sur l'écran d'escouade, un bouton « PRÊT » pour chacun à la place du lancement (`UR_SquadReady`), une ligne « PRÊTS : … - EN ATTENTE DE : … » ; quand l'hôte et tous les joueurs sur son Avenger sont prêts, l'écran de l'hôte lance la mission (ses vérifications habituelles ; sinon le « prêt » de l'hôte est retiré) et les clients suivent l'hôte au géoscape (drapeau de l'étape, `UR_PostMission`). C12 : l'hôte envoyait les fenêtres empilées du haut vers le bas (le haut de la pile est l'indice 0) : chez le client, « nouvel objet disponible » finissait sous l'alerte suivante et se fermait sans être vu ; ordre corrigé ; le rapport de recherche (un écran, pas une alerte) est aussi partagé. C13 : pas de temps caché : le temps avait tourné 2,6 s (le client entré puis ressorti du géoscape), la fenêtre de faction arrivée 30 s plus tard venait de là ; plus d'attente avec la nouvelle règle.

Ordre décidé : C1 à C8, puis le nouveau géoscape et les alertes (C9 à C11), puis « Prêt » ; ensuite C12, C13, puis la cinématique de classe (détail).

### Améliorations

- **Prêt pour la mission** : sur l'écran d'escouade, un bouton « Prêt » pour chacun à la place du lancement ; quand tous sont prêts, la mission part pour tout le monde, et les clients suivent l'hôte (géoscape, vol). La confirmation finale reste à l'hôte.
- **Donner un soldat** : le bouton « JOUEUR : … » n'apparaît que chez l'hôte (fiche du soldat) ; le joueur l'a cherché depuis l'escouade (« Modifier ») et chez le client. Décidé : chacun donne **ses** soldats depuis leur fiche, l'hôte n'a pas plus de droits ; les soldats d'un client déconnecté reviennent à l'hôte (déjà le cas : un identifiant absent de la session vaut l'hôte).
- **Fin de mission chez le client** : cacher l'interface de combat avec le bilan (comme chez l'hôte) ; enchaînement menu → Avenger → après-mission peu fluide (déjà au chantier fluidité).
- ✅ **Cinématique de classe** au premier passage de grade de chaque classe (2026-12-05) : un écran de l'hôte (`UISoldierIntroCinematic`, le soldat en paramètre, sa classe lue chez le client), partagé comme les écrans de fin de mois (`UR_AlertSync`). Test : jouée chez le client.
- **Début de mission** : l'animation des objectifs chez l'hôte semble retarder l'envoi de la mission au client, et le client ne l'a pas. Plus tard.

## Playtest 3 (2026-12-05, `TESTING.md` section 7, « Retour de test 3 »)

Fait le jour même (test `-FromAvenger` : hôte 59/0, client 88/0) :
- **Fenêtres du client** (bloquant : un rapport de recherche impossible à fermer) : l'hôte ne ferme plus les fenêtres du client ; chaque fenêtre de l'hôte qui n'est pas une alerte reçoit un bouton « FERMER » (son propre bouton dépendait de la barre de navigation de l'Avenger, absente au géoscape).
- **Promotions non partagées** : la cinématique de classe et les fenêtres « soldat promu / nouvelle classe / formation terminée » ne concernent que le joueur qui promeut (chacun voit les siennes).
- **Horloge du client** : redessinée quand l'heure de l'hôte arrive (le jeu ne la redessine que si son temps tourne).
- **Liste des soldats** : en plus de la couleur du nom (qui ne s'affichait pas), le nom du joueur en couleur en haut à droite de chaque entrée.
- **Grille des salles** rafraîchie quand l'autre côté construit.

À faire plus tard :
- ✅ **Liens entre soldats** (2026-12-06) : voir plus bas.
- **Personnalisation réactive** : ne marche pas encore ; passée au niveau 3.5 (décision du 2026-12-06).
- **Fin de mission chez le client** : l'interface de combat reste sous le bilan (✅ 2026-12-06, voir plus bas) ; le passage par le menu entre mission et Avenger, dans les deux sens (chantier fluidité, prioritaire selon l'utilisateur).

**Règle des fenêtres (2026-12-05, après le test 3 bis)** : l'**ouverture** d'une fenêtre suit l'hôte par défaut (exceptions au cas par cas : promotions), la **fermeture** n'est jamais partagée : chacun ferme la sienne. Les fenêtres superposées du jeu (`UR_StrategyClientListener.IsOverlayScreen` : alertes, butins, rapport de recherche, faction, fin de mois, Élus, ordres de la résistance) gardent chez le client leurs propres boutons et ont toutes un bouton « FERMER » en haut, sous la ligne « Avenger de l'hôte » (en bas, il n'était pas vu : deux fenêtres de faction bloquaient le client). L'écran des butins ne se ferme plus avec celui de l'hôte. « Donner le soldat » : une entrée « JOUEUR : … » en dernière ligne de la fiche du soldat (après « Renvoyer » : le jeu reconnaît ses entrées à leur place ; avant, elle aurait déclenché le renvoi).

**Transferts Avenger ↔ mission** (2026-12-05, option 1 choisie par l'utilisateur) : le serveur de l'hôte tombe pendant la création d'une mission et au retour à l'Avenger, donc le client repasse par le menu principal pour se reconnecter (tout le chemin existant). Il ne le voit plus : un écran noir « EN ROUTE VERS LA MISSION AVEC L'HÔTE » / « RETOUR EN COURS AVEC L'HÔTE » (`UR_UITransfer`) le recouvre jusqu'au chargement suivant. Il disparaît si la reconnexion échoue, si l'hôte est lui-même sur son menu principal (fin d'escarmouche : commande `UR_HostPlace` envoyée à chaque accueil), ou après 4 minutes. Testé : `-FromAvenger` (les deux sens, hôte 59/0, client 92/0) et `-MissionEnd` (l'hôte au menu : l'écran s'efface, le menu apparaît). Plus tard, si l'écran noir paraît trop brut : un visuel proche des écrans du Skyranger.

**Test 4 (2026-12-05)** : corrigé le jour même (test `-FromAvenger` : hôte 59/0, client 95/0).
- **Liste des soldats** : le champ du nom ignore les couleurs, et la liste est affichée sur un plan en 3D où rien de ce que le mod ajoute (texte, carré) n'apparaît (vérifié sur des captures). Trouvé ensuite par essais sur captures : le fond de la ligne s'appelle `bg` dans le symbole Flash et accepte une couleur (`setColor`) ; le fond de chaque ligne est teinté de la couleur du joueur, mêlée au fond sombre (30 %), le texte reste lisible (vu en pleine couleur sur une capture ; la teinte mêlée reste à voir à l'œil). Le champ du nom, lui, n'a pas été trouvé.
- **Donner un soldat** : une fenêtre « Donner <soldat> à : » avec un bouton par autre joueur et « Annuler » (`UR_UIGiveSoldier`).
- **Écran des objets** : son « Continuer » n'est plus grisé chez le client (le grisage de l'après-mission dessous restait). Le bouton « FERMER » des fenêtres est maintenant sur l'interface 2D (Avenger ou géoscape), toujours visible : sur les écrans en 3D (objets, rapport de recherche), il ne se voyait pas.
- **Géoscape** : les icônes de mission de la barre du géoscape (`UIStrategyMap_MissionIcon`) ne répondent plus chez le client (un clic y lançait un vol, bloqué, et la carte restait en mode vol : icônes encore affichées à l'Avenger).

À faire : rester sur le bilan de fin de mission jusqu'au chargement de l'Avenger (sans repasser par le menu) : voir le journal.

**Test 5 (2026-12-06)** : la teinte des listes validée par l'utilisateur. Corrigé : légende des couleurs en haut à droite des listes de soldats (sur l'interface 2D de l'Avenger) ; ligne « prêts / en attente » en haut à droite de l'écran d'escouade, sur un fond (en bas, elle passait derrière les soldats) ; écran de transfert agrandi (il ne couvrait pas tout l'écran) ; **départ du Skyranger chez le client** : nouvelle étape `STAGE_DEPARTURE` (l'écran d'escouade de l'hôte, lancé, encore là pendant l'animation) : le client joue la même animation (l'événement de la scène `PreM_GoToDeparture`, sans les états de l'hôte) et ne rejoint le géoscape qu'à la fin (avant, il y arrivait tout de suite et attendait) ; au géoscape, « EN ATTENTE DU LANCEMENT DE LA MISSION PAR L'HÔTE » chez le client (la confirmation est à l'hôte). Reste pour le niveau 3 : les bugs du géoscape (à détailler par l'utilisateur).

**Géoscape, bug du test 5 (2026-12-06)** : un clic du client sur un lieu (ici une caisse de ravitaillement) choisissait une destination ; les états du vol étaient bloqués, mais le jeu passait sa carte en mode vol (`XComGameState_HeadquartersXCom.OnTakeOff` : lieux cachés, caméra sur l'Avenger) et seul un atterrissage, qui ne venait jamais, l'en sortait : client bloqué. Maintenant le choix de destination refusé (`UR_StrategyClientRuleset.CancelTravel`) remet la carte en mode normal juste après (`UR_GeoscapeSync.ClientTick`), avec « Réservé à l'hôte ». Testé : un lieu choisi chez le client sur le géoscape de l'hôte, pas de vol, carte normale (hôte 59/0, client 96/0).

