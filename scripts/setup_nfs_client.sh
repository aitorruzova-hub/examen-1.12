#!/bin/bash
set -exu

#Importamos las variables de entorno
source .env

#Actualizamos el sistema
apt update -y

#Instalamos el cliente NFS
apt install -y nfs-common

#Nos aseguramos de que existen los puntos de montaje
mkdir -p $MOODLE_DIR $MOODLE_DATA

#Montamos los directorios compartidos del servidor NFS (si no estan ya montados)
mountpoint -q $MOODLE_DIR  || mount ${NFS_SERVER_IP}:${MOODLE_DIR} ${MOODLE_DIR}
mountpoint -q $MOODLE_DATA || mount ${NFS_SERVER_IP}:${MOODLE_DATA} ${MOODLE_DATA}

#Configuramos el montaje automático en el arranque del sistema (sin duplicar lineas)
grep -qs "${NFS_SERVER_IP}:${MOODLE_DIR} " /etc/fstab  || echo "${NFS_SERVER_IP}:${MOODLE_DIR} ${MOODLE_DIR} nfs defaults,_netdev 0 0" >> /etc/fstab
grep -qs "${NFS_SERVER_IP}:${MOODLE_DATA} " /etc/fstab || echo "${NFS_SERVER_IP}:${MOODLE_DATA} ${MOODLE_DATA} nfs defaults,_netdev 0 0" >> /etc/fstab

#Reiniciamos Apache para que sirva el contenido compartido
systemctl restart apache2
