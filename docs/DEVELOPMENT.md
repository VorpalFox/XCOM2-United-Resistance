# Développement : outils, chemins et tests

Notes pratiques pour développer et tester United Resistance. Structure du code : [ARCHITECTURE.md](ARCHITECTURE.md).

## Outils

| Outil | Usage |
|---|---|
| **XCOM 2 War of the Chosen SDK** (Steam > Outils) | Sources du jeu (`Development/SrcOrig`), compilateur, éditeur |
| **X2ModBuildCommon** v1.2.1 (copié dans `.scripts/`) | Compilation en ligne de commande, sans ModBuddy |
| **X2WOTCCommunityHighlander** | Pas utilisé pour l'instant. Sources gardées pour référence (`reference/`) |
| **Sandboxie-Plus** | Lancer une 2e instance du jeu sur le même PC |
| **UE Explorer** | Inutile : les sources du jeu sont fournies avec le SDK |

## Chemins

- Jeu (XCOM 2 + WOTC) : `C:\Program Files (x86)\Steam\steamapps\common\XCOM 2` (WOTC dans `XCom2-WarOfTheChosen\`)
- SDK WOTC : `C:\Program Files (x86)\Steam\steamapps\common\XCOM 2 War of the Chosen SDK` (sources : `Development/SrcOrig/`)
- SDK vanilla : `C:\Program Files (x86)\Steam\steamapps\common\XCOM 2 SDK` (pour comparer)
- Mod déployé par le build : `…\XCom2-WarOfTheChosen\XComGame\Mods\UnitedResistance\`
- Ancien mod (Workshop 792693587) : copié dans `reference/old_mod/`
- Community Highlander : `reference/X2WOTCCommunityHighlander/` (clone GitHub, commit 1cba26f du 2026-11-06)
- Logs : `Documents\My Games\XCOM2 War of the Chosen\XComGame\Logs\Launch.log`
- Instances Sandboxie, une boîte par client (`XCOM`, `XCOM2`, `XCOM3`) : `C:\Sandbox\<utilisateur>\<boîte>\user\current\Documents\My Games\XCOM2 War of the Chosen\XComGame\` (logs et config)

## Compiler

`build.cmd` (ou `build.cmd debug`), ou la tâche « Build » de VS Code (Ctrl+Shift+B, chemins dans `.vscode/settings.json`). Le build :
1. copie les sources du SDK (`SrcOrig` → `Src`) et y ajoute celles du mod ;
2. compile tous les packages (environ 2 min la première fois, ~25 s ensuite) ;
3. déploie le mod dans le dossier `Mods` du jeu.

Les 8 avertissements restants viennent des DLC du jeu, pas du mod. Pour vérifier que le mod est chargé : `UnitedResistance: Mod loaded` dans `Launch.log`.

## Tester en jeu

- **Launcher 2K** : le mod n'apparaît que dans l'« Original Mod Launcher », pas dans le « New mod launcher ». À corriger.
- **Options de lancement** : `-allowconsole -log`. La fenêtre ouverte au démarrage est le log, en lecture seule.
- **Console** : `ConsoleKey=Tilde` dans `XComInput.ini`, soit `ù` sur un clavier AZERTY (grande console) et `*` (une ligne).
- **Logs réseau** : le jeu les masque. Dans `Documents\My Games\XCOM2 War of the Chosen\XComGame\Config\XComEngine.ini`, commenter les lignes `Suppress=XCom_Net`, `XCom_NetDebug`, `XCom_Online`, `DevNet` et `DevOnline`. Sur la machine de dev, elles portent le préfixe `;UnitedResistance-dev`, avec une sauvegarde `.bak-before-unsuppress`. Une config de mod est lue trop tard pour ce réglage.
- **Deux instances sur un PC** : le jeu refuse une 2e instance, même avec `-nosteam`. Sandboxie-Plus la lance (bac à sable `XCOM`, sans Steam). Pour un 3e et un 4e jeu, d'autres boîtes (`XCOM2`, `XCOM3`, mêmes réglages). Chaque boîte a sa propre config, donc son propre identifiant de joueur. Ligne de commande : `-allowconsole -log -review -noRedscreens -LANGUAGE=FRA` (le launcher ajoute la langue tout seul, pas Sandboxie). La fenêtre « Récupération de fichier » de Sandboxie peut être ignorée.
- **Adresse IP** : toujours entre guillemets, `URJoin "192.168.1.20"`. Sans guillemets, la console ne garde que ce qui précède le premier point.
- **Log complet** : le jeu ne l'écrit entièrement qu'en le quittant normalement.
- **Analyse** : tout le mod écrit sur le canal `UnitedResistance` ; chercher aussi `ScriptWarning` et `Error`.

## Test automatique

`tools/autotest.ps1` joue une session co-op complète sans intervention (hôte + client sur ce PC) et affiche les résultats : voir [TESTING.md](TESTING.md).

## Travailler depuis un autre PC (sans le SDK)

Le code est écrit sur un PC sans le SDK, puis compilé et testé sur la machine de dev avec deux commandes, à la racine du dépôt :

- `remote_build.cmd [branche] [debug]` : met la branche à jour (`fetch`, `switch` si elle est donnée, `pull`), compile, puis pousse le log sur la branche `results` (dossier `build/`).
- `remote_test.cmd [branche]` : met la branche à jour, compile si ce commit ne l'a pas encore été, lance les tests listés dans `tools/remote_test_args.txt` (une ligne par lancement : les arguments de `autotest.ps1`, `standard` pour aucun), puis pousse sur `results` (dossier `test/`) la sortie de chaque lancement et les lignes utiles des `Launch.log` de l'hôte et des clients Sandboxie (canal `UnitedResistance`, `ScriptWarning`, erreurs).

Les résultats sont commités sur `results` sans toucher à la copie de travail ni à la branche courante (index temporaire, `git commit-tree`) : la branche de travail ne contient pas de logs. Pour les lire depuis l'autre PC : `git fetch origin results` puis `git show origin/results:test/test_info.txt`.

## Démarche suivie

1. ✅ Récupérer l'ancien mod (sources `.uc` incluses, avec une copie modifiée du package `XComGame` vanilla).
2. ✅ Cartographier l'ancien mod → [old_mod_analysis.md](old_mod_analysis.md). Conclusion : on garde les techniques, on change d'architecture.
3. ✅ Étudier le multijoueur de WOTC → [wotc_mp_internals.md](wotc_mp_internals.md).
4. ✅ (partiel) Tests réels : IP directe sur un PC (2 instances). Reste : entre deux PC.
5. ✅ Spike technique → [spike2_plan.md](spike2_plan.md).
6. 🚧 Prototype niveau 1 → [proto1_client_ui_plan.md](proto1_client_ui_plan.md).
7. Puis : stabilité, désynchronisations, niveau 2.
