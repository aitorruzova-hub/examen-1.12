#!/bin/bash
set -exu

#Importamos las variables de entorno exportándolas (envsubst solo ve las variables exportadas)
set -a
source .env
set +a

#Actualizamos el sistema
apt update -y

#Instalamos el servidor NFS
apt install -y nfs-kernel-server

#Creamos los directorios que vamos a compartir: el codigo de Moodle y moodledata
mkdir -p $MOODLE_DIR $MOODLE_DATA

#Configuramos los permisos de los directorios compartidos
chown nobody:nogroup $MOODLE_DIR $MOODLE_DATA

#Configuramos el archivo de exportación de NFS
envsubst '${MOODLE_DIR} ${MOODLE_DATA} ${FRONTED_NETWORK}' < ../nfs/exports.template > /etc/exports

#Reiniciamos el servicio NFS para aplicar los cambios
systemctl restart nfs-kernel-server
