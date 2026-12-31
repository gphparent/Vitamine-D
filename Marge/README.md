# Marge

Application iPhone pour écouter un livre à partir de son PDF et **dicter des notes qui restent accrochées à la phrase qu'on venait d'entendre** — dans le texte de l'appli, et dans le PDF d'origine.

## La chaîne

1. **Le PDF.** On l'ajoute depuis Fichiers. Les pages qui portent du texte sont lues telles quelles ; les pages numérisées sont envoyées en image à Gemini, qui en rend le texte (OCR). Sans clé, ou si Gemini refuse une page, la reconnaissance de texte de l'appareil prend le relais.
   Un **fichier texte** (`.txt`, `.md`) peut tenir lieu de PDF : il est pris tel quel, sans OCR. C'est le bon choix pour un texte déjà relu et corrigé, avec ou sans son enregistrement. Le livre n'a alors ni pages ni onglet PDF, et ses notes s'exportent en Markdown.
   **Import groupé** (« + » → « Importer plusieurs livres ») : on choisit d'un coup des textes, des PDF et des enregistrements, et ils sont rangés en livres d'après leur nom. `Titre.txt` et `Titre.mp3` font un livre ; `Titre - 1.mp3`, `Titre - 2.mp3` sont les parties d'un même enregistrement ; un texte seul sera lu par la voix Gemini. La langue d'un fichier texte est reconnue d'après son contenu.
2. **La voix.** Le texte est découpé en passages d'environ une minute. Chaque passage est mis en voix par Gemini (`gemini-3.8-flash-tts` par défaut), compressé en AAC et gardé dans l'appareil. L'appli garde quelques minutes d'avance sur l'écoute ; « Tout mettre en voix maintenant » prépare le livre entier pour l'écoute hors ligne.
3. **L'écoute.** Lecture en arrière-plan, commandes de l'écran verrouillé, ±30 s, vitesse de 0,8× à 2×. Le texte défile et la phrase en cours est surlignée ; l'onglet PDF montre la même phrase dans le document d'origine.
4. **Les notes.** Le bouton crayon ouvre une note à taper au clavier, sans micro ni enregistrement. Le bouton micro met le livre en pause et ouvre la dictée. La note est transcrite, la voix d'origine est gardée avec elle, et la lecture reprend. On peut ensuite la corriger, la décaler d'une phrase, la réécouter ou la retrouver dans le PDF.
5. **Les exports.** Un **PDF annoté** (passage surligné, note en commentaire, lisible dans tout lecteur PDF) et un fichier **Markdown** (page, citation, note) prêt pour Obsidian.

## S'y retrouver

Un texte continu se perd vite, surtout quand on veut y revenir.

- **Le sommaire.** Marge repère les titres du texte — « Chapitre 3 », « II. Réponse », une ligne courte isolée dans un fichier texte — et en fait un sommaire : ce qui est écouté, où l'on en est, la durée de chaque section et le nombre de notes qu'elle porte. Toucher un titre y reprend la lecture. Une section n'est cochée que si elle a réellement été écoutée : on peut commencer par la fin sans que le début passe pour entendu, et l'avancement comme le temps restant comptent de la même façon. Dans un PDF, dont les lignes sont coupées au hasard, seuls les titres qui s'annoncent clairement sont retenus.
- **Ses propres repères.** Là où le texte n'a pas de titre, toucher un passage puis « Commencer une section ici ». Un titre repéré à tort se retire en le glissant vers la gauche.
- **Dans le texte**, les titres se détachent ; dans la barre de lecture, la section en cours est toujours affichée ; les touches « piste suivante / précédente » des écouteurs et de l'auto passent d'une section à l'autre.
- **Les notes** sont rangées sous le titre où elles ont été prises, à l'écran comme dans l'export Markdown.

## L'habitude

L'appli est bâtie pour qu'on y revienne chaque jour — vers l'écoute et les notes, pas vers l'écran.

- **Un objectif quotidien** (vingt minutes par défaut) et son anneau, en tête de la bibliothèque et dans la barre de lecture. Le temps se compte à l'horloge : vingt minutes à vitesse double restent vingt minutes.
- **Une série** de jours réussis, avec un jour de grâce par semaine : un empêchement ne remet pas le compteur à zéro, deux de suite oui.
- **Reprendre en un geste** : la carte du haut ouvre le dernier livre et relance la voix, avec la phrase où l'on s'était arrêté.
- **Une note retrouvée** chaque jour, tirée parmi toutes les anciennes.
- **Des jalons** : objectif du jour atteint, quart, moitié, trois quarts et fin du livre.
- **La date de fin** du livre au rythme des sept derniers jours.
- **Commencer sans ouvrir l'appli** : « Reprendre ma lecture » est offert à Siri et à Raccourcis. Une automatisation (« quand mes écouteurs se connectent », « quand l'auto démarre ») relance alors la voix toute seule. Une **pastille** pour l'écran d'accueil et l'écran verrouillé fait la même chose d'un toucher ; elle ne montre pas l'avancement, faute de pouvoir lire les données de l'appli.
- **Écouter, puis s'arrêter** : cinq, quinze ou trente minutes, ou jusqu'à la fin de la section. S'engager pour cinq minutes coûte peu, et on continue souvent.
- **Une échéance** : avec une date de remise, la bibliothèque dit combien il reste à écouter dans tous les livres et ce que cela demande par jour. Un livre peut être sorti de ce calcul dans ses réglages.
- **Un rappel** facultatif, à l'heure choisie, seulement si l'objectif n'est pas atteint. Il cite la phrase où l'on s'est arrêté, puis la série en jeu, puis une ancienne note — et se tait après trois jours.

## Deux sources de son

| | Position dans le texte |
|---|---|
| **Voix Gemini** | Exacte par construction : chaque fichier audio correspond à un passage connu, et la phrase se déduit du temps écoulé dans le passage. |
| **Enregistrement existant** (MP3, M4B…) | Retrouvée en écoutant le narrateur : vingt-cinq secondes d'audio sont transcrites sur l'appareil, puis cherchées dans le texte. Un repère est posé toutes les minutes et demie d'écoute et à chaque note ; entre deux repères, la position est interpolée. « Le narrateur est ici » pose un repère à la main. |

Les livres protégés (Audible, Apple Books) ne sont pas lisibles par une autre appli.

## Où tombe une note dans le PDF

Les positions sont comptées dans la même unité que PDFKit (UTF-16, page par page). Sur une page qui porte du texte, la note **surligne donc la phrase exacte**. Sur une page numérisée, il n'y a rien à sélectionner : la note est épinglée dans la marge de la bonne page, avec la phrase citée dans le commentaire.

## Réglages

La clé d'API Gemini se crée sur aistudio.google.com et se colle dans Réglages ; elle reste dans le trousseau de l'appareil. Les modèles se choisissent dans la liste que rend l'API — « Automatique » prend les modèles par défaut, ou le plus récent disponible s'ils ont été retirés. La voix (trente voix préconstruites) et la manière de lire se règlent par livre.

## Ce que l'appli ne fait pas encore

- Dicter une note depuis l'écran verrouillé ou la télécommande des écouteurs.
- Nettoyer le texte natif d'un PDF (en-têtes courants, appels de note) avant de le lire ; seuls les numéros de page isolés et les mots coupés en fin de ligne sont traités.
- Synchroniser entre appareils : tout vit dans l'iPhone.

## Code

```
Marge/Noyau/      Texte, découpage, repérage, journal d'écoute, modèles, exports, formats Gemini — Foundation seule
Marge/Services/   Gemini, import et OCR, lecteur et narration (Seance), dictée, annotations PDF
Marge/Vues/       Bibliothèque, import, lecture (texte / PDF / notes), réglages
MargeTests/       Tests du noyau
```

Le noyau ne dépend que de Foundation : ses tests tournent aussi sous Linux.

## Construire

```
xcodebuild test -project Marge.xcodeproj -scheme Marge -destination 'platform=iOS Simulator,name=iPhone 16'
```

GitHub compile et teste à chaque poussée qui touche `Marge/`. L'envoi vers TestFlight se lance à la main (Actions → Marge → Run workflow) et réutilise les secrets App Store Connect du dépôt ; il faut d'abord créer la fiche de l'appli `ca.gphparent.Marge` dans App Store Connect.
