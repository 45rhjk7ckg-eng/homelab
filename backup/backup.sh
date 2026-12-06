#!/bin/sh
# /usr/local/bin/backup.sh
# Sauvegarde chiffrée et incrémentale avec restic, lancée chaque nuit par cron.
# Le mot de passe du dépôt est dans /root/.restic/password (chmod 600, jamais versionné).
set -e

export RESTIC_REPOSITORY=/srv/backup/restic
export RESTIC_PASSWORD_FILE=/root/.restic/password

# Copie cohérente de la base Vaultwarden : copier une base SQLite en cours
# d'écriture peut donner un fichier corrompu, .backup fait une copie propre.
sqlite3 /opt/vaultwarden/data/db.sqlite3 ".backup '/opt/vaultwarden/data/db-backup.sqlite3'"

restic backup /etc /var/www /opt/vaultwarden --tag auto

# Rétention : 7 quotidiennes, 4 hebdomadaires, 6 mensuelles
restic forget --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune
