# Soupape pour iPhone

App native SwiftUI, iOS 26 minimum (c'est la version qui apporte Liquid Glass). Aucune dépendance externe.

## Installer sur ton iPhone

1. Sur un Mac avec Xcode 26 ou plus récent, ouvre `ios/Soupape.xcodeproj`.
2. Clique sur le projet **Soupape**, cible **Soupape**, onglet **Signing & Capabilities**, et choisis ton équipe dans **Team**.
   Si l'identifiant `com.theomeurr.soupape` est déjà pris, change-le ici.
3. Branche l'iPhone, sélectionne-le en haut de la fenêtre et lance avec **⌘R**.
   La première fois, active le mode développeur : Réglages › Confidentialité et sécurité › Mode développeur.

L'app copie ses données dans iCloud : il faut un compte développeur payant et le conteneur `iCloud.com.theomeurr.soupape` (ou le tien, à changer dans `Soupape.entitlements` et `CloudSync.swift`).
Avant une sortie sur TestFlight, déploie le schéma en production depuis la CloudKit Console.

Pour TestFlight ou l'App Store : **Product › Archive**, puis **Distribute App**.

## Récupérer les données de la version web

1. Dans la version web : Réglages › **Exporter (JSON)**, enregistre le fichier dans Fichiers.
2. Dans l'app : bouton voiture en haut à gauche › **Importer une sauvegarde** › **Ajouter à mes données**.

Importer deux fois le même fichier ne crée pas de doublons.

## Organisation

| Dossier | Contenu |
| --- | --- |
| `Core/` | Calculs, lecture de ticket, format de sauvegarde. Sans interface, testable partout. |
| `Data/` | Base SwiftData, import et export |
| `Design/` | Couleurs, cadran, compteur, graphiques |
| `Services/` | Stations, position, appareil photo, notifications, PDF |
| `Features/` | Les écrans |

L'argument de lancement `-demo` ouvre l'app avec des données inventées, en mémoire.
Le workflow `App iOS` compile, teste et capture l'app à chaque modification de `ios/`.
