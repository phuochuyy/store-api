#!/bin/bash
# Starts a PostgreSQL server that follows the one at $PRIMARY_HOST. The first time, it copies that server.
set -e

if [ ! -s "$PGDATA/PG_VERSION" ]; then
  # -R makes the copy a standby and stores how to reach the primary, password included.
  until pg_basebackup --host "$PRIMARY_HOST" --username "$PGUSER" --pgdata "$PGDATA" --wal-method stream -R; do
    echo "Waiting for the primary..."
    find "$PGDATA" -mindepth 1 -delete # what a copy that stopped halfway left
    sleep 2
  done
  chmod 700 "$PGDATA"
fi

exec postgres
