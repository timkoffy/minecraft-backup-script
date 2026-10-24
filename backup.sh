#!/bin/bash

#
# config parsing
#
IFS="="
while read -r name value; do
    declare $name=${value//\"/}
done < config

# normalization paths
SERVER_DOCKER_DIR="${SERVER_DOCKER_DIR%/}"
SERVER_DATA_DIR="${SERVER_DATA_DIR%/}"
BACKUP_DIR="${BACKUP_DIR%/}"

BACKUP_FILEPATH="${BACKUP_DIR}/backup_$(date +%Y-%m-%d_%H-%M).tar.gz"

echo "starting backup to $BACKUP_FILEPATH"

#
# backup directory preparing
#
if [ ! -d "$BACKUP_DIR" ]; then 
    echo "creating backup directory $BACKUP_DIR/"
fi

mkdir -p "$BACKUP_DIR"

if [ $? -ne 0 ]; then
    echo "ERROR: cannot create backup directory!"
    exit 1
fi

# todo: check if backup is inside server dir

echo "backup directory is ready."

#
# server directory preparing
# 
if [ ! -d "$SERVER_DATA_DIR" ]; then
    echo "ERROR: server directory not exists!"
    exit 1
fi

if [ -z '$(ls -a $SERVER_DATA_DIR)' ]; then
    echo "ERROR: server directory is empty!"
    exit 1
fi

echo "server directory is ready."

#
# stopping server
#
echo "stopping server..."
if ! docker compose --project-directory "$SERVER_DOCKER_DIR" down; then
    echo "ERROR: while stopping server!"
    exit 1
fi

#
# archiving server state
#
echo "archiving..."
tar -cf "$BACKUP_FILEPATH" \
    -C "$(dirname "$SERVER_DATA_DIR")" \
    "$(basename "$SERVER_DATA_DIR")"

if [ $? -ne 0 ]; then 
    if ! docker compose --project-directory "$SERVER_DOCKER_DIR" up -d; then
        echo "ERROR: while archiving and restarting server!"
        exit 1
    fi

    echo "ERROR: server is active but backup not created!"
    exit 1
fi

#
# restarting server
#
docker compose --project-directory "$SERVER_DOCKER_DIR" up -d

if [ $? -ne 0 ]; then 
    echo "ERROR: backup created, but error while restarting server, exiting..."
    exit 1
fi

echo "backup successfully created!"
