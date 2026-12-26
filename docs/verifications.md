<!--
  ▄▀█ █▀▀
  █▀█ █▄▄ >_  amaury chaume · admin sys & réseaux
-->
# Vérifications

Chaque brique a été testée après sa mise en place. Commandes lancées et résultats obtenus (6 décembre 2026).

## SSH post-quantique

Côté serveur, ML-KEM est proposé en premier :

```
$ sudo sshd -T | grep kexalgorithms
kexalgorithms mlkem768x25519-sha256,sntrup761x25519-sha512,...
```

De bout en bout, depuis le poste d'administration (OpenSSH Homebrew) :

```
$ ssh -v amaury@192.168.64.2 2>&1 | grep -i "kex: algorithm"
debug1: kex: algorithm: mlkem768x25519-sha256
```

Avec le client SSH d'origine de macOS (plus ancien), la négociation retombait sur `sntrup761x25519-sha512`, également hybride post-quantique.

## Authentification par clé uniquement

```
$ ssh -o PubkeyAuthentication=no amaury@192.168.64.2
amaury@192.168.64.2: Permission denied (publickey).
```

La clé ed25519 du client est protégée par une phrase de passe (`ssh-keygen -y` la demande).

## HTTPS post-quantique

```
$ openssl s_client -connect localhost:443 -groups X25519MLKEM768 </dev/null 2>/dev/null | grep -i group
Negotiated TLS1.3 group: X25519MLKEM768
```

Redirection HTTP vers HTTPS :

```
$ curl -I http://localhost
HTTP/1.1 301 Moved Permanently
Location: https://localhost/
```

## Pare-feu

```
$ sudo ufw status verbose
Status: active
Default: deny (incoming), allow (outgoing), disabled (routed)
22/tcp (OpenSSH)        ALLOW IN    Anywhere
80/tcp (Nginx HTTP)     ALLOW IN    Anywhere
443/tcp (Nginx HTTPS)   ALLOW IN    Anywhere
```

## fail2ban

Configuration chargée :

```
$ sudo fail2ban-client -d | grep -i "sshd.*bantime"
['set', 'sshd', 'bantime', '1h']
['set', 'sshd', 'bantime.increment', True]
['set', 'sshd', 'bantime.multipliers', '1 6 24 168 672']
['set', 'sshd', 'bantime.maxtime', '5w']
['set', 'sshd', 'bantime.overalljails', True]
```

Un ban manuel (`banip`) applique toujours la durée de base (3600 s) : l'escalade ne joue que sur les bans déclenchés par de vrais échecs de connexion. Test en conditions réelles prévu depuis une seconde machine.

## Sauvegarde et restauration

```
$ sudo restic -r /srv/backup/restic --password-file /root/.restic/password snapshots
ID        Time                 Host           Tags  Paths     Size
992cf564  2026-12-06 13:34:09  serveurubuntu  auto  /etc      2.554 MiB
                                                    /var/www

$ sudo restic ... restore latest --target /tmp/restore --include /var/www
$ sudo diff -r /var/www /tmp/restore/var/www && echo "RESTAURATION OK"
RESTAURATION OK
```

## Supervision

```
$ sudo ss -tlnp | grep 19999
LISTEN 0  4096  127.0.0.1:19999  0.0.0.0:*  users:(("netdata",...))
```

Netdata n'écoute qu'en local ; le tableau de bord s'ouvre via le tunnel SSH. Limites de stockage vérifiées dans l'onglet Database : 256 / 192 / 128 Mo.

## Vaultwarden

Conteneur lancé et lié à la boucle locale uniquement :

```
$ sudo docker ps
IMAGE                       STATUS   PORTS                    NAMES
vaultwarden/server:latest   Up       127.0.0.1:8080->80/tcp   vaultwarden

$ curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1:8080/vault/
200
```

Accès via nginx : la page de connexion s'affiche sur `https://192.168.64.2/vault/`, sans avertissement de certificat une fois le certificat du lab approuvé sur le poste d'administration.

Sauvegarde incluant Vaultwarden :

```
$ sudo /usr/local/bin/backup.sh
processed 1108 files, 3.145 MiB in 0:01
snapshot a287a407 saved
ID        Time                 Host           Tags  Paths              Size
a287a407  2026-12-06 14:15:22  serveurubuntu  auto  /etc               3.145 MiB
                                                    /opt/vaultwarden
                                                    /var/www
```

## Ansible : idempotence (06/12/2026)
```sh
cd ansible && ansible-playbook site.yml -K
```
Résultat : second passage `ok=43 changed=0 failed=0` : le serveur est exactement conforme au code.

## Autorité de certification interne (06/12/2026)
- `https://192.168.64.2` et `https://192.168.64.2/vault/` s'ouvrent **sans alerte** dans Chrome après approbation de l'AC sur le poste d'administration.
- Second passage de `pki.yml` : aucun nouveau certificat émis pour le serveur.

## SSH renforcé (06/12/2026)
- Nouvelle connexion depuis un autre onglet : bannière légale affichée, connexion par clé acceptée (la session de secours était restée ouverte pendant l'application).

## Audit Lynis (06/12/2026)
```sh
ansible vm -K -b -m shell -a "lynis audit system --quiet > /dev/null; grep hardening_index /var/log/lynis-report.dat"
```
Résultat : 67 → 80 (rôle `hardening`) → **82** (rôle `integrity`).

## Journal d'audit (06/12/2026)
```sh
ansible vm -K -b -a "ausearch -k commandes_admin -i --just-one"
```
Résultat : la commande lancée via Ansible apparaît avec `auid=amaury` (compte d'origine conservé malgré le passage en root).

## Docker : démon durci (07/12/2026)
- `sudo docker info` : `Logging Driver: local`, `Live Restore Enabled: true`.
- `sudo docker ps` : Vaultwarden redémarré seul, `Up (healthy)`, toujours lié à `127.0.0.1:8080`.
- Second passage d'Ansible : `ok=50 changed=0 failed=0`.

## Trivy : scan de l'image Vaultwarden (07/12/2026)
```sh
sudo trivy image --severity HIGH,CRITICAL --quiet vaultwarden/server:1.37.5 | grep Total
sudo trivy image --severity HIGH,CRITICAL --quiet vaultwarden/server:1.37.5-alpine | grep Total
```
| Image | Total | HIGH | CRITICAL |
|---|---|---|---|
| `1.37.5` (Debian) | 184 | 180 | 4 |
| `1.37.5-alpine` | 9 | 9 | 0 |

Bascule sur Alpine par Ansible, conteneur recréé : `Up (healthy)`, toujours lié à `127.0.0.1:8080`. Connexion au coffre réussie, entrée existante présente : données intactes.
Leçon : la sauvegarde n'avait pas été lancée avant la bascule. À l'avenir, sauvegarde systématique avant toute modification de Vaultwarden.

## Sauvegarde hors site Backblaze B2 et timer systemd (07/12/2026)
```sh
sudo systemctl start homelab-backup.service
sudo journalctl -u homelab-backup.service -n 25 --no-pager
```
Résultat : sauvegarde locale puis copie vers B2, rétention appliquée des deux côtés, `Finished homelab-backup.service` en 10 s.

Restauration depuis B2 :
```sh
restic -r s3:https://s3.eu-central-003.backblazeb2.com/homelab-amaury-restic restore latest --target /root/restore-b2 --include /etc/nginx
sudo diff -r /etc/nginx /root/restore-b2/etc/nginx && echo IDENTIQUE
```
Résultat : `IDENTIQUE`.

Timer : `systemctl list-timers homelab-backup.timer` donne la prochaine sauvegarde le lendemain vers 3 h 30.

Incident : la clé B2 puis le mot de passe restic se sont affichés en clair (erreur de saisie dans `b2.env`, puis `cat` du mot de passe). Les deux ont été remplacés dans la foulée : clé B2 révoquée et recréée, nouveau mot de passe ajouté aux deux dépôts puis ancien retiré (`restic key list` : une seule clé par dépôt). Leçons : vérifier un fichier de secrets sans l'afficher (`awk` sur les noms et longueurs), lire un secret avec `less` plutôt que `cat`.

## Mises à jour et redémarrage (07/12/2026)
- Lynis tombé à 76 : un seul avertissement, `PKGS-7392` (paquets vulnérables). 14 mises à jour en attente, non installées par unattended-upgrades car la VM est éteinte la nuit.
- `ansible vm -b -K -m apt -a "update_cache=true upgrade=dist"`, puis `ansible vm -b -K -m reboot` (nouveau noyau 7.0.0-48).
- Après redémarrage : noyau 7.0.0-48, Vaultwarden `Up (healthy)` sans intervention, nginx et fail2ban actifs.
- Lynis : **82/100**.

## AdGuard Home : bloqueur de pub par DNS (25/12/2026)
```sh
sudo ss -tulpn | grep ':53 '
dig @192.168.64.2 doubleclick.net +short
dig @192.168.64.2 wikipedia.org +short
```
- Avant l'installation : seul `systemd-resolved` écoute sur le port 53, en `127.0.0.53` et `127.0.0.54`. L'adresse `192.168.64.2` est libre.
- `doubleclick.net` : `0.0.0.0` (bloqué). `wikipedia.org` : `185.15.58.224` (résolu).
- Après un redémarrage de la VM : mêmes réponses, sans intervention.
- Sauvegarde lancée à la main : `status=0/SUCCESS`, `/opt/adguard/conf` présent dans le snapshot.

Incident : les domaines bloqués répondaient, mais pas les autres (`timed out`).
- Mac : résolution normale. Serveur : HTTPS vers Quad9 joignable (code 400). Le problème était donc entre AdGuard et son serveur amont.
- `sudo docker logs --tail 20 adguard` : `upstream_type=bootstrap addr=1.1.1.1:53 ... i/o timeout`. AdGuard ne pouvait pas traduire le nom `cloudflare-dns.com`, faute de réponse sur le port 53 depuis un Wi-Fi public.
- Correction : serveurs amont en HTTPS désignés par leur adresse IP. Leçon : isoler chaque maillon avant de changer un réglage.

## WireGuard : tunnel VPN (25 et 26/12/2026)
```sh
ping -c 4 10.8.0.1      # depuis le Mac, tunnel actif
sudo wg show            # sur le serveur
```
- Ping dans le tunnel : 4 paquets envoyés, 4 reçus, 0 % de perte.
- Rôle Ansible : essai à blanc `changed=2` (configuration et redémarrage du tunnel), application, puis second passage `ok=6 changed=0 failed=0`.
- Après le passage d'Ansible : interface `wg0` active, port 51820, clé du Mac enregistrée.

Incident : le tunnel était actif sur le Mac, mais sans poignée de main (données envoyées, aucune reçue).
- Serveur à l'écoute : `sudo tcpdump -l --immediate-mode -ni enp0s1 udp port 51820`.
- Paquet témoin envoyé sans WireGuard (`echo test | nc -u -w1 192.168.64.2 51820`) : reçu. Le réseau et le port étaient donc bons.
- Paquets de l'appli WireGuard : aucun reçu. Le problème venait de l'appli du Mac, qui n'atteint pas une VM hébergée sur le même Mac (défaut signalé par d'autres utilisateurs).
- Contournement, pour le test seulement : un petit relais UDP sur le Mac (`127.0.0.1:51821` vers `192.168.64.2:51820`). Leçon : un paquet témoin permet de savoir quel côté est en cause.
