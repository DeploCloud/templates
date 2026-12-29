#!/bin/sh
# A notebook and a data file it reads, and the user's settings with a provider's key, through the app's own API.
set -eu
url=$2
box=$3-marimo-1
password=$(docker exec "$box" printenv MARIMO_TOKEN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer $password" -H "Marimo-Server-Token: ${token:-}" "$url/$path" "$@"
}
page=$(api "") || { echo "cannot log in" >&2; exit 1; }
token=$(echo "$page" | grep -oE '"serverToken": *"[^"]*"' | head -n 1 | cut -d '"' -f 4)
case $1 in
seed)
  api api/files/create -F path=/app/data -F type=file -F name=kept.csv -F "file=@-;filename=kept.csv;type=text/csv" <<'CSV' | jq -e .success >/dev/null
name,value
Kept row,42
CSV
  api api/files/create -F path=/app/data -F type=notebook -F name=kept.py -F "file=@-;filename=kept.py;type=text/x-python" <<'PY' | jq -e .success >/dev/null
import marimo

app = marimo.App()


@app.cell
def _():
    import csv

    print("Kept result", next(csv.DictReader(open("/app/data/kept.csv")))["value"])
    return


if __name__ == "__main__":
    app.run()
PY
  api api/kernel/save_user_config -H "Content-Type: application/json" \
    --data '{"config": {"display": {"theme": "dark"}, "ai": {"open_ai": {"api_key": "Kept-by-Deplo-2026"}}}}' | jq -e .success >/dev/null
  ;;
verify)
  api api/home/workspace_files -H "Content-Type: application/json" --data '{"includeMarkdown": false}' | jq -e 'any(.files[]; .name == "kept.py")' >/dev/null ||
    { echo "the notebook is gone" >&2; exit 1; }
  docker exec "$box" python /app/data/kept.py | grep -q "Kept result 42" || { echo "the notebook does not run any more" >&2; exit 1; }
  settings=$(api "api/files/download?path=/home/appuser/.config/marimo/marimo.toml") || { echo "the settings are gone" >&2; exit 1; }
  echo "$settings" | grep -q 'theme = "dark"' || { echo "the settings are not the user's: $settings" >&2; exit 1; }
  echo "$settings" | grep -q 'api_key = "Kept-by-Deplo-2026"' || { echo "the provider's key is gone" >&2; exit 1; }
  ;;
esac
