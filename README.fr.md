<div align="center">

<img src=".github/assets/cover.webp" alt="DisDev ox_target : on s’approche, on appuie sur E" width="100%">

# DisDev ox_target

**Des interactions de proximité pour ox_target. On s’approche, on appuie sur E.**

[![Release](https://img.shields.io/github/v/release/Skyrise-Off/disdev-ox-target?style=for-the-badge&color=7C3AED&label=release)](https://github.com/Skyrise-Off/disdev-ox-target/releases/latest)
[![Licence](https://img.shields.io/badge/licence-MIT-7C3AED?style=for-the-badge)](LICENSE)
[![Discord](https://img.shields.io/badge/Discord-nous%20rejoindre-5865F2?style=for-the-badge&logo=discord&logoColor=white)](https://discord.gg/DrSNm7w7tP)
[![Patreon](https://img.shields.io/badge/Patreon-soutenir-F96854?style=for-the-badge&logo=patreon&logoColor=white)](https://www.patreon.com/disdevoff)

[Télécharger](https://github.com/Skyrise-Off/disdev-ox-target/releases/latest) · [Installer](#installation) · [Réglages](#réglages) · [Pour les développeurs](#pour-les-développeurs) · [English](README.md)

</div>

> [!NOTE]
> Fork non officiel d’[ox_target](https://github.com/overextended/ox_target) d’Overextended (MIT). Signalez les problèmes ici, pas chez Overextended.

## À quoi ça sert

Avec ox_target, il faut maintenir ALT et viser. Ici, un petit point apparaît de loin, puis la touche et l’action quand on s’approche.

<div align="center">
<img src="docs/media/demo.png" alt="Un point, puis l’action, une liste de choix et un appui long" width="720">
<br><sub>Aperçu de l’interface</sub>
</div>

- **Remplacement direct** : même nom, mêmes exports, options et événements. Rien à changer dans vos scripts.
- **Plusieurs choix, une touche** : E ouvre la liste, la molette choisit.
- **Une deuxième touche : F** : à une portière, F fait monter à cette place. Vos scripts peuvent aussi mettre une action sur F.
- **Vos couleurs** : quatre réglages, appliqués en direct.
- **Clavier et manette** : la touche affichée est celle du joueur.
- **Léger** : rien n’est dessiné quand il n’y a rien autour.
- **ALT si vous voulez** : un réglage remet l’œil d’origine.

<div align="center">
<img src="docs/media/second-key.png" alt="E ouvre la portière, F fait monter. E ouvre le coffre-fort, F le perce" width="720">
<br><sub>E pour l’action principale, F pour une deuxième</sub>
</div>

## Installation

1. [Téléchargez `ox_target.zip`](https://github.com/Skyrise-Off/disdev-ox-target/releases/latest).
2. Serveur arrêté, remplacez votre dossier `ox_target`. **Le dossier doit s’appeler `ox_target`.**
3. Démarrez le serveur.

Il faut [ox_lib](https://github.com/overextended/ox_lib) 3.30.0 ou plus récent, comme l’original.

## Réglages

Tout marche sans rien régler. Pour changer une couleur, dans `server.cfg` avant `ensure ox_target` :

```cfg
setr ox_target:color "#FF8A00"
```

La liste complète est dans le [README anglais](README.md#settings).

## Pour les développeurs

Ajoutez `secondary = true` à une option : elle passe sur sa propre ligne, avec F. S’il y en a plusieurs, F ouvre leur liste.

```lua
exports.ox_target:addModel(`prop_ld_int_safe_01`, {
    { label = 'Ouvrir le coffre-fort', icon = 'fa-solid fa-vault', onSelect = openSafe },
    { label = 'Percer', icon = 'fa-solid fa-screwdriver', secondary = true, onSelect = drillSafe },
})
```

F est la touche « Monter dans un véhicule » du joueur. Détails dans le [README anglais](README.md#the-f-key).

## Aide

Une question ? Ouvrez un ticket sur notre [Discord](https://discord.gg/DrSNm7w7tP). Un bug ? [Ouvrez une issue](https://github.com/Skyrise-Off/disdev-ox-target/issues/new/choose).

Vous pouvez soutenir nos scripts gratuits sur [Patreon](https://www.patreon.com/disdevoff) : c'est facultatif, et le script reste gratuit pour tous.

## Plus de DisDev

Des projets gratuits et open source, de la même équipe :

- [DisDev IPL](https://github.com/Skyrise-Off/disdev-ipl) : tous les intérieurs et états de carte de GTA V et GTA Online dans une seule ressource FiveM gratuite (MIT).
- [DisDev GTA Docs](https://github.com/Skyrise-Off/disdev-gta-docs) : documentation pour les développeurs FiveM : données de GTA V et bases de FiveM, en 14 langues (CC0).
- [DisDev Item Images](https://github.com/Skyrise-Off/disdev-item-images) : icônes d’objets gratuites pour les inventaires FiveM (CC0).
- [DisDev GTA5 Minigames](https://github.com/Skyrise-Off/disdev-gta5-minigames) : les minijeux de GTA V (piratage, perçage, coffre-fort) pour les développeurs FiveM (MIT).

<div align="center">
<sub>Non affilié à Overextended, Rockstar Games ou Take-Two Interactive.</sub>
</div>
