#!/bin/sh
# A notebook, a file and a setting of the page, through the app's own API.
set -eu
url=$2
token=$(docker exec "$3-jupyter-notebook-1" printenv JUPYTER_TOKEN)
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: token $token" "$url/$path" "$@"
}
setting=lab/api/settings/@jupyterlab/apputils-extension:themes
case $1 in
seed)
  api api/contents/kept.ipynb -X PUT --data '{"type": "notebook", "content": {"nbformat": 4, "nbformat_minor": 5, "metadata": {}, "cells": [
    {"id": "kept", "cell_type": "code", "metadata": {}, "execution_count": 1, "source": "print(\"Kept text\")", "outputs": [{"output_type": "stream", "name": "stdout", "text": "Kept text\n"}]}
  ]}}' >/dev/null
  api api/contents/kept.txt -X PUT --data '{"type": "file", "format": "text", "content": "Kept file"}' >/dev/null
  api "$setting" -X PUT --data '{"raw": "{\"theme\": \"JupyterLab Dark\"}"}' >/dev/null
  ;;
verify)
  api api/contents/kept.ipynb | jq -e '.content.cells[0] | (.source | contains("Kept text")) and (.outputs[0].text | contains("Kept text"))' >/dev/null || { echo "the notebook is gone" >&2; exit 1; }
  api api/contents/kept.txt | jq -e '.content == "Kept file"' >/dev/null || { echo "the file is gone" >&2; exit 1; }
  api "$setting" | jq -e '.settings.theme == "JupyterLab Dark"' >/dev/null || { echo "the setting is gone" >&2; exit 1; }
  ;;
esac
