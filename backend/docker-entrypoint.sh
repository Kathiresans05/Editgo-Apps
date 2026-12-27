#!/bin/sh
set -e

if [ -z "$DB_URL" ] && [ -n "$DATABASE_URL" ]; then
  case "$DATABASE_URL" in
    postgres://*|postgresql://*)
      stripped="${DATABASE_URL#*://}"
      creds="${stripped%%@*}"
      host_db="${stripped#*@}"
      if [ "$creds" != "$stripped" ]; then
        export DB_USERNAME="${DB_USERNAME:-${creds%%:*}}"
        export DB_PASSWORD="${DB_PASSWORD:-${creds#*:}}"
      fi
      export DB_URL="jdbc:postgresql://${host_db}"
      ;;
    jdbc:*)
      export DB_URL="$DATABASE_URL"
      ;;
  esac
fi

exec java -XX:MaxRAMPercentage=75.0 -jar /app/app.jar
