#!/bin/sh
# ▄▀█ █▀▀
# █▀█ █▄▄ >_  amaury chaume · admin sys & réseaux

# /usr/local/bin/backup.sh
# Sauvegarde chiffrée et incrémentale avec restic, lancée chaque nuit par un timer systemd
# (Persistent=true : rattrapée au démarrage si le serveur était éteint).
# Le mot de passe du dépôt est dans /root/.restic/password (chmod 600, jamais versionné).
set -e

export RESTIC_REPOSITORY=/srv/backup/restic
export RESTIC_PASSWORD_FILE=/root/.restic/password

# Copie cohérente de la base Vaultwarden : copier une base SQLite en cours
# d'écriture peut donner un fichier corrompu, .backup fait une copie propre.
sqlite3 /opt/vaultwarden/data/db.sqlite3 ".backup '/opt/vaultwarden/data/db-backup.sqlite3'"

restic backup /etc /var/www /opt/vaultwarden /opt/adguard/conf --tag auto

# Rétention : 7 quotidiennes, 4 hebdomadaires, 6 mensuelles
restic forget --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune

# Copie hors site : Backblaze B2 (région EU Central), même chiffrement restic de bout en bout.
# Clés d'accès dans /root/.restic/b2.env (chmod 600, jamais versionné), limitées à ce seul bucket.
B2_REPO=s3:https://s3.eu-central-003.backblazeb2.com/homelab-amaury-restic
if [ ! -f /root/.restic/b2.env ]; then
  echo "ERREUR : /root/.restic/b2.env manquant, pas de copie hors site" >&2
  exit 1
fi
set -a; . /root/.restic/b2.env; set +a
restic -r "$B2_REPO" copy --from-repo "$RESTIC_REPOSITORY" --from-password-file "$RESTIC_PASSWORD_FILE"
restic -r "$B2_REPO" forget --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune
