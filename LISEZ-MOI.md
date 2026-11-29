# Velours iPhone 1.0

La même Velours que sur ton PC, sur ton iPhone : bibliothèque, albums, artistes, playlists,
favoris, vinyle animé, halo aux couleurs des pochettes, égaliseur 10 bandes + basses, et les
**clips vidéo intégrés** (plein écran, image dans l'image, AirPlay). Lecture écran verrouillé,
Centre de contrôle et écouteurs.

Les musiques et les clips viennent de **Velours PC 3.5** par le Wi-Fi (les téléchargements
YouTube se font sur le PC). Tu peux aussi importer des fichiers depuis l'app Fichiers.

---

**Dernière version prête à installer :**
https://github.com/yolo45984-design/velours-iphone/releases/latest/download/Velours.ipa

## 1. Compiler sur GitHub

1. Crée un nouveau dépôt sur GitHub (par exemple `velours-iphone`).
2. Envoie **tout le contenu** de ce dossier, y compris le dossier `.github`
   (Add file › Upload files, puis glisse tous les fichiers et dossiers).
3. Onglet **Actions** › « Construire Velours iPhone ». La compilation démarre toute seule
   (environ 10 minutes). Tu peux aussi la relancer avec **Run workflow**.
4. Quand c'est vert : ouvre la compilation › **Artifacts** › `Velours-iPhone-ipa`.
   Dézippe-le : tu obtiens **Velours.ipa**.

Si c'est rouge : ouvre l'étape « Compiler Velours », copie les lignes `error:`
(ou télécharge l'artifact `journal-compilation`) et envoie-les-moi.

## 2. Installer avec Sideloadly

1. Branche l'iPhone au PC, ouvre Sideloadly, glisse **Velours.ipa**, mets ton identifiant Apple, Start.
2. Sur l'iPhone : Réglages › Général › VPN et gestion de l'appareil › fais confiance à ton identifiant.
3. Si iOS le demande : Réglages › Confidentialité et sécurité › Mode développeur › activer.

Avec un identifiant Apple gratuit, l'app est à réinstaller tous les 7 jours (Sideloadly peut le
faire automatiquement). Tes musiques restent sur l'iPhone si tu réinstalles par-dessus.

## 3. Récupérer ta bibliothèque PC

1. Sur le PC (Velours 3.5) : **Ma tablette** › Transférer par Wi-Fi. Note l'adresse et le code.
2. Sur l'iPhone : Velours › roue crantée › **Récupérer ma bibliothèque PC**.
3. Entre l'adresse et le code, coche « clips vidéo », puis Récupérer. Touche **Autoriser** quand
   iOS demande l'accès au réseau local.

Les fois suivantes, seuls les nouveaux titres et clips sont copiés.

## Où sont les fichiers ?

Fichiers › Sur mon iPhone › Velours. Dépose des musiques dans **À importer** : elles sont
ajoutées à l'ouverture de l'app.
