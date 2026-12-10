#!/bin/bash
set -ex

#Importamos el archivo .env exportando las variables
set -a
source .env
set +a

#Vaciamos instalaciones previas SIN borrar los directorios (son puntos de montaje NFS)
find $MOODLE_DIR -mindepth 1 -delete
find $MOODLE_DATA -mindepth 1 -delete

#Descargamos el codigo fuente de Moodle
git clone -b $MOODLE_BRANCH https://github.com/moodle/moodle.git $MOODLE_DIR

#Otorgamos permisos a www-data sobre moodledata
chown -R www-data:www-data $MOODLE_DATA
chmod -R 0770 $MOODLE_DATA

#Otorgamos permisos temporales a www-data sobre el codigo para poder instalar
chown -R www-data:www-data $MOODLE_DIR
chmod -R 0755 $MOODLE_DIR

#Instalamos Moodle usando la interfaz de línea de comandos de Moodle
cd $MOODLE_DIR
sudo -u www-data /usr/bin/php admin/cli/install.php \
  --non-interactive \
  --agree-license \
  --lang=es \
  --wwwroot=https://$LETS_ENCRYPT_DOMAIN \
  --dataroot=$MOODLE_DATA \
  --dbtype=mysqli \
  --dbhost="$MOODLE_DB_HOST" \
  --dbname="$MOODLE_DB_NAME" \
  --dbuser="$MOODLE_DB_USER" \
  --dbpass="$MOODLE_DB_PASSWORD" \
  --fullname="$MOODLE_TITLE" \
  --shortname="$MOODLE_SHORTNAME" \
  --adminuser="$MOODLE_ADMIN_USER" \
  --adminpass="$MOODLE_ADMIN_PASSWORD" \
  --adminemail="$MOODLE_ADMIN_EMAIL"

#Permitimos que Moodle cree directorios en moodledata con los permisos adecuados
sed -i '/^require_once/i $CFG->directorypermissions = 0770;' $MOODLE_DIR/config.php

#Indicamos a Moodle que hay un proxy inverso que termina el HTTPS (el balanceador)
sed -i '/^require_once/i $CFG->sslproxy = true;' $MOODLE_DIR/config.php

#Verificamos que las dos lineas se han agregado correctamente
grep -q "directorypermissions = 0770" $MOODLE_DIR/config.php
grep -q "sslproxy = true" $MOODLE_DIR/config.php

#Dejamos el codigo como root y sin permiso de escritura para el servidor web
chown -R root $MOODLE_DIR
chmod -R 0755 $MOODLE_DIR

#Reiniciamos Apache
systemctl restart apache2
