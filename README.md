# Práctica 1.12: Despliegue automatizado de Moodle sobre arquitectura LAMP con balanceador de carga y almacenamiento compartido NFS

## Introducción y Objetivos

El objetivo de esta práctica es automatizar el despliegue de la plataforma educativa **Moodle** sobre una **arquitectura LAMP en cuatro niveles con balanceo de carga y almacenamiento compartido**, repartiendo los servicios en **cinco máquinas independientes** y publicándola en Internet con un certificado **SSL/TLS de Let's Encrypt**.

Todo el proceso se realiza mediante **scripts de Bash**, sin intervención manual ni asistentes web:

* **Balanceador de carga**: servidor **Nginx** que recibe todo el tráfico de Internet, emite el certificado SSL/TLS con **Let's Encrypt** y reparte las peticiones entre los dos frontends.

* **Frontend 1 y Frontend 2**: servidores web con **Apache** y **PHP** (con todas las extensiones que exige Moodle). Ambos sirven el mismo Moodle, cuyo código y datos residen en directorios compartidos por **NFS**.

* **Servidor NFS**: máquina que almacena y exporta a los frontends dos directorios: el **código de Moodle** (`MOODLE_DIR`) y los **datos de Moodle** (`MOODLE_DATA`, o `moodledata`).

* **Backend**: servidor de base de datos con **MySQL**. No es accesible desde Internet; únicamente recibe conexiones de los frontends.

Moodle necesita que `moodledata` (archivos subidos por los usuarios, cachés, sesiones...) sea **idéntico en todos los frontends**, por lo que compartirlo por NFS es imprescindible en una arquitectura con varios servidores web. El código también se comparte para instalar Moodle **una sola vez**: ambos frontends sirven exactamente la misma versión y el mismo `config.php`.

Esta separación mejora la seguridad (ni los frontends, ni el NFS, ni la base de datos quedan expuestos directamente a Internet), la disponibilidad (si un frontend cae, el otro sigue atendiendo), el rendimiento (la carga se reparte entre varios servidores) y la **consistencia** (ambos frontends sirven siempre los mismos archivos).

## Arquitectura

```
                       Internet
                          │
                   80 (HTTP) / 443 (HTTPS)
                          │
               ┌──────────▼───────────┐
               │    LOAD BALANCER     │
               │  Nginx + Certbot/SSL │
               └─────┬──────────┬─────┘
                     │ 80       │ 80
          ┌──────────▼───┐  ┌───▼──────────┐
          │  FRONTEND 1  │  │  FRONTEND 2  │
          │ Apache + PHP │  │ Apache + PHP │
          │ cliente NFS  │  │ cliente NFS  │
          └───┬───────┬──┘  └──┬────────┬──┘
              │       │        │        │
              │       └───┬────┘        │
              │           │ 2049 (NFS)  │
              │   ┌───────▼────────┐    │
              │   │   NFS SERVER   │    │
              │   │ /var/www/moodle│    │
              │   │ /var/www/      │    │
              │   │   moodledata   │    │
              │   └────────────────┘    │
              │ 3306 (MySQL)            │ 3306 (MySQL)
              └──────────┬──────────────┘
                ┌────────▼─────────┐
                │     BACKEND      │
                │   MySQL Server   │
                └──────────────────┘
```

## Requisitos Previos

Antes de ejecutar los scripts se debe cumplir lo siguiente:

1. **Cinco máquinas** con sistema operativo basado en **Ubuntu** y acceso a privilegios de superusuario (`sudo`): balanceador, frontend 1, frontend 2, servidor NFS y backend. Se recomienda Ubuntu 24.04, cuyo PHP 8.3 cumple los requisitos de Moodle.

2. Un nombre de **dominio apuntando a la dirección IP pública del balanceador** (Let's Encrypt lo valida al emitir el certificado).

3. **Cortafuegos / grupos de seguridad** configurados así:

   | Máquina           | Puerto       | Origen                            |
   |-------------------|--------------|-----------------------------------|
   | Load Balancer     | 80 (HTTP)    | Cualquiera (`0.0.0.0/0`)          |
   | Load Balancer     | 443 (HTTPS)  | Cualquiera (`0.0.0.0/0`)          |
   | Frontend 1 y 2    | 80 (HTTP)    | **Solo la IP del balanceador**    |
   | Servidor NFS      | 2049 (NFS)   | **Solo las IPs de los frontends** |
   | Backend           | 3306 (MySQL) | **Solo las IPs de los frontends** |

4. **Conectividad entre las máquinas**: el balanceador debe alcanzar a los frontends por el puerto 80; los frontends, al servidor NFS por el 2049 y al backend por el 3306.

5. Una rama de Moodle que utilice el directorio `public/` (**Moodle 5.1 o superior**), ya que el VirtualHost apunta a `${MOODLE_DIR}/public`.

6. El repositorio clonado en **todas las máquinas**.

## Estructura del Repositorio

```
.
├── conf/
│   ├── load-balancer.conf.template         # Plantilla de Nginx para el balanceador
│   └── virtualhost.conf.template           # Plantilla del VirtualHost de Moodle (frontends)
├── .gitignore                              # Exclusión de archivos sensibles (.env)
├── nfs/
│   └── exports.template                    # Plantilla de /etc/exports para el servidor NFS
├── README.md                               # Documentación técnica del proyecto
├── screenshots/                            # Evidencias visuales del funcionamiento
│   ├── backend_install-lamp&deploy-moodle.png
│   ├── certificate.png
│   ├── frontend-1&2_install-lamp.png
│   ├── frontend-1&2_setup-nfs-client.png
│   ├── frontend_deploy-moodle.png
│   ├── load-balancer_install_load-balancer.png
│   ├── load-balancer_setup-letsencrypt-cert.png
│   ├── moodle_are-personal.png
│   ├── moodle_comprobaciones-del-servidor.png
│   ├── moodle.login.png
│   ├── nfs_setup-nfs-server.png
│   └── prueba-nfs_touch-ls.png
└── scripts/
    ├── .env.example                        # Plantilla de variables de entorno
    ├── install_lamp_frontend.sh            # [FRONTEND 1 y 2]: Instalación de Apache + PHP y VirtualHost de Moodle
    ├── install_lamp_backend.sh             # [BACKEND]:        Instalación de MySQL
    ├── install_load-balancer.sh            # [LOAD BALANCER]:  Instalación y configuración de Nginx
    ├── setup_letsencrypt_certificate.sh    # [LOAD BALANCER]:  Certificado SSL con Certbot
    ├── setup_nfs_server.sh                 # [NFS SERVER]:     Instalación y configuración del servidor NFS
    ├── setup_nfs_client.sh                 # [FRONTEND 1 y 2]: Montaje de los directorios compartidos
    ├── deploy_moodle-backend.sh            # [BACKEND]:        Creación de la BD y el usuario de Moodle
    └── deploy_moodle-frontend.sh           # [FRONTEND 1]:     Despliegue automatizado de Moodle
```

## Resumen del Orden de Ejecución

El orden es importante. Primero se aprovisionan las máquinas con su software base (frontends, backend y balanceador con su certificado). Después se configura el almacenamiento compartido: el servidor NFS debe estar listo **antes** de que los frontends monten los directorios. Por último se despliega Moodle: la base de datos debe existir **antes** de ejecutar el instalador, y el montaje NFS debe estar hecho **antes** de descargar Moodle, para que el código y los datos se escriban en los directorios compartidos y no en el disco local.

| Paso | Máquina          | Script                             | Qué hace                                                      |
|------|------------------|------------------------------------|---------------------------------------------------------------|
| 0    | Todas            | `.env`                             | Configuración de variables de entorno                         |
| 1    | Frontend 1 y 2   | `install_lamp_frontend.sh`         | Instala Apache, PHP, módulos y el VirtualHost de Moodle       |
| 2    | Backend          | `install_lamp_backend.sh`          | Instala MySQL y lo expone a la red                            |
| 3    | Load Balancer    | `install_load-balancer.sh`         | Instala Nginx y configura el reparto de carga                 |
| 4    | Load Balancer    | `setup_letsencrypt_certificate.sh` | Solicita el certificado SSL con Certbot                       |
| 5    | Servidor NFS     | `setup_nfs_server.sh`              | Instala el servidor NFS y exporta el código y `moodledata`    |
| 6    | Frontend 1 y 2   | `setup_nfs_client.sh`              | Monta los directorios compartidos del NFS                     |
| 7    | Backend          | `deploy_moodle-backend.sh`         | Crea la base de datos y el usuario                            |
| 8    | **Frontend 1**   | `deploy_moodle-frontend.sh`        | Descarga e instala Moodle sobre los directorios compartidos   |

## Guía de Despliegue Paso a Paso

### Paso 0: Configuración de Variables de Entorno (en todas las máquinas)

Antes de lanzar la automatización es imprescindible crear el archivo `.env` en la carpeta `scripts/` a partir de la plantilla `.env.example`. Este archivo centraliza la configuración sensible para que los scripts no contengan contraseñas en duro. Está incluido en el `.gitignore`, por lo que nunca se sube al repositorio.

```
cd scripts/
cp .env.example .env
nano .env
```

Variables que utilizan los scripts:

| Variable                                                           | Descripción                                                                      |
|--------------------------------------------------------------------|----------------------------------------------------------------------------------|
| `LETS_ENCRYPT_DOMAIN`                                              | Dominio de la web (ej. `moodle.mi-dominio.com`).                                 |
| `LETS_ENCRYPT_EMAIL`                                               | Correo de contacto para Let's Encrypt y `ServerAdmin` de Apache.                 |
| `MOODLE_DIR`                                                       | Ruta del código de Moodle, igual en frontends y NFS (ej. `/var/www/moodle`).     |
| `MOODLE_DATA`                                                      | Ruta de `moodledata`, fuera del DocumentRoot (ej. `/var/www/moodledata`).        |
| `MOODLE_BRANCH`                                                    | Rama de Moodle a clonar (5.1 o superior).                                        |
| `MOODLE_DB_HOST`                                                   | **IP privada del backend**. La usan los frontends para conectarse a MySQL.       |
| `MOODLE_DB_NAME`, `MOODLE_DB_USER`, `MOODLE_DB_PASSWORD`           | Credenciales de la base de datos de Moodle.                                      |
| `IP_CLIENTE_MYSQL`                                                 | Origen permitido para el usuario de MySQL. Debe **cubrir las IPs de ambos frontends** (ej. `10.0.1.%`). |
| `MOODLE_TITLE`, `MOODLE_SHORTNAME`                                 | Nombre completo y nombre corto del sitio.                                        |
| `MOODLE_ADMIN_USER`, `MOODLE_ADMIN_PASSWORD`, `MOODLE_ADMIN_EMAIL` | Credenciales del administrador de Moodle.                                       |
| `IP_FRONTEND_1`, `IP_FRONTEND_2`                                   | **IPs privadas de los frontends**. Las usa el balanceador para repartir el tráfico. |
| `FRONTED_NETWORK`                                                  | Red de los frontends con permiso para montar el NFS (ej. `10.0.1.0/24`).         |
| `NFS_SERVER_IP`                                                    | **IP privada del servidor NFS**. La usan los frontends para montarlo.            |

Ejemplo de `.env` (valores ficticios):

```
#Letsencrypt variables
LETS_ENCRYPT_DOMAIN=moodle.mi-dominio.com
LETS_ENCRYPT_EMAIL=admin@mi-dominio.com

#Moodle
MOODLE_DIR=/var/www/moodle
MOODLE_DATA=/var/www/moodledata
MOODLE_BRANCH=MOODLE_503_STABLE

MOODLE_DB_HOST=10.0.2.10
MOODLE_DB_NAME=moodle
MOODLE_DB_USER=moodle_user
MOODLE_DB_PASSWORD=cambia_esta_contraseña
IP_CLIENTE_MYSQL=10.0.1.%

MOODLE_TITLE="Aula Virtual"
MOODLE_SHORTNAME=aula
MOODLE_ADMIN_USER=admin
MOODLE_ADMIN_PASSWORD=cambia_esta_contraseña
MOODLE_ADMIN_EMAIL=admin@mi-dominio.com

#Balanceador de carga
IP_FRONTEND_1=10.0.1.11
IP_FRONTEND_2=10.0.1.12
FRONTED_NETWORK=10.0.1.0/24

#NFS
NFS_SERVER_IP=10.0.3.10
```

### Paso 1: Instalación de Apache y PHP en los Frontends (`scripts/install_lamp_frontend.sh`)

Este script se ejecuta **en ambos frontends**. Instala Apache y PHP con todas las extensiones que necesita Moodle, ajusta los límites de PHP y configura el VirtualHost definitivo de Moodle.

```bash
#!/bin/bash
set -exu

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
```

Puntos clave del script:

* **Extensiones PHP**: Moodle exige un conjunto concreto (`xml`, `mbstring`, `curl`, `zip`, `gd`, `intl`, `soap`, `ldap`...). Se instala `php-mysql` porque permite a PHP conectarse al MySQL **remoto** del backend; en estas máquinas **no** se instala MySQL Server.
* **Límites de PHP**: Moodle exige `max_input_vars = 5000` como mínimo, que se ajusta con `sed` tanto en el `php.ini` de Apache como en el de la CLI (necesario para el instalador por línea de comandos). Además se suben `upload_max_filesize` y `post_max_size` a 100 MB, porque por defecto PHP solo admite 2 MB y Moodle necesita subir archivos de curso.
* **Puntos de montaje**: se crean `MOODLE_DIR/public` y `MOODLE_DATA`. Son los directorios sobre los que se montará el NFS en el Paso 6; crear `public` ahora hace que el `DocumentRoot` exista y Apache arranque sin avisos.
* **VirtualHost**: se deshabilitan los sitios por defecto y se genera el VirtualHost de Moodle con `envsubst`, indicando explícitamente las variables a sustituir para que **no toque** variables propias de Apache como `${APACHE_LOG_DIR}`. Al estar tras el balanceador, que reenvía la cabecera `Host`, el `ServerName` con el dominio coincide con las peticiones recibidas.

La plantilla `conf/virtualhost.conf.template` utilizada es la siguiente:

```apache
<VirtualHost *:80>
    ServerAdmin ${LETS_ENCRYPT_EMAIL}
    ServerName ${LETS_ENCRYPT_DOMAIN}
    DocumentRoot ${MOODLE_DIR}/public

    <Directory ${MOODLE_DIR}/public>
        Options FollowSymLinks
        AllowOverride All
        Require all granted
    </Directory>

    ErrorLog ${APACHE_LOG_DIR}/error.log
    CustomLog ${APACHE_LOG_DIR}/access.log combined
</VirtualHost>
```

El `DocumentRoot` apunta a la carpeta `public/` de Moodle, de modo que el resto del código (configuración, librerías...) **no queda accesible** desde el navegador.

### Paso 2: Instalación de MySQL en el Backend (`scripts/install_lamp_backend.sh`)

Este script aprovisiona el servidor de base de datos: instala MySQL Server y lo configura para aceptar conexiones desde otras máquinas.

```bash
#!/bin/bash
set -ex

#Actualizar repositorios
apt update

#Instalamos el sistema gestor de bases de datos MySQL
apt install mysql-server -y

# Configuramos MySQL para que se pueda acceder desde cualquier host
sed -i "s/127.0.0.1/0.0.0.0/" /etc/mysql/mysql.conf.d/mysqld.cnf

# Reiniciamos el servicio de MySQL para que los cambios surtan efecto
systemctl restart mysql
```

Por defecto, MySQL solo escucha en `127.0.0.1`, por lo que rechazaría las conexiones de los frontends. El `sed` modifica `mysqld.cnf` para que escuche en todas las interfaces. La seguridad se mantiene en dos capas: el **cortafuegos** (puerto 3306 abierto solo para los frontends) y el **usuario de MySQL**, ligado a los orígenes permitidos (Paso 7).

### Paso 3: Instalación del Balanceador de Carga (`scripts/install_load-balancer.sh`)

Este script aprovisiona el balanceador: instala **Nginx** y genera su configuración a partir de la plantilla.

```bash
#!/bin/bash
set -exu

#Habilitamos la exportación automática de variables de entorno
set -a

#Importamos el archivo de variables
source .env

#Actualizamos los paquetes
apt update

#Instalamos Nginx
apt install nginx -y

# Deshabilitamos el sitio por defecto (si sigue habilitado)
if [ -L /etc/nginx/sites-enabled/default ]; then
    unlink /etc/nginx/sites-enabled/default
fi

# Reemplazamos las variables de entorno en el archivo de configuración del balanceador de carga
envsubst '${IP_FRONTEND_1} ${IP_FRONTEND_2} ${LETS_ENCRYPT_DOMAIN}' < ../conf/load-balancer.conf.template > /etc/nginx/sites-available/${LETS_ENCRYPT_DOMAIN}.conf

# Habilitamos nuestro sitio (-f sobreescribe si ya existe)
ln -sf /etc/nginx/sites-available/${LETS_ENCRYPT_DOMAIN}.conf /etc/nginx/sites-enabled/${LETS_ENCRYPT_DOMAIN}.conf

systemctl restart nginx
```

La plantilla `conf/load-balancer.conf.template` utilizada es la siguiente:

```nginx
upstream frontend_servers {
    server ${IP_FRONTEND_1};
    server ${IP_FRONTEND_2};
}

server {
    listen 80;
    server_name ${LETS_ENCRYPT_DOMAIN};

    # Moodle permite subir archivos grandes (por defecto Nginx solo admite 1 MB)
    client_max_body_size 100M;

    location / {
        proxy_pass http://frontend_servers;

        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
```

Nginx actúa como **proxy inverso** y reparte las peticiones entre los dos frontends (por defecto, en round-robin). Se indican explícitamente las variables a sustituir en `envsubst` para que **no toque** las variables propias de Nginx como `$host` o `$remote_addr`. La directiva `client_max_body_size 100M` es necesaria para Moodle: sin ella, Nginx rechazaría con un error 413 cualquier subida de más de 1 MB.

### Paso 4: Emisión del Certificado SSL en el Balanceador (`scripts/setup_letsencrypt_certificate.sh`)

Con el balanceador ya funcionando, se solicita a **Let's Encrypt** el certificado a través del cliente oficial **Certbot**.

```bash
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
```

Como el punto de entrada es el balanceador, el certificado se instala **únicamente en esta máquina**; los frontends solo reciben tráfico HTTP interno. El plugin `--nginx` de Certbot modifica automáticamente la configuración de Nginx para activar HTTPS y redirigir el tráfico HTTP, y `--non-interactive` permite emitir el certificado sin confirmaciones manuales.

### Paso 5: Configuración del Servidor NFS (`scripts/setup_nfs_server.sh`)

Este script se ejecuta **en la máquina NFS**: instala el servidor, crea los dos directorios a compartir y los exporta a los frontends.

```bash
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
```

La plantilla `nfs/exports.template` es:

```
${MOODLE_DIR} ${FRONTED_NETWORK}(rw,sync,no_root_squash,no_subtree_check)
${MOODLE_DATA} ${FRONTED_NETWORK}(rw,sync,no_root_squash,no_subtree_check)
```

Significado de las opciones:

* `rw`: los frontends pueden **leer y escribir** (necesario para instalar Moodle y para que los usuarios suban archivos a `moodledata`).
* `sync`: las escrituras se confirman solo cuando están guardadas en disco, evitando pérdida de datos.
* `no_root_squash`: el usuario `root` de los clientes conserva sus privilegios. Es necesario porque el script de despliegue se ejecuta con `sudo` y debe poder cambiar el propietario y los permisos de los archivos (`chown`, `chmod`).
* `no_subtree_check`: desactiva la comprobación de subárboles, mejorando la fiabilidad y el rendimiento.

Solo la red indicada en `FRONTED_NETWORK` puede montar los directorios, lo que, junto con el cortafuegos (puerto 2049 abierto solo para los frontends), evita accesos no autorizados. Las variables se cargan con `set -a` porque `envsubst` solo sustituye las variables **exportadas**; el resultado puede comprobarse con `cat /etc/exports` y `exportfs -v`.

### Paso 6: Configuración del Cliente NFS en los Frontends (`scripts/setup_nfs_client.sh`)

Este script se ejecuta **en ambos frontends**: monta los directorios compartidos del servidor NFS en las mismas rutas locales.

```bash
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
```

A partir de este momento, lo que Apache sirve **ya no es el contenido del disco local**, sino el del servidor NFS, idéntico para ambos frontends. Las líneas añadidas a `/etc/fstab` hacen que el montaje sea **persistente** tras reiniciar (`_netdev` indica que requiere red). El script comprueba antes de montar o escribir en `fstab`, por lo que puede relanzarse sin duplicar montajes ni líneas. Este paso debe ejecutarse **antes** del despliegue de Moodle, para que el código y los datos se escriban directamente en el directorio compartido. El montaje puede comprobarse con `df -h` o `mount | grep nfs`.

### Paso 7: Creación de la Base de Datos en el Backend (`scripts/deploy_moodle-backend.sh`)

Este script prepara en MySQL todo lo que Moodle necesita: la base de datos y un usuario dedicado.

```bash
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
```

Puntos clave del script:

* **Codificación**: la base de datos se crea con `utf8mb4` y collation `utf8mb4_unicode_ci`, como recomienda Moodle.
* **Mínimo privilegio**: el usuario solo tiene privilegios sobre `$MOODLE_DB_NAME.*` y se crea como `usuario@IP_CLIENTE_MYSQL`, de modo que **solo puede conectarse desde los frontends**. Como hay dos frontends, `IP_CLIENTE_MYSQL` debe cubrir ambas IPs (por ejemplo `10.0.1.%`).
* **Idempotencia**: los `DROP ... IF EXISTS` permiten relanzar el script y dejan siempre el entorno limpio.

### Paso 8: Despliegue de Moodle en el Frontend 1 (`scripts/deploy_moodle-frontend.sh`)

Este es el script central de la práctica: descarga Moodle y ejecuta el instalador por línea de comandos sobre los directorios compartidos.

```bash
#!/bin/bash
set -exu

#Importamos el archivo .env exportando las variables
set -a
source .env
set +a

#Vaciamos instalaciones previas SIN borrar los directorios (son puntos de montaje NFS)
find "${MOODLE_DIR:?}" -mindepth 1 -delete
find "${MOODLE_DATA:?}" -mindepth 1 -delete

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
```

> **Importante:** este script se ejecuta **solo en el Frontend 1**. Los directorios son compartidos, así que el Frontend 2 ya ve Moodle instalado sin hacer nada. Ejecutarlo también en el Frontend 2 vaciaría el código y el `config.php` compartidos y el instalador fallaría, porque la base de datos ya contiene las tablas de Moodle.
>
> Para **repetir el despliegue desde cero**, ejecuta primero `deploy_moodle-backend.sh` en el backend (que recrea la base de datos vacía) y después este script en el Frontend 1.

Puntos clave del script:

* **Directorios NFS**: `MOODLE_DIR` y `MOODLE_DATA` son puntos de montaje, y un punto de montaje no se puede borrar (`rm -rf` fallaría con "Device or resource busy"). Por eso se **vacía su contenido** con `find ... -mindepth 1 -delete`, que además elimina los archivos ocultos como `.git`. Las variables se escriben como `"${MOODLE_DIR:?}"`: si alguna estuviera vacía o sin definir en el `.env`, el script **aborta con error** en lugar de ejecutar `find` sobre el directorio actual y borrar lo que hubiera en él. Por el mismo motivo los scripts usan `set -u`, que detiene la ejecución ante cualquier variable no definida.
* **`moodledata` fuera del DocumentRoot**: los archivos subidos por los usuarios no son accesibles directamente desde la web. Pertenece a `www-data` con permisos `0770`.
* **Instalación no interactiva**: `admin/cli/install.php` se ejecuta como `www-data` para que los archivos generados (como `config.php`) tengan el propietario correcto, y con `--wwwroot=https://...` para que Moodle use HTTPS desde el principio. `--dbhost` apunta a la IP del backend, de modo que **ambos frontends comparten la misma base de datos**.
* **`$CFG->sslproxy = true`**: el balanceador termina el HTTPS y reenvía el tráfico a los frontends por HTTP. Esta opción indica a Moodle que está detrás de un proxy inverso con SSL; sin ella no detectaría la conexión segura y podría generar redirecciones incorrectas.
* **`$CFG->directorypermissions = 0770`**: permite a Moodle crear directorios dentro de `moodledata` con los permisos adecuados.
* **Permisos finales**: tras instalar, el código pasa a `root` sin permiso de escritura para el servidor web, de forma que una vulnerabilidad en la aplicación no pueda modificar el propio código fuente. Gracias a `no_root_squash`, este cambio de propietario se puede hacer desde el cliente NFS.

> **Nota:** el clonado de Moodle y los `chown`/`chmod` recursivos recorren miles de archivos a través de la red, por lo que este script tarda más que sus equivalentes con almacenamiento local.

## Verificación y Evidencias de Funcionamiento

A continuación se detallan las verificaciones realizadas para asegurar que el despliegue automático ha concluido con éxito.

### 1. Ejecución Correcta de los Scripts

Capturas de la ejecución de cada script en su máquina correspondiente, en el orden seguido en el despliegue, sin errores de sintaxis ni fallos de conexión entre las máquinas.

**Paso 1: `install_lamp_frontend.sh` (Frontend 1 y 2)**

![](./screenshots/frontend-1&2_install-lamp.png)

**Pasos 2 y 7: `install_lamp_backend.sh` y `deploy_moodle-backend.sh` (Backend)**

Una única captura recoge los dos scripts del backend: la instalación de MySQL (Paso 2) y, más adelante en el despliegue, la creación de la base de datos y el usuario de Moodle (Paso 7).

![](./screenshots/backend_install-lamp&deploy-moodle.png)

**Paso 3: `install_load-balancer.sh` (Load Balancer)**

![](./screenshots/load-balancer_install_load-balancer.png)

**Paso 4: `setup_letsencrypt_certificate.sh` (Load Balancer)**

![](./screenshots/load-balancer_setup-letsencrypt-cert.png)

**Paso 5: `setup_nfs_server.sh` (Servidor NFS)**

![](./screenshots/nfs_setup-nfs-server.png)

**Paso 6: `setup_nfs_client.sh` (Frontend 1 y 2)**

![](./screenshots/frontend-1&2_setup-nfs-client.png)

**Paso 8: `deploy_moodle-frontend.sh` (Frontend 1)**

![](./screenshots/frontend_deploy-moodle.png)

### 2. Validación del Almacenamiento Compartido NFS

Para comprobar que ambos frontends comparten los directorios, se crea un archivo con `touch` desde un frontend y se verifica con `ls` que aparece en el otro.

![](./screenshots/prueba-nfs_touch-ls.png)

* El archivo creado en un frontend aparece en el otro, lo que demuestra que el almacenamiento es compartido.

### 3. Validación de la Conexión Segura HTTPS/SSL

Inspección del certificado desde la barra del navegador, comprobando la entidad emisora.

![](./screenshots/certificate.png)

* El protocolo HTTPS funciona correctamente, la conexión está cifrada entre el cliente y el balanceador y el certificado ha sido emitido por una CA válida (Let's Encrypt).

### 4. Acceso a Moodle

Página de inicio de sesión de la plataforma desplegada, accediendo mediante el nombre de dominio configurado, que apunta al balanceador de carga.

![](./screenshots/moodle.login.png)

Tras iniciar sesión con las credenciales de administrador definidas en el `.env`, se accede al área personal.

![](./screenshots/moodle_are-personal.png)

* Moodle está funcionando bajo HTTPS a través del balanceador y se puede iniciar sesión con el usuario administrador creado por el instalador.

### 5. Comprobaciones del Servicio de Moodle

Informe de comprobaciones del servicio que realiza el propio Moodle sobre el entorno (versión de PHP, extensiones, base de datos, permisos...).

![](./screenshots/moodle_comprobaciones-del-servidor.png)

* Confirma que el servidor cumple los requisitos de Moodle (extensiones PHP y `max_input_vars` configurados en el Paso 1).