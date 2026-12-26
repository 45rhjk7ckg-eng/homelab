```
▄▀█ █▀▀
█▀█ █▄▄ >_  amaury chaume · admin sys & réseaux
```

# Homelab : serveur Linux durci et post-quantique

Serveur Ubuntu monté pour pratiquer l'administration système et réseau : sécurisation des accès, chiffrement, pare-feu, sauvegardes et supervision. Chaque brique est configurée, puis vérifiée par un test (voir [docs/verifications.md](docs/verifications.md)), et **tout le serveur est décrit en code Ansible** : il se reconstruit en une commande.

**En bref** : SSH et HTTPS post-quantiques · autorité de certification interne · 14 rôles Ansible idempotents · bloqueur de pub par DNS (AdGuard Home) · VPN WireGuard · fail2ban à bans progressifs · AIDE, rkhunter, auditd · image Vaultwarden scannée par Trivy (184 → 9 failles graves) · **score Lynis 67 → 82/100** (objectif 90, CIS niveau 2).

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
- Connexion **par clé physique FIDO2 uniquement** (`ed25519-sk`), sur deux YubiKey : PIN et toucher exigés à chaque nouvelle connexion.
- **Mots de passe et connexion root désactivés.**
- Renforcement Lynis : 3 tentatives maximum, 2 sessions par connexion, journal `VERBOSE` (empreinte de la clé à chaque connexion), sessions mortes coupées, pas de transfert X11 ni d'agent, redirection de ports limitée au sens local (tunnel Netdata).
- **Bannière légale** affichée avant l'authentification (art. 323-1 du Code pénal).
- Port 22 conservé volontairement : changer de port n'est pas une protection, fail2ban s'en charge.
- Fichier : [`ssh/01-durcissement.conf`](ssh/01-durcissement.conf)

### 2. HTTPS post-quantique
- nginx en **TLS 1.3 uniquement**, groupe d'échange de clés **`X25519MLKEM768`** (repli X25519 pour les clients plus anciens).
- Tout le HTTP est **redirigé en 301** vers HTTPS.
- Fichiers : [`nginx/homelab-https`](nginx/homelab-https), [`nginx/default`](nginx/default)
- **Autorité de certification interne** ([`ansible/pki.yml`](ansible/pki.yml)) : le certificat du serveur est signé par l'AC du lab, approuvée sur le poste d'administration (plus d'alerte navigateur).
  - La clé de l'AC reste sur le poste d'administration, chiffrée par une passphrase ; elle n'est ni sur le serveur ni dans le dépôt.
  - La clé du serveur (ECC P-256) est générée sur le serveur et n'en sort jamais : seule la CSR voyage, signée sur le poste d'admin.
  - Certificat de 397 jours avec l'IP en nom alternatif (limite imposée par macOS), renouvelé en relançant le playbook.

### 3. Pare-feu
- **ufw** : tout est refusé en entrée par défaut ; seuls 22 (SSH), 80 (redirection), 443 (HTTPS) et 51820/udp (WireGuard) sont ouverts.
- Exception assumée : le port 53 (DNS d'AdGuard Home) est publié par Docker, qui **contourne ufw**. Il est lié à une seule adresse, `192.168.64.2`.

### 4. Protection contre les intrusions
- **fail2ban** sur SSH : ban après 3 échecs en 10 minutes.
- **Bans progressifs** : 1 h, puis 6 h, 1 jour, 1 semaine, 4 semaines à chaque récidive, toutes jails confondues. Historique conservé 6 semaines pour que l'escalade ne se réinitialise pas.
- Fichiers : [`fail2ban/`](fail2ban/)

### 5. Mises à jour automatiques
- **unattended-upgrades** : correctifs de sécurité installés chaque jour.
- Fichier : [`apt/20auto-upgrades`](apt/20auto-upgrades)

### 6. Sauvegardes
- **restic** : sauvegardes chiffrées, dédupliquées et incrémentales de `/etc`, `/var/www`, `/opt/vaultwarden` et `/opt/adguard/conf`, chaque nuit à 3 h 30.
- **Copie hors site vers Backblaze B2** (région EU Central, Amsterdam) après chaque sauvegarde locale : bucket privé, clé d'accès limitée à ce seul bucket (moindre privilège), données chiffrées par restic avant l'envoi. Le dépôt B2 reprend les paramètres de découpage du dépôt local (`--copy-chunker-params`) : seules les nouveautés sont envoyées.
- **Timer systemd `Persistent=true`** à la place de cron : une sauvegarde manquée (serveur éteint à 3 h 30) part au démarrage suivant. Priorité basse (`Nice`, E/S `idle`).
- Script en échec explicite si les clés B2 manquent : pas de copie hors site sautée en silence.
- Ancienne sauvegarde manuelle (archives `tar` non chiffrées, en doublon) repérée lors de l'audit et **retirée par Ansible**.
- Rétention : 7 quotidiennes, 4 hebdomadaires, 6 mensuelles.
- **Restauration testée** et comparée à l'original (`diff -r`), en local **et depuis B2**.
- **Rotation des secrets** pratiquée : clé B2 révoquée et remplacée, mot de passe des dépôts changé (`restic key add` puis `key remove`) après une exposition accidentelle. Mot de passe des dépôts conservé aussi hors du serveur.
- Fichiers : [`backup/`](backup/)

### 7. Supervision
- **Netdata** : métriques système et services en temps réel.
- N'écoute qu'en local (`127.0.0.1`), accès **uniquement par tunnel SSH** : l'outil d'administration n'est jamais exposé au réseau.
- Stockage de l'historique plafonné (~580 Mo).
- Fichier : [`netdata/netdata.conf`](netdata/netdata.conf)

### 8. Projet hébergé : Vaultwarden (gestionnaire de mots de passe)
- Serveur compatible **Bitwarden** (applis officielles iPhone, Mac, extension navigateur), lancé avec **Docker Compose**.
- **Image Alpine** plutôt que Debian, choisie après un scan **Trivy** : 9 failles HIGH et 0 CRITICAL, contre 184 dont 4 CRITICAL pour la même version en Debian. Image figée (`1.37.5-alpine`), conteneur en lecture seule, toutes les capabilities retirées sauf `NET_BIND_SERVICE`, `no-new-privileges`.
- Publié uniquement sur `127.0.0.1:8080` : **Docker contourne ufw**, un port publié normalement serait ouvert au réseau malgré le pare-feu. Seul nginx y accède.
- Servi par le **reverse proxy nginx** sur `https://192.168.64.2/vault/`, donc en **TLS 1.3 post-quantique**, avec WebSocket pour la synchronisation en temps réel.
- Certificat du lab ajouté aux certificats de confiance du poste d'administration (Vaultwarden exige une connexion reconnue comme sûre).
- **Inscriptions fermées** après la création du compte.
- **Jail fail2ban dédiée** avec les mêmes bans progressifs que SSH (le ban s'applique car le trafic passe par nginx, sur l'hôte).
- **Sauvegardé chaque nuit** : copie cohérente de la base SQLite (`sqlite3 .backup`) avant le passage de restic.
- Fichiers : [`vaultwarden/compose.yaml`](vaultwarden/compose.yaml), [`nginx/homelab-https`](nginx/homelab-https), [`nginx/websocket-map.conf`](nginx/websocket-map.conf), [`fail2ban/filter.d/vaultwarden.local`](fail2ban/filter.d/vaultwarden.local), [`fail2ban/jail.d/vaultwarden.local`](fail2ban/jail.d/vaultwarden.local), [`backup/backup.sh`](backup/backup.sh)
- En phase de test : seuls des mots de passe fictifs y sont stockés tant que les sauvegardes restent sur le même disque.

### 9. Bloqueur de pub par DNS : AdGuard Home
- **Principe** : un domaine publicitaire reçoit la réponse `0.0.0.0`, le navigateur n'a donc nulle part où charger la pub. Les autres domaines sont résolus normalement.
- Image figée (`v1.0.3`), conteneur en lecture seule, toutes les capabilities retirées sauf `NET_BIND_SERVICE` (port 53), `no-new-privileges`.
- **Port 53 lié à `192.168.64.2`** et non à `0.0.0.0` : `systemd-resolved` occupe déjà le port 53 sur `127.0.0.53` et `127.0.0.54`, il n'y a pas de conflit.
- **Interface web jamais exposée au réseau** : publiée sur `127.0.0.1:3000`, accès par tunnel SSH, comme Netdata.
- **Serveurs amont en HTTPS, par adresse IP** (`https://1.1.1.1/dns-query`, `https://9.9.9.9/dns-query`) : requêtes chiffrées, et aucun DNS de démarrage nécessaire.
- Réglages sauvegardés chaque nuit (`/opt/adguard/conf`).
- En phase de test : interrogé à la main avec `dig`. Il servira tout le Wi-Fi une fois le serveur sur une machine allumée en continu.
- Fichiers : [`adguard/compose.yaml`](adguard/compose.yaml), [`ansible/roles/adguard`](ansible/roles/adguard)

### 10. VPN : WireGuard
- **Principe** : un tunnel chiffré entre le serveur (`10.8.0.1`) et chaque appareil autorisé (`10.8.0.2` pour le Mac). Chaque machine garde sa clé privée et ne donne que sa clé publique.
- **Clé privée absente de la configuration** : `PostUp` la lit dans `/etc/wireguard/server.key` au démarrage. Le fichier `wg0.conf` peut donc être publié ici sans rien dévoiler.
- La clé est générée **sur le serveur**, une seule fois, et n'est lisible que par root. Elle est comprise dans la sauvegarde chiffrée de `/etc`.
- **Accès limité** : un appareil inconnu ne reçoit aucune réponse, et chaque appareil n'a droit qu'à une seule adresse (`AllowedIPs` en `/32`).
- En phase de test : tunnel validé entre le Mac et la VM. L'accès depuis l'extérieur attend la migration sur une machine allumée en continu.
- Limite connue : l'échange de clés de WireGuard n'est pas post-quantique, contrairement à SSH et HTTPS sur ce serveur.
- Fichiers : [`wireguard/wg0.conf`](wireguard/wg0.conf), [`ansible/roles/wireguard`](ansible/roles/wireguard)

### 11. Durcissement système et détection
- **Noyau** : une vingtaine de paramètres `sysctl` CIS (adresses noyau masquées, redirections ICMP refusées, paquets suspects journalisés, eBPF réservé à root). Le transfert IP reste actif pour Docker.
- **Modules bloqués** : stockage USB, FireWire, protocoles DCCP, SCTP, RDS, TIPC.
- **Mots de passe** : qualité imposée (`pam_pwquality`), expiration à 1 an, umask 027, `/tmp` privé par session.
- **AIDE** : empreinte de référence de chaque fichier système, comparée chaque jour (dossiers qui changent en permanence exclus pour éviter les fausses alertes).
- **rkhunter** : recherche quotidienne de rootkits, base mise à jour après chaque `apt`.
- **auditd** : trace les modifications des comptes, de `sudoers`, de SSH, nginx, fail2ban et ufw, **toute lecture** du secret restic et des clés TLS, le chargement de modules noyau, et chaque commande lancée en root par un humain (avec son compte d'origine, même après `sudo`). Recherche : `sudo ausearch -k <clé> -i`.
- **AppArmor** actif.
- Paquets installés **sans les « recommandés »** quand c'est possible : pas de serveur mail ajouté en douce.
- Fichiers : [`hardening/`](hardening/)

### 12. Infrastructure as Code : Ansible
Tout le serveur est décrit dans [`ansible/`](ansible/), piloté depuis le poste d'administration (Mac) en SSH.

| Rôle | Ce qu'il garantit |
|---|---|
| `ssh` | Clé uniquement, pas de root ; `sshd -t` avant tout rechargement |
| `firewall` | ufw : refus par défaut, 22/80/443 ouverts (règles posées avant l'activation) |
| `updates` | Correctifs de sécurité automatiques |
| `fail2ban` | Bans progressifs SSH + Vaultwarden ; `fail2ban-client -t` avant rechargement |
| `nginx` | TLS 1.3 post-quantique, reverse proxy ; `nginx -t` avant rechargement |
| `netdata` | Écoute locale uniquement, historique plafonné (modifié réglage par réglage) |
| `docker` | Paquets Ubuntu ; démon durci (journaux plafonnés, live-restore, no-new-privileges, icc coupé) ; `dockerd --validate` avant redémarrage ; scanner Trivy (dépôt officiel signé) |
| `vaultwarden` | Fichier compose et conteneur ; recréé seulement si la config change |
| `adguard` | Dossiers réservés à root, fichier compose et conteneur ; lançable seul avec `--tags adguard` |
| `wireguard` | Clé privée générée une seule fois, configuration réservée à root, port 51820/udp ouvert, tunnel relancé seulement si la configuration change ; lançable seul avec `--tags wireguard` |
| `backup` | restic + timer systemd persistant + copie Backblaze B2 ; vérifie que les secrets existent (chmod 600) **sans jamais les versionner** |
| `hardening` | Recommandations Lynis : SSH renforcé, bannière légale, sysctl CIS, modules bloqués, mots de passe, auditd |
| `integrity` | AIDE (empreinte des fichiers système, contrôle quotidien) et rkhunter (rootkits), sans paquets superflus |
| `audit` | Règles auditd (comptes, SSH, services, secrets, modules, commandes root) et AppArmor actif |

Playbook séparé [`pki.yml`](ansible/pki.yml) pour l'autorité de certification (lancé à la création et au renouvellement annuel).

**Méthode à chaque changement** : essai à blanc `--check --diff`, lecture des écarts, application, puis second passage pour vérifier `changed=0`. Les tests de configuration (`sshd -t`, `nginx -t`, `fail2ban-client -t`) s'exécutent **avant** tout rechargement : une erreur bloque l'application, le service reste en ligne.

```sh
cd ansible
ansible-playbook site.yml --check --diff -K   # essai à blanc : ce qui changerait
ansible-playbook site.yml -K                  # application
```

**Idempotence vérifiée** : un second passage donne `changed=0`. Les fichiers déployés sont ceux des dossiers du dépôt (une seule source de vérité), et la configuration faite à la main a été reprise sans aucun écart de réglage.

### 13. Audit de sécurité
Score **Lynis** (indice de durcissement) suivi à chaque étape :

| Date | Étape | Score |
|---|---|---|
| 06/12/2026 | Point de départ (SSH, ufw, fail2ban, sauvegardes, Vaultwarden) | 67/100 |
| 06/12/2026 | Rôle `hardening` : SSH renforcé, bannière légale, sysctl CIS, modules bloqués, politique de mots de passe, auditd | 80/100 |
| 06/12/2026 | Rôle `integrity` : AIDE (intégrité des fichiers) + rkhunter (rootkits) | **82/100** |
| 06/12/2026 | Rôle `audit` : règles auditd (utiles en cas d'incident, peu comptées par Lynis) | 82/100 |
| 07/12/2026 | Rôle `docker`, Trivy, Vaultwarden Alpine, sauvegardes B2 : 76/100, faute de 14 mises à jour en attente (VM éteinte la nuit) | 76/100 |
| 07/12/2026 | Mises à jour installées (nouveau noyau 7.0.0-48) et redémarrage | **82/100** |

Objectif : **≥ 90/100** et profil **CIS niveau 2**.

## Choix et raisons

- **Pourquoi le post-quantique maintenant ?** Un attaquant peut enregistrer aujourd'hui un trafic chiffré pour le déchiffrer plus tard avec un ordinateur quantique. Les échanges de clés hybrides couvrent ce risque sans rien perdre en sécurité classique, et sont déjà le réglage par défaut des versions récentes d'OpenSSH et d'OpenSSL.
- **Pourquoi `01-` devant le fichier SSH ?** sshd retient la première valeur lue ; le préfixe passe avant le `50-cloud-init.conf` d'Ubuntu, qui peut réactiver les mots de passe.
- **Pourquoi un tunnel SSH pour Netdata ?** Moins de ports ouverts, et l'accès hérite de la sécurité de SSH (clé + ML-KEM).
- **Pourquoi Ansible ?** Reconstruire le serveur en une commande (migration vers l'IdeaPad, reprise après sinistre), garder un historique de chaque changement, et ne plus configurer à la main.
- **Pourquoi la clé de l'AC hors du serveur ?** Un serveur compromis ne doit pas pouvoir signer de faux certificats : seule la demande de signature voyage.
- **Pourquoi des règles d'audit qui ne font pas monter le score ?** Le score mesure la prévention ; l'audit sert le jour de l'incident, pour savoir qui a fait quoi et quand.
- **Pourquoi tester la restauration ?** Une sauvegarde jamais restaurée n'est pas une sauvegarde.
- **Pourquoi l'image Alpine ?** Même version de Vaultwarden, mais beaucoup moins de paquets embarqués : moins de surface d'attaque. Le choix a été mesuré par Trivy avant d'être appliqué, pas supposé.
- **Pourquoi nginx devant Vaultwarden plutôt qu'un port Docker ?** Un seul point d'entrée HTTPS (post-quantique), des en-têtes qui transmettent la vraie IP du client, et un trafic qui reste soumis à ufw et fail2ban.

## Limites connues et suite

- [x] **Sauvegardes 3-2-1** : copie chiffrée hors site vers Backblaze B2.
- [ ] Sauvegardes immuables (Object Lock, verrou de 30 jours contre les rançongiciels).
- [x] Serveur éteint la nuit sur le Mac : timer systemd `Persistent=true`, la sauvegarde manquée part au démarrage.
- [ ] Atteindre **Lynis ≥ 90** et le profil **CIS niveau 2** : clé physique FIDO2 pour SSH, disque chiffré LUKS (réinstallation reconstruite par Ansible, chronométrée).
- [ ] Journaux centralisés et détection (Wazuh), alertes de supervision par mail.
- [ ] Windows Server avec Active Directory sur Proxmox, serveur Ubuntu joint au domaine.

- [x] Envoyer les sauvegardes sur une **autre machine** : Backblaze B2.
- [ ] Tester l'escalade fail2ban avec de **vraies tentatives** depuis une seconde machine.
- [x] Remplacer le certificat auto-signé : autorité de certification interne.
- [x] Bloqueur de pub par DNS : AdGuard Home, testé sur la VM.
- [ ] AdGuard Home pour tout le Wi-Fi, après la migration ; décrire aussi ses réglages dans Ansible (aujourd'hui faits dans l'interface et sauvegardés).
- [x] VPN WireGuard : tunnel testé entre le Mac et la VM, décrit dans Ansible.
- [ ] WireGuard depuis l'extérieur (téléphone en 4G), après la migration.
- [ ] Migration sur l'IdeaPad 330 (Vaultwarden en usage réel), puis une sonde de disponibilité (Uptime Kuma).
- [ ] Tester la jail fail2ban de Vaultwarden avec de vrais échecs de connexion.

## Sécurité du dépôt

Aucun secret n'est versionné : pas de clé privée, de certificat ni de mot de passe de sauvegarde (voir [`.gitignore`](.gitignore)).
