# Charger chez le client en même temps que l'hôte (étude, 2026-12-06)

Question de l'utilisateur : aujourd'hui le client attend que l'hôte ait fini de charger pour commencer son propre chargement (deux chargements à la suite, d'où le côté saccadé). Où pourrait-il charger en même temps, quitte à recevoir des ajustements ensuite ? Où est-ce impossible ? Étude seulement, rien n'est fait.

## Ce qui rend le client lent aujourd'hui

1. **Il attend la fin du chargement de l'hôte.** L'hôte ne partage qu'une fois sa carte prête (mission créée, Avenger affiché).
2. **Le serveur de l'hôte tombe pendant ses chargements.** En mission, la création d'une nouvelle mission échoue tant qu'une connexion existe (`IsSinglePlayerGame` faux) : l'hôte ferme son serveur pendant la création (`UR_NetSpike.SuspendServer`). Le retour à l'Avenger (`disconnect` puis `servertravel`) coupe aussi les connexions. Le client doit donc se reconnecter, par le menu principal.
3. **L'historique complet est gros.** Une campagne : environ 7 Mo, envoyés en 14 s (mesuré : 7 300 morceaux en 14 s), à chaque passage mission ↔ Avenger.
4. **Le client charge sa carte depuis cet historique** : `open <carte>` une fois l'historique reçu (`TryLoadSharedMission`, `TryLoadStrategy`).

## Par endroit

| Passage | Anticiper ? | Comment | Difficulté |
|---|---|---|---|
| **Avenger → mission** (mission de la campagne) | **Possible en partie** | La carte de la mission est connue avant le lancement : elle est tirée quand la mission apparaît sur le géoscape (`XComGameState_MissionSite.GeneratedMission.Plot.MapName`), et le client a déjà cet historique. Au « Prêt » de tous, le client ouvre cette carte (le plus long : le chargement des fichiers de la carte) pendant que l'hôte crée la mission ; il attend ensuite, carte chargée, l'historique de la mission (le découpage en parcelles, les unités : tirés par l'hôte pendant la création, aléatoires) avant de construire la bataille. Il faut retenir l'initialisation de la bataille chez le client jusqu'à l'arrivée de l'historique (aujourd'hui elle part au chargement de la carte). | Moyenne |
| **Mission → Avenger** | **Possible en partie** | La carte de l'Avenger est toujours la même (`Avenger_Root`). Le client l'ouvre dès la fin de la mission et attend l'historique de la campagne avant d'initialiser la couche stratégie (aujourd'hui `UR_HQGame` l'initialise au chargement). C'est l'idée de « l'Avenger vide qu'on remplit » : la carte vide d'abord, ses salles, son équipage et ses écrans une fois l'historique de l'hôte reçu. Il faut un état d'attente dans `UR_HQGame`, et que rien ne lise la campagne avant. | Moyenne à forte |
| **Premier Avenger (après Trouble-fête)** | Comme le précédent | La campagne stratégique n'existe pas avant la fin de la mission chez l'hôte (créée au retour), mais la carte de l'Avenger, si : même solution (carte d'abord, remplie ensuite). | Moyenne à forte |
| **Rester sur le bilan au lieu du menu** (point 1 du test 4) | Possible | Le client reste sur sa carte de mission et se reconnecte de là ; le risque : recevoir la campagne avec la carte de mission chargée (le moteur de mission lirait des états de campagne). Devient inutile si le passage mission → Avenger ci-dessus est fait (le client part tout de suite vers l'Avenger). | Moyenne |
| **Historique de 7 Mo** | **Possible** | Le client a déjà la campagne d'avant la mission : n'envoyer au retour que ce qui a changé (la mission et ses suites) au lieu de tout ; ou l'envoyer plus vite (le débit est réglé par `UR_HistorySender`, prudemment). | Moyenne (le delta), faible (le débit) |
| **Escarmouche / sauvegarde chargée par l'hôte** | **Impossible** | La mission ou la sauvegarde n'existe que chez l'hôte avant son chargement : rien à anticiper. | — |
| **Nouvelle campagne (introduction, Trouble-fête)** | **Impossible** pour la mission | La première mission est générée par l'hôte au lancement de la campagne. Seule la carte pourrait être connue tôt (comme Avenger → mission), mais l'introduction de l'hôte la précède de toute façon. | — |
| **Cinématiques et vidéos de l'hôte** | **Impossible** à accélérer | Le jeu de l'hôte ne fait plus tourner le réseau pendant une vidéo plein écran (mesuré) : rien ne part pendant ce temps. | — |
| **Écrans en jeu (géoscape, escouade, alertes)** | Déjà en direct | Pas de chargement : les changements arrivent par historiques partiels. | — |

## Ordre conseillé

1. Le débit de l'historique (rapide à essayer, gain sur chaque passage).
2. Avenger → mission avec la carte chargée d'avance (le cas le plus fréquent, et la carte est connue tôt).
3. Mission → Avenger avec la carte d'abord (rend inutile le point 1 du test 4).
4. L'historique en delta au retour.
