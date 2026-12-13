<div align="center">

# ● InterMusic

**Des morceaux complets, gratuits et sans pub.**
Un lecteur de musique pour Windows, Linux et iOS, sans compte et sans abonnement.

[![Dernière version](https://img.shields.io/github/v/release/MoonInterMusic/InterMusic?label=version&color=e04f33)](https://github.com/MoonInterMusic/InterMusic/releases/latest)
[![Téléchargements](https://img.shields.io/github/downloads/MoonInterMusic/InterMusic/total?color=e04f33)](https://github.com/MoonInterMusic/InterMusic/releases)
![Windows](https://img.shields.io/badge/Windows-10%20%2F%2011-0c0c0e)
![Linux](https://img.shields.io/badge/Linux-AppImage-0c0c0e)
![iOS](https://img.shields.io/badge/iOS-17%2B%20IPA-0c0c0e)

[**Télécharger**](https://github.com/MoonInterMusic/InterMusic/releases/latest)

</div>

---

## Fonctionnalités

**Écouter**
- Tout le catalogue Deezer : albums, artistes, classements, genres.
- Lecture audio sans pub, en Opus 48 kHz quand c'est disponible.
- File d'attente, lecture aléatoire, et continuation automatique sur le même thème.

**Découvrir**
- **Tes mix** : des mix créés à partir de ce que tu écoutes sur ton ordi, un par artiste favori, plus un mix *Découvertes*.
- **Flow** : un mix infini adapté à tes goûts.
- **Reconnaissance au micro** : fais écouter un morceau (façon Shazam) ou chante quelques mots des paroles.

**Paroles**
- Paroles synchronisées en plein écran, en style *Classique* ou *Polaris Mono*.
- Paroles en direct dans ton statut Discord.

**Son**
- Égaliseur 10 bandes avec courbe réelle, préréglages, préampli et limiteur anti-saturation.
- Normalisation du volume d'un morceau à l'autre.

**Bibliothèque**
- *Ma liste* : titres, albums, et playlists importées depuis Deezer, Spotify ou YouTube.
- Glisser-déposer pour réordonner, et filtre dans les playlists.

**Confort**
- Mini-lecteur quand l'app est réduite.
- Recherche rapide avec <kbd>Ctrl</kbd> + <kbd>K</kbd>.
- Thèmes de couleurs, et réglage de l'animation et du tremblement sur les basses.
- **Contrôle à distance en Wi-Fi** : contrôle la musique de ton PC directement depuis l'application iOS sur le même réseau.

**Version iOS (SwiftUI · Liquid Glass)**
- Interface native inspirée d'Apple Music avec fond ambiant dynamique et effets *Liquid Glass*.
- Audio complet sans pub via **InnerTube**, paroles synchronisées (LRCLIB), file d'attente, radio automatique, import Spotify/Deezer, égaliseur 10 bandes, minuterie et contrôles écran verrouillé.

## Installation

### Windows
1. Télécharge `InterMusic-Setup-x.y.z.exe` depuis la [dernière release](https://github.com/MoonInterMusic/InterMusic/releases/latest).
2. Lance-le et suis l'assistant. Pas besoin de droits administrateur.
3. Pour mettre à jour, lance simplement le Setup de la nouvelle version. Ta liste et tes réglages sont conservés.

> Windows SmartScreen peut afficher un avertissement, car l'app n'est pas signée : clique sur *Informations complémentaires*, puis *Exécuter quand même*.

### Linux
```bash
chmod +x InterMusic-x.y.z.AppImage
./InterMusic-x.y.z.AppImage
```

### iOS (iPhone / iPad — iOS 17+)
1. **Via AltStore Classic ou SideStore** *(recommandé pour les mises à jour automatiques)* : ajoute la source suivante dans l'app :
   ```text
   https://github.com/MoonInterMusic/InterMusic/releases/download/ios-source/AltStore-source.json
   ```
2. **Via Sideloadly ou iloader** : télécharge directement `InterMusic.ipa` depuis les [Releases](https://github.com/MoonInterMusic/InterMusic/releases) (tag `ios-v*`) et installe-le en USB.

> **Note** : AltStore PAL (version européenne) n'accepte que les apps notariées par Apple. Utilise AltStore Classic, SideStore, Sideloadly ou iloader.

## Confidentialité

- Aucun compte, aucune pub, aucun traqueur.
- Ta liste, ton historique et tes réglages restent **sur ton ordi**.
- La transcription du chant (Whisper) tourne **en local** : ta voix n'est envoyée nulle part.

## Développement

```bash
npm install
npm run dev     # interface (Vite)
npm run app     # build + lancement Electron
npm run dist    # installeurs Windows et Linux
```

Les releases desktop sont compilées automatiquement par GitHub Actions à chaque tag `v*`, et l'IPA iOS (+ source AltStore) à chaque tag `ios-v*`.

**Stack** : Electron, React, Vite, Web Audio API, Transformers.js (Whisper) · **iOS** : SwiftUI, AVFoundation, Network.

## Remerciements

[Deezer API](https://developers.deezer.com/) (catalogue) · [LRCLIB](https://lrclib.net/) (paroles) · [SongRec](https://github.com/marin-m/SongRec) (algorithme d'empreinte audio) · [Transformers.js](https://github.com/huggingface/transformers.js) (Whisper)

<sub>InterMusic est un projet indépendant, sans lien avec Deezer, YouTube, Shazam ou Discord. La lecture passe par des services tiers non officiels qui peuvent évoluer.</sub>
