# Publier sur le Steam Workshop (version de test)

But : publier le mod en **« Amis uniquement »** pour qu'un ami n'ait qu'à s'abonner, et le mettre à jour après chaque correction. La publication se fait depuis le compte Steam de l'auteur, avec ModBuddy (le SDK). Source : *XCOM2 SDK QuickStart_FR.pdf*, section « Mise en ligne sur Steam Workshop ».

## 1. Une seule fois : avant la première publication

1. **Accord du Workshop** : dans Steam, Communauté → Workshop → Vos fichiers → *Consulter la convention*, et l'accepter. Sans ça, l'envoi échoue.
2. **ModBuddy** : Steam → Bibliothèque → Outils → *XCOM 2 War of the Chosen SDK* → Jouer. Au premier lancement, vérifier les chemins (Tools → Options, voir le guide du SDK).
3. Ouvrir la solution `UnitedResistance.XCOM_sln` (à la racine du dépôt).
4. Vérifier que le dépôt est **commité** (`git status` propre) : l'identifiant de build envoyé sera alors le commit seul (`f9b9938`), sinon il porte la date (`f9b9938-20261202-1530`). Les deux marchent, mais un identifiant de commit permet de savoir exactement quel code tourne chez l'ami.

## 2. Publier

1. Dans ModBuddy : **Tools → Publish**. ModBuddy compile le mod (même script que `build.cmd`, identifiant de build compris) puis l'envoie ; la fenêtre de sortie montre la compilation et l'envoi.
2. La première fois, ModBuddy crée l'objet Workshop et écrit son numéro dans `UnitedResistance/UnitedResistance.x2proj` (`<SteamPublishID>`) et dans le fichier `.XComMod` du mod. **Commiter `UnitedResistance.x2proj`** : c'est grâce à ce numéro que les publications suivantes mettent à jour le même objet au lieu d'en créer un nouveau.
3. Ouvrir la page du mod sur le Workshop (Steam → Communauté → Workshop → Vos fichiers). Un premier envoi est **caché** par défaut :
   - **Visibilité** : choisir **Amis uniquement** (ou laisser *Caché* et donner le lien à l'ami) ;
   - **Description** : coller le texte de la section 5 (modifiable ensuite sur la page, les publications suivantes ne l'écrasent pas forcément : vérifier) ;
   - l'image d'aperçu vient de `UnitedResistance/ModPreview.jpg`.

## 3. Mettre à jour

Après une correction : commiter, puis **Tools → Publish** de nouveau (même objet Workshop grâce au `SteamPublishID`). L'ami doit **redémarrer Steam ou le jeu** pour recevoir la mise à jour ; vérifier ensuite que les deux boîtes du menu affichent le même identifiant de build.

## 4. Chez l'hôte (l'auteur) : une seule copie du mod

L'hôte joue avec sa version compilée (`build.cmd` l'installe dans `XCom2-WarOfTheChosen\XComGame\Mods\UnitedResistance`). **Ne pas s'abonner** à sa propre version Workshop : deux copies du même mod actives en même temps entrent en conflit.

Avant une partie : l'identifiant de build affiché dans la boîte du menu doit être le même chez l'hôte et chez l'ami. Sinon l'hôte refuse l'ami (« different version of the mod ») : republier, ou recompiler la même version.

## 5. Description pour la page Workshop (BBCode Steam)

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
