<div align="center">

<img src="docs/media/banner.png" alt="disdev-ox-target" width="100%">

<br>

**Des interactions de proximité pour ox_target. On s’approche, on appuie sur E.**

[Télécharger](https://github.com/Skyrise-Off/disdev-ox-target/releases/latest) · [Discord](https://discord.gg/DrSNm7w7tP) · [English](README.md)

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
- **Vos couleurs** : quatre réglages, appliqués en direct.
- **Clavier et manette** : la touche affichée est celle du joueur.
- **Léger** : rien n’est dessiné quand il n’y a rien autour.
- **ALT si vous voulez** : un réglage remet l’œil d’origine.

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

Avec les scripts DisDev : `/disdev` › Interactions. La liste complète est dans le [README anglais](README.md#settings).

## Aide

Une question ? Ouvrez un ticket sur notre [Discord](https://discord.gg/DrSNm7w7tP). Un bug ? [Ouvrez une issue](https://github.com/Skyrise-Off/disdev-ox-target/issues/new/choose).

<div align="center">
<sub>Non affilié à Overextended, Rockstar Games ou Take-Two Interactive.</sub>
</div>
