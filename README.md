# Homelab : serveur Linux durci et post-quantique

Serveur Ubuntu monté pour pratiquer l'administration système et réseau : sécurisation des accès, chiffrement, pare-feu, sauvegardes et supervision. Chaque brique est configurée, puis vérifiée par un test (voir [docs/verifications.md](docs/verifications.md)).

## Environnement

| | |
|---|---|
| Système | Ubuntu Server 26.04.1 LTS (aarch64) |
| Virtualisation | UTM sur macOS, réseau partagé `192.168.64.0/24` |
| SSH | OpenSSH 10.2p1 |
| TLS | OpenSSL 3.5, nginx 1.28 |
| Prochaine étape | migration sur un Lenovo IdeaPad 330 allumé en continu |

## Ce qui est en place

### 1. SSH post-quantique et durci
- **Échange de clés `mlkem768x25519-sha256`** : hybride ML-KEM (standard post-quantique du NIST) + X25519. Protège contre le « stocker maintenant, déchiffrer plus tard ».
- Connexion **par clé ed25519 uniquement**, clé protégée par phrase de passe.
- **Mots de passe et connexion root désactivés.**
- Fichier : [`ssh/01-durcissement.conf`](ssh/01-durcissement.conf)

### 2. HTTPS post-quantique
- nginx en **TLS 1.3 uniquement**, groupe d'échange de clés **`X25519MLKEM768`** (repli X25519 pour les clients plus anciens).
- Tout le HTTP est **redirigé en 301** vers HTTPS.
- Fichiers : [`nginx/homelab-https`](nginx/homelab-https), [`nginx/default`](nginx/default)

### 3. Pare-feu
- **ufw** : tout est refusé en entrée par défaut ; seuls 22 (SSH), 80 (redirection) et 443 (HTTPS) sont ouverts.

### 4. Protection contre les intrusions
- **fail2ban** sur SSH : ban après 3 échecs en 10 minutes.
- **Bans progressifs** : 1 h, puis 6 h, 1 jour, 1 semaine, 4 semaines à chaque récidive, toutes jails confondues. Historique conservé 6 semaines pour que l'escalade ne se réinitialise pas.
- Fichiers : [`fail2ban/`](fail2ban/)

### 5. Mises à jour automatiques
- **unattended-upgrades** : correctifs de sécurité installés chaque jour.
- Fichier : [`apt/20auto-upgrades`](apt/20auto-upgrades)

### 6. Sauvegardes
- **restic** : sauvegardes chiffrées, dédupliquées et incrémentales de `/etc` et `/var/www`, chaque nuit à 3 h 30.
- Rétention : 7 quotidiennes, 4 hebdomadaires, 6 mensuelles.
- **Restauration testée** et comparée à l'original (`diff -r`).
- Fichiers : [`backup/`](backup/)

### 7. Supervision
- **Netdata** : métriques système et services en temps réel.
- N'écoute qu'en local (`127.0.0.1`), accès **uniquement par tunnel SSH** : l'outil d'administration n'est jamais exposé au réseau.
- Stockage de l'historique plafonné (~580 Mo).
- Fichier : [`netdata/netdata.conf`](netdata/netdata.conf)

## Choix et raisons

- **Pourquoi le post-quantique maintenant ?** Un attaquant peut enregistrer aujourd'hui un trafic chiffré pour le déchiffrer plus tard avec un ordinateur quantique. Les échanges de clés hybrides couvrent ce risque sans rien perdre en sécurité classique, et sont déjà le réglage par défaut des versions récentes d'OpenSSH et d'OpenSSL.
- **Pourquoi `01-` devant le fichier SSH ?** sshd retient la première valeur lue ; le préfixe passe avant le `50-cloud-init.conf` d'Ubuntu, qui peut réactiver les mots de passe.
- **Pourquoi un tunnel SSH pour Netdata ?** Moins de ports ouverts, et l'accès hérite de la sécurité de SSH (clé + ML-KEM).
- **Pourquoi tester la restauration ?** Une sauvegarde jamais restaurée n'est pas une sauvegarde.

## Limites connues et suite

- [ ] Envoyer les sauvegardes sur une **autre machine** : elles sont pour l'instant sur le même disque que le serveur.
- [ ] Tester l'escalade fail2ban avec de **vraies tentatives** depuis une seconde machine.
- [ ] Remplacer le certificat auto-signé si le serveur reçoit un nom de domaine.
- [ ] Migration sur l'IdeaPad 330, puis Docker et une sonde de disponibilité (Uptime Kuma).

## Sécurité du dépôt

Aucun secret n'est versionné : pas de clé privée, de certificat ni de mot de passe de sauvegarde (voir [`.gitignore`](.gitignore)).
