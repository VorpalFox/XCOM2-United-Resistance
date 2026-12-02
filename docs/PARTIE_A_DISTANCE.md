# Jouer à distance avec un ami

Procédure pour une partie co-op entre deux PC (version de développement : pas encore sur le Workshop).

## 1. Installer le mod chez l'ami

Les deux jeux doivent avoir **exactement la même version** du mod : l'hôte refuse un joueur dont la version diffère (« different version of the mod »).

**Par le Workshop** (une fois le mod publié, voir [PUBLICATION.md](PUBLICATION.md)) : l'ami s'abonne à la page du mod (visible par les amis de l'auteur), redémarre Steam, puis passe à l'étape 3. Les mises à jour arrivent toutes seules (redémarrer le jeu).

**Sans le Workshop**, en copiant le dossier :

1. Chez l'hôte : compiler (`build.cmd`), puis copier le dossier
   `…\steamapps\common\XCOM 2\XCom2-WarOfTheChosen\XComGame\Mods\UnitedResistance`
   (zip, Discord, clé USB…).
2. Chez l'ami : le coller au même endroit dans son jeu (remplacer l'ancien s'il existe).
3. Chez l'ami : lancer le jeu avec le launcher d'origine (« Original Mod Launcher » de 2K) et activer **United Resistance (WOTC Co-Op)**.
4. Au menu principal, la boîte **United Resistance** apparaît en haut à droite, avec la version et l'identifiant de build (`0.1-dev - d8b7c4a…`). Les deux joueurs doivent voir le même identifiant.

Après chaque nouvelle compilation chez l'hôte, recopier le dossier chez l'ami.

## 2. Se connecter

### Par Steam (expérimental, à essayer en premier)

Rien à ouvrir sur la box.

1. Hôte : dans la boîte, cliquer sur **MODE : IP DIRECTE** pour passer à **MODE : STEAM** (le choix est retenu), puis HÉBERGER. La boîte affiche son **ID Steam** (17 chiffres) ; COPIER L'ID STEAM le met dans le presse-papiers. L'envoyer à l'ami (chat Steam, Discord). En mode Steam, l'hôte n'accepte **que** les connexions par Steam.
2. Ami : copier l'ID reçu, puis REJOINDRE : la boîte d'adresse est déjà remplie avec l'ID copié (sinon, le coller ou le taper), valider.
3. La boîte de l'ami passe à « Connecté à steam.… (joueur 2) ».

Si ça ne se connecte pas au bout d'une minute (« Impossible de joindre… »), l'hôte clique sur QUITTER, repasse en MODE : IP DIRECTE, et on passe à l'IP directe.

### Par IP directe

L'hôte en **MODE : IP DIRECTE** (le mode par défaut) doit être joignable sur le port **7777** :

- **Soit** ouvrir le port 7777 (TCP et UDP) sur la box de l'hôte, redirigé vers son PC. L'ami tape alors l'**IP publique** de l'hôte (par ex. sur https://ifconfig.me).
- **Soit**, sans toucher à la box, un réseau privé virtuel installé chez les deux : Tailscale, ZeroTier ou Radmin VPN. L'ami tape l'adresse que l'outil donne au PC de l'hôte.

## 3. Jouer

1. Hôte : lancer une escarmouche (ou charger une sauvegarde tactique) normalement. La mission part toute seule chez l'ami ; l'écran « EN ATTENTE DES JOUEURS » attend qu'il l'ait chargée.
2. Hôte : menu pause, **Co-op** : cliquer sur des soldats pour les donner à l'ami.
3. Le tour XCOM se termine quand les deux ont appuyé sur Fin de tour.
4. Quitter la mission par le menu pause : l'ami revient au menu, toujours dans la session, et reçoit la mission suivante.

## 4. Si quelque chose ne va pas

Envoyer les deux fichiers de log, après avoir quitté le jeu normalement (ils ne sont complets qu'à la fermeture) :
`Documents\My Games\XCOM2 War of the Chosen\XComGame\Logs\Launch.log`, chez l'hôte et chez l'ami.

Noter ce qui a été fait juste avant (connexion par Steam ou par IP, moment du problème).
