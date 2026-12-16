# ClipMac

**ClipMac** est une petite application macOS native et légère qui rassemble dans une **seule icône de la barre de menus** un ensemble de fonctionnalités pratiques qui manquent d'origine sur Mac, afin de tout centraliser au même endroit (sans installer 6 utilitaires différents, sans dépendance externe et avec **0 % CPU au repos**).

> *Développement réalisé avec **Gemini** (Google DeepMind) sur mesure pour macOS 14+ (Apple Silicon & Intel).*

---

## Fonctionnalités

Chaque module peut être activé ou désactivé individuellement dans les réglages (`⚙︎`) du Hub.

### Dans le Hub (clic sur l'icône de la barre de menus)
1. **Historique du presse-papiers (`⌘ + ⇧ + V`)**
   - Textes (avec mise en forme RTF/HTML ou collage en texte brut via `⇧ + Entrée`), images (miniatures cachées en RAM) et fichiers.
   - Épingles organisables par dossiers, aperçu Quick Look (`Espace`), édition rapide (`⌘E`), transformations de texte (JSON, nettoyage d'espaces, détection d'URL et de couleurs `#HEX` / `rgb`).
   - Exclusion automatique des gestionnaires de mots de passe et expiration automatique à 14 jours (hors éléments épinglés).
2. **Moniteur système minimaliste** (`Mach` / `IOKit`, 0 % CPU fermé)
   - CPU, RAM, SSD, Batterie et débit réseau temps réel (`↓ / ↑`), avec option d'affichage discret dans la barre de menus.
3. **Test de débit internet express** (`networkQuality` natif Apple)
   - Mesure en 1 clic du débit descendant (`↓`), montant (`↑`) et ping (`ms`), en mode rapide (~8 s) ou complet, séquentiel ou simultané, avec copie du résultat en 1 clic.
4. **Anti-veille / Keep Awake** (`IOKit`, 0 % CPU)
   - `15 min`, `30 min`, `1 h`, `2 h` ou `Indéfiniment`, option écran maintenu ou système seul, et raccourci `⌥ + Clic` sur l'icône de la barre de menus.
5. **Bruit de fond anti-distraction** (`AVAudioEngine`, 100 % hors-ligne, 0 Mo de fichiers audio)
   - Synthèse stéréo temps réel : **Pluie douce**, **Bruit brun**, **Bruit rose** et **Vagues & océan**, avec réglage du volume, fondu anti-clic et arrêt automatique optionnel (`15m / 30m / 1h`).
6. **Placement de fenêtres (Window Snapping)** (`Carbon` + `AXUIElement`)
   - `⌃ + ⌥ + ← / → / ↑ / ↓` : Moitiés gauche / droite / haute / basse
   - `⌃ + ⌥ + Entrée` : Maximiser • `⌃ + ⌥ + C` : Centrer
   - `⌃ + ⌥ + U / I / J / K` : Quarts d'écran • `⌃ + ⌥ + ⌫` : Restaurer
   - Tiers d'écran et marge configurable (`0 / 6 / 12 px`) dans le Hub.
7. **Convertisseur & Compresseur d'images rapide** (`ImageIO`)
   - Glisser-déposer (dans le Hub ou directement sur l'icône de la barre de menus), sélection de fichiers ou image du presse-papiers vers `JPEG`, `PNG`, `HEIC` ou `WebP`, redimensionnement et suppression des métadonnées `GPS / EXIF`.

### En arrière-plan (sans encombrer le Hub)
8. **Raccourcis Finder façon Windows** (`⌘X` / `⌘V` & `⌫`)
   - **Couper-coller de fichiers (`⌘X` puis `⌘V`)** : converti vers le déplacement natif du Finder (`⌘C` → `⌘⌥V`, compatible `⌘Z` Annuler, `Échap` pour annuler le couper).
   - **Supprimer vers la corbeille (`⌫` / `⌦`)** : envoie les fichiers sélectionnés dans la corbeille (`⌘⌫` natif, annulable via `⌘Z`).
   - Protection automatique des champs texte (renommage de fichier, recherche, *Aller au dossier*, boîtes de dialogue) pour ne jamais gêner le texte.
9. **Capture de zone à la volée (`⌘ + ⇧ + S`)** (`ScreenCaptureKit` + `Vision`)
   - Fige l'écran instantanément (multi-écrans Retina), laisse tracer un rectangle dynamique avec dimensions en direct (`Espace` pour déplacer la zone, `⇧` pour un carré) et **copie automatiquement** l'image dans le presse-papiers dès le relâchement (sans encombrer le Bureau).
   - Maintenir **`⌥`** au relâchement extrait et copie directement le **texte reconnu par OCR** (français/anglais, 100 % hors-ligne).

---

## Installation (macOS 14+)

Prérequis : outils en ligne de commande Xcode (`xcode-select --install`).

```zsh
git clone https://github.com/Straixes/ClipMac.git
cd ClipMac
zsh install.sh
```

Le script compile ClipMac localement pour ton architecture (`arm64` ou `x86_64`), génère l'icône, installe `~/Applications/ClipMac.app` et configure le lancement automatique au démarrage via `LaunchAgent`.

### Permissions macOS
Selon les modules utilisés, macOS te demandera d'autoriser ClipMac une seule fois dans **Réglages Système → Confidentialité et sécurité** :
- **Accessibilité** : requis pour le placement de fenêtres (`⌃⌥`) et les raccourcis Finder (`⌘X`/`⌘V` & `⌫`).
- **Enregistrement de l'écran** : requis uniquement pour la capture de zone (`⌘ + ⇧ + S`).

---

## Mise à jour & Désinstallation

Mettre à jour après un `git pull` :
```zsh
zsh install.sh
```

Désinstaller proprement :
```zsh
zsh uninstall.sh
```

---

## Contribuer & Licence

Les forks, suggestions et Pull Requests sont les bienvenus !  
Ce projet est distribué sous licence **[MIT](LICENSE)** — tu es libre de réutiliser, modifier et partager le code comme tu le souhaites.
