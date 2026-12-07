# Velours iPhone 1.2

La même Velours que sur ton PC, sur ton iPhone :
- **Nouveau en 1.2 : mode paysage.** Tourne l'iPhone : Velours passe à l'horizontale avec un
  **menu latéral** (logo, pastille lumineuse qui glisse d'une page à l'autre, badge des
  téléchargements, disque en cours qui tourne : touche-le pour « En écoute »). « En écoute » se
  met en deux colonnes (disque ou clip à gauche, commandes à droite), les albums s'affichent
  plus nombreux. Réglages › « Faire pivoter l’écran » pour rester en portrait.
- **Accueil** comme sur PC : vos artistes (photo ou initiales), vos playlists en relief (carrousel 3D),
  les albums à redécouvrir en grandes pochettes, la mini-platine.
- **Animation d'ouverture**, **platine 33 tours** complète (bras qui se pose et suit le morceau,
  notes qui flottent, 33⅓ / 45 tours / détendue), **éclipse en fond** dont les 64 barres suivent le
  spectre du morceau, **lumière aux couleurs de la pochette**, typographies Studio / Éditorial / Douce.
- Bibliothèque, favoris, récents, clips, albums personnels, playlists avec pochette et description,
  modifier un titre et sa pochette, sélection de plusieurs titres, égaliseur 10 bandes + basses.
- **Clips vidéo intégrés** (plein écran, image dans l'image, AirPlay), écran verrouillé, Centre de contrôle.
- **Onglet Télécharger** : lien YouTube, « Chercher une musique » (titre, album, artiste) et
  « Avec le clip vidéo ». Velours PC (3.6 ou plus) fait le téléchargement, puis tout arrive sur
  l'iPhone. Si le PC n'est pas joignable, la demande attend et part toute seule au retour.

L'iPhone est relié au PC pendant **Réglages › Récupérer ma bibliothèque PC**.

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
