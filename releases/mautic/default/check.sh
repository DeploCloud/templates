#!/bin/sh
# The first setup, then a contact, a picture, a file to download and a theme, through the app's own API.
set -eu
url=$2
mautic=$3-mautic-1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 90 -H "Host: app.example.com" -H "X-Forwarded-Proto: https" "$url$path" "$@"
}
api() {
  path=$1
  shift
  web "/api/$path" -u "keeper:Kept-by-Deplo-2026" "$@"
}
case $1 in
seed)
  docker exec -u www-data -w /var/www/html "$mautic" php bin/console mautic:install --force --admin_firstname=Keeper --admin_lastname=Kept --admin_username=keeper \
    --admin_email=keeper@example.com --admin_password=Kept-by-Deplo-2026 https://app.example.com >"$work/install" 2>&1 || { cat "$work/install" >&2; exit 1; }
  # What the switches for the API on the settings page write.
  docker exec -u www-data -w /var/www/html "$mautic" php -r 'include "config/local.php"; $parameters["api_enabled"] = true; $parameters["api_enable_basic_auth"] = true;
    file_put_contents("config/local.php", "<?php\n\$parameters = ".var_export($parameters, true).";\n");'
  docker exec -u www-data -w /var/www/html "$mautic" php bin/console cache:clear >/dev/null
  api contacts/new -d firstname=Kept -d lastname=Contact -d email=kept@example.com >/dev/null
  echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$work/kept.png"
  api files/images/new -F "file=@$work/kept.png;type=image/png" >/dev/null
  printf 'Kept file' >"$work/kept.txt"
  file=$(api files/media/new -F "file=@$work/kept.txt;type=text/plain" | jq -re .file.name)
  api assets/new -d "title=Kept asset" -d storageLocation=local -d "file=$file" >/dev/null
  python3 -c '
import sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w") as theme:
    theme.writestr("config.json", "{\"name\": \"Kept theme\", \"author\": \"Keeper\", \"features\": [\"page\"]}")
    for name in ("message", "base", "page"): theme.writestr(f"html/{name}.html.twig", "Kept theme")' "$work/kept.zip"
  api themes/new -F "file=@$work/kept.zip;type=application/zip" >/dev/null
  ;;
verify)
  api "contacts?search=kept@example.com" | jq -e 'any(.contacts[]; .fields.all.firstname == "Kept" and .fields.all.lastname == "Contact")' >/dev/null || { echo "the contact is gone" >&2; exit 1; }
  image=$(api files/images | jq -re '[.files[] | select(test("^[0-9a-f]{32}\\.png$"))][0]') || { echo "the picture is gone" >&2; exit 1; }
  [ "$(web "/media/images/$image" -o /dev/null -w '%{content_type}')" = image/png ] || { echo "the picture lost its content" >&2; exit 1; }
  asset=$(api assets | jq -re '.assets[] | select(.title == "Kept asset") | .downloadUrl') || { echo "the asset is gone" >&2; exit 1; }
  [ "$(web "/${asset#*://*/}")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  api themes | jq -e '.themes | tostring | contains("Kept theme")' >/dev/null || { echo "the theme is gone" >&2; exit 1; }
  ;;
esac
