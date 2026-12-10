#!/bin/bash
set -ex

#Importamos el archivo .env exportando las variables
set -a
source .env
set +a

#Actualizamos los repositorios
apt update

#Instalamos apache
apt install apache2 -y

#Instalamos PHP y las extensiones que necesita Moodle (en los frontends NO se instala MySQL Server)
apt install php libapache2-mod-php php-mysql php-xml php-mbstring php-curl php-zip php-gd php-intl php-soap php-ldap php-cli git unzip curl -y

#Moodle exige max_input_vars como minimo 5000
sed -i 's/^;\?\s*max_input_vars.*/max_input_vars = 5000/' /etc/php/*/apache2/php.ini
sed -i 's/^;\?\s*max_input_vars.*/max_input_vars = 5000/' /etc/php/*/cli/php.ini

#Permitimos subir archivos de hasta 100 MB (por defecto PHP solo admite 2 MB)
sed -i 's/^;\?\s*upload_max_filesize.*/upload_max_filesize = 100M/' /etc/php/*/apache2/php.ini
sed -i 's/^;\?\s*post_max_size.*/post_max_size = 100M/' /etc/php/*/apache2/php.ini

#Habilitamos el modulo rewrite de Apache
a2enmod rewrite

#Creamos los puntos de montaje del NFS (el DocumentRoot incluido, para que Apache arranque sin avisos)
mkdir -p $MOODLE_DIR/public $MOODLE_DATA

#Deshabilitamos los virtual hosts por defecto de Apache
a2dissite 000-default.conf
a2dissite default-ssl.conf

#Creamos el virtual host de Moodle a partir del template
envsubst '${LETS_ENCRYPT_DOMAIN} ${LETS_ENCRYPT_EMAIL} ${MOODLE_DIR}' \
  < ../conf/virtualhost.conf.template \
  > "/etc/apache2/sites-available/${LETS_ENCRYPT_DOMAIN}.conf"

#Habilitamos el virtual host
a2ensite ${LETS_ENCRYPT_DOMAIN}.conf

#Reiniciamos Apache para aplicar los cambios
systemctl restart apache2
