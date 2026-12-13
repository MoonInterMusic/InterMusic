# InterMusic pour iOS

Cette cible est une application iOS native : interface SwiftUI, catalogue via `URLSession`, favoris sur l’appareil et lecture via `AVPlayer`. Elle ne dépend ni d’Electron, ni de React, ni d’un composant Rust.

## Lancer sur iPhone ou simulateur

1. Ouvrir `InterMusic.xcodeproj` dans Xcode sur macOS.
2. Choisir la cible **InterMusic**, sélectionner un simulateur ou un iPhone connecté, puis lancer l’app.
3. Pour un iPhone, choisir une équipe de signature dans **Signing & Capabilities**.

Le catalogue fournit des extraits audio de préécoute ; la disponibilité dépend du service et du morceau. Cette version ne reprend pas l’extraction de flux complets par les services non officiels de la version desktop.

## Publier une IPA pour AltStore / SideStore

Le [workflow iOS](../.github/workflows/ios-release.yml) compile une IPA non signée sur un runner macOS, puis publie l’IPA dans une release et génère le manifeste JSON AltStore/SideStore. Aucune clé de signature Apple n’est stockée dans GitHub : AltStore ou SideStore signe l’app lors de l’installation.

1. Pousser le projet dans un dépôt GitHub **public**.
2. Créer et pousser un tag tel que `ios-v1.3.4`.
3. Après la réussite de l’action, ajouter cette source dans l’app : `https://github.com/OWNER/REPOSITORY/releases/download/ios-source/AltStore-source.json` (remplacer `OWNER/REPOSITORY` par le dépôt public).

Le même manifeste reste à la même adresse ; chaque tag `ios-v*` actualise sa version et son lien de téléchargement.
