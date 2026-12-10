#!/bin/bash
set -exu

set -a
source .env

#Realizamos la instalación y actualización de snapd
snap install core
snap refresh core

#Eliminamos si existe la versión anterior de Certbot
apt remove certbot -y

#Instalamos el cliente de Certbot
snap install --classic certbot

#Creamos un alias para el comando certbot
ln -fs /snap/bin/certbot /usr/bin/certbot

#Ejecutamos el comando para obtener el certificado SSL de Let's Encrypt
certbot --nginx -m $LETS_ENCRYPT_EMAIL --agree-tos --no-eff-email -d $LETS_ENCRYPT_DOMAIN --non-interactive
