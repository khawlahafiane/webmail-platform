FROM roundcube/roundcubemail:1.6.9-apache

# Le code du depot (plugins) est integre a l'image : toute modification
# de app/plugins passe par le pipeline avant d'arriver en production
COPY app/plugins/ /var/www/html/plugins/
