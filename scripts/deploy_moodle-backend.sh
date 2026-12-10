#!/bin/bash
set -exu

#Importamos el archivo .env
source .env

#Creamos la base de datos de Moodle (utf8mb4, como recomienda Moodle) y su usuario
mysql -u root -e "DROP DATABASE IF EXISTS $MOODLE_DB_NAME"
mysql -u root -e "CREATE DATABASE $MOODLE_DB_NAME DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"
mysql -u root -e "DROP USER IF EXISTS $MOODLE_DB_USER@'$IP_CLIENTE_MYSQL'"
mysql -u root -e "CREATE USER $MOODLE_DB_USER@'$IP_CLIENTE_MYSQL' IDENTIFIED BY '$MOODLE_DB_PASSWORD'"
mysql -u root -e "GRANT ALL PRIVILEGES ON $MOODLE_DB_NAME.* TO $MOODLE_DB_USER@'$IP_CLIENTE_MYSQL'"
mysql -u root -e "FLUSH PRIVILEGES"
