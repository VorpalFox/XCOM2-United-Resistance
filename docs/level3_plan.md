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

## Plan proposé

| Étape | Contenu | Décision à la fin |
|---|---|---|
| **0. Avant** | Test avec un ami via Steam (mode Steam, DLC différents). Le niveau 2 doit marcher entre deux vrais PC avant d'aller plus loin. | — |
| **1. Spike (1 à 2 sessions)** | Au retour à l'Avenger, l'hôte envoie l'historique de la stratégie ; le client ouvre l'Avenger depuis cet historique, en **spectateur** : il peut se promener (armurerie, géoscape), toute soumission d'état est bloquée et notée dans le log. Mesures : l'Avenger se charge-t-il ? Qu'est-ce qui tente de modifier la partie tout seul (temps, événements, alertes) ? Combien de temps ? | Si ça charge et que ce qui bouge tout seul est maîtrisable : étape 2. Sinon : repli sur des écrans du mod au menu principal (liste de mes soldats, choix de promotion), bien plus limités. |
| **2. Mes soldats** | Les soumissions du client sur ses soldats (équipement, promotion, apparence) partent à l'hôte (`SendMergeGameState` ou notre propre commande), sont vérifiées, intégrées, rediffusées. Refus d'un état périmé. Test automatique : le client équipe et promeut un soldat. | — |
| **3. Escouade partagée** | Tous les joueurs voient l'écran d'escouade de l'hôte en direct et choisissent leurs soldats ; la mission part de l'Avenger pour tout le monde (plus de passage par le menu principal). | — |
| **4. Finitions** | Lecture seule des écrans de l'hôte chez les clients, indicateurs « l'hôte est dans tel écran », reconnexion pendant la stratégie. | — |

L'étape 1 décide de tout le reste : c'est elle qu'il faut faire en premier, avant d'écrire du code pour les étapes suivantes.

## Questions pour l'utilisateur

- Le périmètre (chacun ses soldats + escouade partagée, décisions à l'hôte) convient-il ?
- Les amis doivent-ils pouvoir agir sur la campagne pendant que l'hôte est dans un écran, ou seulement quand l'hôte est sur une vue « libre » (simplifie les conflits) ?
