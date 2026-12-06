FROM roundcube/roundcubemail:1.6.9-apache

# Mise a jour des paquets du systeme : corrige les CVE deja patchees en amont
RUN apt-get update \
    && apt-get upgrade -y --no-install-recommends \
    && rm -rf /var/lib/apt/lists/*

# Le code du depot (plugins) est integre a l'image : toute modification
# de app/plugins passe par le pipeline avant d'arriver en production
COPY app/plugins/ /var/www/html/plugins/
