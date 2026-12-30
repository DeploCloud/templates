#!/bin/sh
# The first setup in the browser, a site and a visit it counts, seen by the administrator through the app's own API.
# Deplo's proxy names the address twice, and the setup keeps that in its settings. The code lives in the volume.
set -eu
url=$2
browser="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36"
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 90 -A "$browser" -H "Host: app.example.com" -H "X-Forwarded-Host: app.example.com" -b "$jar" -c "$jar" "$url/$path" "$@"
}
# A step answers with the next one when it is done, and with its own page when it is not.
step() {
  action=$1
  shift
  next=$(web "index.php?action=$action" -o /dev/null -w '%{redirect_url}' "$@")
  [ -n "$next" ] || { echo "the setup stops at $action: $(web "index.php?action=$action" "$@" | sed 's/<[^>]*>//g' | grep -v '^ *$' | head -n 40)" >&2; exit 1; }
}
api() {
  method=$1
  shift
  web index.php -d module=API -d "method=$method" -d format=json -d "token_auth=${token:-}" "$@"
}
login() {
  token=$(api UsersManager.createAppSpecificTokenAuth -d userLogin=keeper -d passwordConfirmation=Kept-by-Deplo-2026 -d "description=Kept token" | jq -re .value) ||
    { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  password=$(docker exec "$3-matomo-1" printenv MATOMO_DATABASE_PASSWORD)
  web "index.php?action=welcome" >/dev/null
  web "index.php?action=systemCheck" >/dev/null
  step databaseSetup -d host=db -d username=matomo --data-urlencode "password=$password" -d dbname=matomo -d tables_prefix=matomo_ -d adapter=MYSQLI -d schema=Mariadb -d submit=Next
  web "index.php?action=tablesCreation" >/dev/null
  step setupSuperUser -d login=keeper -d password=Kept-by-Deplo-2026 -d password_bis=Kept-by-Deplo-2026 -d email=keeper@example.com -d submit=Next
  step firstWebsiteSetup --data-urlencode "siteName=Kept site" --data-urlencode url=https://kept.example.com -d timezone=UTC -d ecommerce=0 -d submit=Next
  web "index.php?action=trackingCode&site_idSite=1&site_name=Kept%20site" >/dev/null
  step finished -d submit=Continue
  web matomo.php -o /dev/null -d idsite=1 -d rec=1 --data-urlencode "action_name=Kept page" --data-urlencode url=https://kept.example.com/kept
  ;;
verify)
  login
  running=$(api API.getMatomoVersion | jq -re .value)
  image=$(docker exec "$3-matomo-1" php -r 'require "/usr/src/matomo/core/Version.php"; echo Piwik\Version::VERSION;')
  [ "$running" = "$image" ] || { echo "it still runs $running, not $image" >&2; exit 1; }
  web index.php | grep -q 'name="form_login"' || { echo "there is no login page" >&2; exit 1; }
  for file in plugins/SEO/SEO.php plugins/Live/Settings/AggregatedRealtimeReportsEnabled.php; do
    docker exec "$3-matomo-1" sh -c "[ ! -e /var/www/html/$file ] || [ -e /usr/src/matomo/$file ]" || { echo "$file is left from the old version" >&2; exit 1; }
  done
  api SitesManager.getAllSites | jq -e 'any(.[]; .name == "Kept site" and .main_url == "https://kept.example.com")' >/dev/null || { echo "the site is gone" >&2; exit 1; }
  api Live.getLastVisitsDetails -d idSite=1 -d period=range -d date=last7 | jq -e 'any(.[].actionDetails[]; .pageTitle == "Kept page")' >/dev/null || { echo "the visit is gone" >&2; exit 1; }
  ;;
esac
