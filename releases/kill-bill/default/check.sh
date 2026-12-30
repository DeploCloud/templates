#!/bin/sh
# A tenant made in Kaui, an account with an invoice, and an empty plugin; Kaui shows the account with the tenant's stored secret.
set -eu
url=$2
app=$3-killbill-1
password=$(docker exec "$app" printenv KB_ADMIN_PASSWORD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
api() {
  path=$1
  shift
  curl -sS --fail-with-body -m 60 -u "admin:$password" -H "X-Killbill-ApiKey: kept" -H "X-Killbill-ApiSecret: kept-secret" -H "X-Killbill-CreatedBy: keeper" -H "Content-Type: application/json" \
    "http://$(docker inspect "$app" --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'):8080/1.0/kb/$path" "$@" || { echo "$path failed" >&2; return 1; }
}
web() {
  path=$1
  shift
  curl -sS --fail-with-body -m 60 -b "$work/jar" -c "$work/jar" -H "X-Forwarded-Proto: https" "$url/$path" "$@" || { echo "$path failed" >&2; return 1; }
}
token() { web "$1" | grep -o 'name="csrf-token"[^>]*content="[^"]*"' | sed 's/.*content="//; s/"$//'; }
web users/sign_in -o /dev/null --data-urlencode "authenticity_token=$(token users/sign_in)" --data-urlencode "user[kb_username]=admin" --data-urlencode "user[password]=$password"
case $1 in
seed)
  web admin_tenants -o "$work/answer" --data-urlencode "authenticity_token=$(token admin_tenants/new)" -d "tenant[name]=Kept+tenant" -d "tenant[api_key]=kept" -d "tenant[api_secret]=kept-secret"
  api accounts --data '{"name": "Kept account", "externalKey": "kept", "email": "kept@example.com", "currency": "USD"}' >/dev/null
  account=$(api "accounts?externalKey=kept" | jq -re .accountId)
  api "invoices/charges/$account?autoCommit=true" --data "[{\"accountId\": \"$account\", \"amount\": 12.5, \"currency\": \"USD\", \"description\": \"Kept charge\"}]" >/dev/null
  python3 -c 'import sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w") as jar:
    jar.writestr("META-INF/MANIFEST.MF", "Manifest-Version: 1.0\nBundle-ManifestVersion: 2\nBundle-SymbolicName: kept-plugin\nBundle-Version: 1.0.0\n\n")' "$work/kept.jar"
  docker exec -i "$app" sh -c 'cd /var/lib/killbill/bundles/plugins && mkdir -p java/kept-plugin/1.0.0 && cat >java/kept-plugin/1.0.0/kept-plugin-1.0.0.jar' <"$work/kept.jar"
  # Kill Bill looks for plugins when it starts.
  docker restart "$app" >/dev/null
  for _ in $(seq 90); do
    api pluginsInfo >/dev/null 2>&1 && break
    sleep 2
  done
  api pluginsInfo >/dev/null
  ;;
verify)
  account=$(api "accounts?externalKey=kept" | jq -re 'select(.name == "Kept account") | .accountId') || { echo "the account is gone" >&2; exit 1; }
  api "accounts/$account/invoices?includeInvoiceComponents=true" | jq -e 'any(.[]; .amount == 12.5 and any(.items[]; .description == "Kept charge"))' >/dev/null || { echo "its invoice is gone: $(api "accounts/$account/invoices")" >&2; exit 1; }
  api pluginsInfo | jq -e 'any(.[]; .pluginName == "kept-plugin" and .version == "1.0.0")' >/dev/null || { echo "the plugin is gone: $(api pluginsInfo)" >&2; exit 1; }
  web tenants -o /dev/null
  web "accounts/$account" | grep -q "Kept account" || { echo "Kaui does not show the account" >&2; exit 1; }
  ;;
esac
