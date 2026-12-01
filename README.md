# United Resistance — co-op pour XCOM 2 WOTC

![IM2AG](https://img.shields.io/badge/IM2AG-Seal%20of%20Quality-blue)
[![Last commit](https://img.shields.io/github/last-commit/VorpalFox/XCOM2-United-Resistance)](https://github.com/VorpalFox/XCOM2-United-Resistance/commits/main)
[![License: MIT](https://img.shields.io/github/license/VorpalFox/XCOM2-United-Resistance)](LICENSE)
[![XCOM 2: War of the Chosen](https://img.shields.io/badge/XCOM%202-War%20of%20the%20Chosen-1f6f8b)](https://store.steampowered.com/app/593380/XCOM_2_War_of_the_Chosen/)
![UnrealScript](https://img.shields.io/badge/language-UnrealScript-orange)

Mod gratuit et open source pour **XCOM 2: War of the Chosen** qui permet de jouer les missions tactiques **en coopération**.

Le nom rappelle les factions de la Résistance qui s'allient dans WOTC. Le projet reprend l'idée du mod **« XCOM 2: Tactical Co-Op »**, qui ne fonctionne plus sur la version actuelle du jeu ni sur WOTC. Ses auteurs, injoignables aujourd'hui, sont crédités ci-dessous.

> ⚠️ **En développement.** Pas encore jouable par le grand public : les tests se font aujourd'hui avec la console du jeu.

---

## Objectif

Deux joueurs (plus, à terme) contrôlent ensemble l'escouade XCOM pendant une mission tactique.

| Niveau | Contenu | Statut |
|---|---|---|
| **1** | Co-op sur une mission isolée (Escarmouche, Challenge) | 🚧 En cours |
| **2** | Co-op lancé depuis une campagne : l'hôte gère l'Avenger, l'invité rejoint pour les missions | Prévu |
| **3** | Co-op stratégique complet (deux joueurs sur l'Avenger) | ❌ Hors périmètre |

## Comment ça marche

- **L'hôte fait autorité.** Il joue la mission normalement, avec les règles, l'IA et l'aléatoire du jeu.
- **L'invité rejoint la mission comme on charge une sauvegarde** : il reçoit l'historique de la partie de l'hôte, puis chaque nouvelle action, qu'il voit jouer en temps réel.
- **Les actions de l'invité passent par l'hôte** : l'invité utilise l'interface normale, son clic est envoyé à l'hôte, qui le vérifie et l'exécute.
- Uniquement du **UnrealScript** et la couche réseau du multijoueur du jeu : pas de code natif, pas de dépendance à d'autres mods.

Détails techniques complets : **[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)**.

## État actuel

| Étape | Statut |
|---|---|
| Connexion IP directe entre deux jeux | ✅ |
| L'invité charge la mission de l'hôte | ✅ |
| L'invité voit en direct tout ce qui se passe chez l'hôte (actions, tour ennemi) | ✅ |
| L'invité agit avec l'interface normale (déplacement, tir, capacités) | ✅ Déplacement, capacités, changement de soldat |
| Fin de tour, piratage et autres cas particuliers | 🚧 Fin de tour corrigée, à retester |
| Chaque joueur contrôle ses propres soldats | À faire |
| Tour XCOM simultané pour les deux joueurs | À faire |
| Lancement sans console (menus) | À faire |

Historique détaillé : [docs/JOURNAL.md](docs/JOURNAL.md).

---

## Compiler et installer

Prérequis : XCOM 2 + War of the Chosen, et le **XCOM 2 War of the Chosen SDK** (Steam > Bibliothèque > Outils).

1. Vérifier les chemins du SDK et du jeu dans `build.cmd`.
2. Lancer `build.cmd`. Le mod est compilé et déployé dans `…\XCom2-WarOfTheChosen\XComGame\Mods\UnitedResistance\`.
3. Activer **United Resistance (WOTC Co-Op)** dans l'« Original Mod Launcher » de 2K.
4. Lancer le jeu avec les options `-allowconsole -log`.

Outils, chemins et astuces de test (deux instances sur un PC, logs réseau…) : [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## Tester une mission en co-op

1. **Hôte** : lancer une Escarmouche, puis dans la console (`ù` sur AZERTY) : `URHost`.
2. **Invité** : au menu principal, `URJoin "adresse.ip.de.l.hote"` (sans adresse : `127.0.0.1`).
3. **Hôte** : `URShare`. L'invité charge la mission et affiche `[UR] Synchronized with the host` dans sa console.
4. L'invité joue avec la souris, comme en solo.

## Commandes console

| Commande | Effet |
|---|---|
| `URHost [port]` | Héberge : écoute sur le port (7777 par défaut) |
| `URJoin ["adresse"] [port]` | Rejoint un hôte. L'adresse **entre guillemets** ; sans adresse : `127.0.0.1` |
| `URShare` | (Hôte, en mission) Envoie la mission à l'invité, qui la charge |
| `URStatus` | Écrit l'état des connexions dans le log |
| `URLeave` | Coupe la connexion |
| `URSend "texte"` | (Debug) Envoie un message à l'autre jeu |
| `URPing` | (Debug) Mesure le temps aller-retour |
| `URReplay` | (Debug, invité en mission) Relance à la main le mode replay |
| `URUnits` | (Debug, en mission) Liste les soldats XCOM numérotés, avec leur case et leurs points d'action |
| `URMove n dx dy` | (Debug, invité) Demande à l'hôte de déplacer le soldat n de dx, dy cases |
| `URForward 0/1` | (Debug, invité) 1 (défaut) : les actions de l'interface partent chez l'hôte. 0 : elles sont seulement journalisées |
| `URClientGame "classe"` | (Debug, invité) Classe de jeu de la mission partagée. Défaut : `XComGame.XComMPTacticalGame`, la seule qui fonctionne |

Tout est écrit dans `Launch.log` (canal `UnitedResistance`). Les messages importants s'affichent aussi dans la console, préfixés `[UR]`.

## Documentation

| Document | Contenu |
|---|---|
| [ARCHITECTURE.md](docs/ARCHITECTURE.md) | Structure complète du mod : fichiers, classes, protocole réseau, flux, règles |
| [DEVELOPMENT.md](docs/DEVELOPMENT.md) | Outils, chemins, compilation, méthode de test |
| [JOURNAL.md](docs/JOURNAL.md) | Journal d'avancement |
| [old_mod_analysis.md](docs/old_mod_analysis.md) | Analyse de l'ancien mod Tactical Co-Op |
| [wotc_mp_internals.md](docs/wotc_mp_internals.md) | Fonctionnement du multijoueur de WOTC |
| [spike2_plan.md](docs/spike2_plan.md) | Spike technique : mission partagée |
| [proto1_client_ui_plan.md](docs/proto1_client_ui_plan.md) | Prototype : l'invité joue avec l'interface normale |

---

## Crédits

- Auteurs du mod original **XCOM 2: Tactical Co-Op** : idée et première implémentation.
- Firaxis Games : XCOM 2 et son SDK.
- [X2ModBuildCommon](https://github.com/X2CommunityCore/X2ModBuildCommon) (X2CommunityCore) : outil de build.
- Communauté X2WOTCCommunityHighlander.

## Licence

[MIT](LICENSE) : libre d'utiliser, modifier et republier le code, en gardant la mention de l'auteur et de la licence.

XCOM 2 et ses contenus appartiennent à Firaxis Games et 2K ; ce dépôt ne contient que le code du mod. X2ModBuildCommon (`.scripts/X2ModBuildCommon/`) garde sa propre licence MIT.
