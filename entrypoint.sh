#!/bin/sh
# Runs on every container start, never during the image build:
# migrations and static collection need the database and the runtime
# environment, and must not be baked into a layer.
set -e

echo "==> Applying database migrations"
python manage.py migrate --noinput

echo "==> Collecting static files"
python manage.py collectstatic --noinput

echo "==> Starting: $*"
exec "$@"
