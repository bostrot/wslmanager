# fr-FR

## Short description

Gérez vos distributions WSL depuis une seule interface : installez, sauvegardez, déplacez-les vers un autre disque, réduisez leurs disques virtuels, transformez une image Docker en distribution, lancez des conteneurs WSL, modifiez .wslconfig. Open source et gratuit.

## Description

Toutes les interfaces WSL savent démarrer et arrêter une distribution. Celle-ci les gère.

Déplacez une instance vers un autre disque. Compactez son disque virtuel et récupérez l'espace que WSL garde sans rien dire. Transformez n'importe quelle image Docker Hub en distribution WSL sans installer Docker. Pilotez le moteur de conteneurs de WSL, wslc, à côté de Docker et Podman. Gérez WSL sur un second PC Windows via SSH. Confiez tout votre environnement WSL à un agent IA grâce au serveur MCP intégré. Les fonctions d'IA sont facultatives et restent désactivées tant que vous ne les activez pas.

GÉREZ VOS DISTRIBUTIONS

Installez depuis le catalogue intégré ou apportez votre propre rootfs. Copiez, renommez, déplacez, sauvegardez et supprimez des instances. Compactez les disques virtuels pour récupérer de l'espace. Fonctionne avec Ubuntu, Debian, Alpine, Kali Linux, openSUSE, SLES et tout ce que WSL accepte.

DÉMARREZ PLUS VITE

Transformez n'importe quelle image Docker en distribution, sans avoir besoin de Docker. Ajoutez une instance, choisissez « Image Docker » et indiquez son nom : l'application la télécharge depuis Docker Hub ou un autre registre.
L'image est déjà dans votre Docker ? Choisissez plutôt « Image Docker locale ».
Empaquetez une distribution configurée dans un fichier .wsl portable, installable sur n'importe quelle machine.
Enregistrez vos commandes de configuration comme snippets et exécutez-les sur n'importe quelle instance.
Indiquez à l'application votre propre dépôt d'images rootfs.

CONTENEURS (EXPÉRIMENTAL)

Voyez et pilotez les conteneurs de votre machine à côté de vos instances : le moteur de conteneurs de WSL (wslc, inclus dans WSL 2.9.3 et versions ultérieures), Docker et Podman, tous à la fois. Créez un conteneur à partir d'une image, démarrez-le, arrêtez-le, redémarrez-le, supprimez-le et suivez ses journaux. L'application n'installe rien : elle pilote le moteur que vous avez déjà. À activer dans Paramètres > Fonctionnalités expérimentales.

WINDOWS SUR ARM

Sur un PC Windows sur Arm, le catalogue et les imports Docker récupèrent des images Arm64 : les distributions installées s'exécutent nativement au lieu d'échouer sur un binaire x64. Une version Arm64 native de l'application est disponible sur GitHub.

CONFIGUREZ SANS ÉDITER DE FICHIERS À LA MAIN

systemd, montage automatique, utilisateur par défaut, commande et dossier de démarrage pour chaque distribution.
Mémoire, processeurs, swap, mode réseau, pare-feu et DNS dans .wslconfig.
Montez un disque physique ou un VHD dans WSL, en choisissant la partition et le système de fichiers.

TRAVAILLEZ COMME D'HABITUDE

Ouvrez Windows Terminal, VS Code ou l'Explorateur directement dans une distribution.
Gérez WSL sur un autre PC Windows via SSH.
Synchronisez une distribution entre deux machines de votre réseau.
Thèmes sombre et clair, onze langues.

PRO

Un achat unique et facultatif (sans abonnement, une licence pour trois de vos appareils au maximum) ajoute :

Serveur MCP. Ouvrez WSL à Claude Desktop et aux autres clients MCP. Les agents peuvent lister vos distributions, exécuter des commandes et piloter de vraies sessions de terminal interactives.

AI Workspace. Installez et exécutez Hermes Agent, OpenClaw, Open WebUI et OpenCode dans une distribution WSL dédiée et isolée : rien n'atterrit dans les distributions où vous travaillez vraiment.

Assistant IA. Aide à la configuration, génération de scripts et diagnostic d'erreurs. Ces fonctions utilisent votre propre clé d'API compatible OpenAI. Aucun service d'IA n'est hébergé ni inclus et il n'y a pas de quota : Pro débloque les fonctions, il n'achète pas de crédits d'IA.

OPEN SOURCE

Sous licence GPL. Code source, suivi des problèmes et documentation :
github.com/bostrot/wsl2-distro-manager

## Product features

- Déplacez des distributions entre disques et compactez leurs disques
- Transformez une image Docker en distribution, sans Docker
- Importez une image de votre Docker local comme instance
- Conteneurs WSL (wslc), Docker et Podman dans une seule liste (expérimental)
- Distributions Arm64 sur les PC Windows sur Arm
- Installez, copiez, renommez, sauvegardez et supprimez des instances
- Empaquetez une distribution configurée en fichier .wsl portable
- Exécutez des snippets de commandes enregistrés sur vos instances
- Ouvrez Windows Terminal, VS Code ou l'Explorateur dans une distribution
- Modifiez .wslconfig et les réglages de chaque distribution dans une interface
- Montez des disques physiques et des VHD dans WSL
- Gérez WSL sur un PC Windows distant via SSH
- Pro : serveur MCP, AI Workspace, assistant IA
- Open source, sous licence GPL

## Search terms

- WSL GUI
- gestionnaire WSL
- gérer distributions Linux
- WSL2 Distro Manager
- conteneurs WSL wslc
- WSL sauvegarde export import
- éditeur wslconfig
