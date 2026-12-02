# Publier sur le Steam Workshop (version de test)

Publication en **« Amis uniquement »** depuis le compte Steam de l'auteur, avec ModBuddy (guide du SDK : *XCOM2 SDK QuickStart_FR.pdf*, « Mise en ligne sur Steam Workshop »).

Objet Workshop : **3849609568** (https://steamcommunity.com/sharedfiles/filedetails/?id=3849609568), créé le 2026-12-02.

## Publier (première fois ou mise à jour)

1. Commiter, puis compiler avec `build.cmd`. **ModBuddy ne recompile pas avant d'envoyer** (constaté à la première publication) : il envoie le dossier `XComGame\Mods\UnitedResistance` du SDK tel que la dernière compilation l'a laissé. Compilé sur un dépôt commité, l'identifiant de build est le commit seul.
2. Lancer ModBuddy **en administrateur, directement depuis son dossier** : `XCOM 2 War of the Chosen SDK\Binaries\Win32\ModBuddy\XCOM ModBuddy.exe`, clic droit → Exécuter en tant qu'administrateur (Steam ouvert et connecté). Lancé depuis Steam, Publish échoue avec « Could not obtain a publishing ID from Valve » (`Steam\logs\workshop_log.txt` : « Access Denied ») : problème connu du SDK WOTC.
3. Ouvrir `UnitedResistance.XCOM_sln`, **Tools → Publish**. Le résultat est dans `Steam\logs\workshop_log.txt` (« Upload finished … OK »).
4. ModBuddy met à jour le même objet grâce à `UnitedResistance/PublishedFileId.ID` (écrit à la première publication, commité). Le numéro est aussi dans le `.x2proj` (`<SteamPublishID>`), d'où la compilation l'écrit dans le `.XComMod`.
5. Première publication seulement : page du mod (Workshop → Vos fichiers), visibilité **Amis uniquement** (un premier envoi est caché), titre **United Resistance (WOTC Co-Op)**, coller la description ci-dessous. Le projet s'appelle `UnitedResistance` (ModBuddy cherche le mod dans un dossier de ce nom, sans espaces ni parenthèses), c'est donc le titre envoyé par défaut.

Après une mise à jour, l'ami redémarre Steam ou le jeu.

## À savoir

- Ne pas s'abonner à sa propre version : deux copies du mod actives entrent en conflit. L'hôte joue avec sa version compilée.
- Les deux boîtes du menu doivent afficher le même identifiant de build, sinon l'hôte refuse l'ami.

## Description Workshop (BBCode)

```
[h1]United Resistance - XCOM 2 WOTC co-op (TEST VERSION)[/h1]

[b]Work in progress, for testing with friends.[/b] Expect bugs. Free and open source:
https://github.com/VorpalFox/XCOM2-United-Resistance

Play XCOM 2: War of the Chosen tactical missions in co-op, 2 to 4 players. The host plays the
game normally (its rules, AI and randomness); the other players watch everything live and play
the soldiers the host gives them with the normal interface.

[h2]How to play[/h2]
[list]
[*]Everybody runs the [b]same version[/b] of the mod (shown in the box at the top right of the main menu).
[*]Host: HOST in the main menu box. Choose MODE: STEAM to let friends join with your Steam id (experimental), or keep the direct IP (port 7777 open, or a VPN such as Tailscale).
[*]Friends: JOIN, then the host's Steam id or IP.
[*]Host: start a skirmish or load a save. The mission is shared with the players by itself.
[*]Host: pause menu, Co-op: click a soldier to give it to the next player.
[*]The XCOM turn ends when every player pressed End turn.
[/list]

[h2]Limits[/h2]
[list]
[*]Tactical missions only (skirmish, saves). Campaign: not yet.
[*]No Steam invitations yet: join by Steam id or IP.
[*]Use the original 2K launcher (Original Mod Launcher) to enable the mod.
[/list]

Bugs: send both Launch.log files (Documents\My Games\XCOM2 War of the Chosen\XComGame\Logs), after quitting the game normally.
```
