# OneSave (v0.1)

## Obtenir l'APK
1. Créez un dépôt GitHub et envoyez-y tout le contenu de ce dossier (y compris `.github`).
2. Onglet Actions > APK > attendez la fin de la compilation.
3. Téléchargez l'artefact `OneSave-apk`.

Le dossier `android/` est généré par `flutter create` pendant la compilation, puis complété par `native/`.
L'APK est signé avec la clé de debug : suffisant pour tester, pas pour publier.

## Inclus
Fichiers publics directs (vidéo, audio, image) et pages exposant `og:video`, téléchargement en arrière-plan,
pause/reprise, notifications, export vers Téléchargements, liens enregistrés, menu Partager, FR/EN/AR.
Vidéos publiques des réseaux sociaux via yt-dlp (youtubedl-android, licence GPL-3.0). Usage personnel et éducatif ;
respectez les droits des auteurs et les conditions des sites. Ces téléchargements exigent l'application ouverte.
