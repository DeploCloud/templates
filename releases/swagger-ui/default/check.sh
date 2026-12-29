#!/bin/sh
# It keeps nothing: the page, its program and the address of the API it shows are all there is.
set -eu
curl -fsS -m 30 "$2/" | grep -q "<title>Swagger UI" || { echo "the page is not the app's" >&2; exit 1; }
curl -fsS -m 60 "$2/swagger-ui-bundle.js" | grep -q "SwaggerUIBundle" || { echo "its program does not load" >&2; exit 1; }
api=$(docker exec "$3-swagger-ui-1" printenv SWAGGER_JSON_URL)
curl -fsS -m 30 "$2/swagger-initializer.js" | grep -qF "\"$api\"" || { echo "it does not show the chosen API" >&2; exit 1; }
