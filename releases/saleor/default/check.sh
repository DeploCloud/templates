#!/bin/sh
# A product with its picture, and the key that signs the logins, through the app's own API.
set -eu
url=$2
# The page is a second service: like the domain, this sends the API's paths to the app itself.
app=http://$(docker inspect "$3-saleor-1" --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'):8000
email=$(docker exec "$3-saleor-1" printenv DJANGO_SUPERUSER_EMAIL)
password=$(docker exec "$3-saleor-1" printenv DJANGO_SUPERUSER_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Host: app.example.com" -H "X-Forwarded-Proto: https" ${token:+-H "Authorization: Bearer $token"} "$app/$path" "$@"
}
# graphql <query> <variables>: its data, or why it refused.
graphql() {
  answer=$(jq -n --arg query "$1" --argjson variables "$2" '{query: $query, variables: $variables}' |
    api graphql/ -H "Content-Type: application/json" --data-binary @-)
  echo "$answer" | jq -ce 'if .errors or any(.data[]?; type == "object" and (.errors // [] | length > 0)) then error(tostring) else .data end'
}
key() { api .well-known/jwks.json | jq -re '.keys[0].n'; }
token=
token=$(graphql 'mutation($email: String!, $password: String!) { tokenCreate(email: $email, password: $password) { token errors { message } } }' \
  "$(jq -n --arg email "$email" --arg password "$password" '$ARGS.named')" | jq -re .tokenCreate.token) || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  type=$(graphql 'mutation { productTypeCreate(input: {name: "Kept type", slug: "kept-type", kind: NORMAL}) { productType { id } errors { message } } }' '{}' | jq -re .productTypeCreate.productType.id)
  category=$(graphql 'mutation { categoryCreate(input: {name: "Kept category"}) { category { id } errors { message } } }' '{}' | jq -re .categoryCreate.category.id)
  product=$(graphql 'mutation($input: ProductCreateInput!) { productCreate(input: $input) { product { id } errors { message } } }' \
    "$(jq -n --arg type "$type" --arg category "$category" --arg key "$(key)" \
      '{input: {name: "Kept product", slug: "kept-product", productType: $type, category: $category, metadata: [{key: "kept", value: $key}]}}')" | jq -re .productCreate.product.id)
  echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d |
    api graphql/ -F 'map={"0": ["variables.image"]}' -F "0=@-;filename=kept.png;type=image/png" -F "operations=$(jq -cn --arg product "$product" '{
      query: "mutation($product: ID!, $image: Upload) { productMediaCreate(input: {product: $product, image: $image, alt: \"Kept picture\"}) { media { id } errors { message } } }",
      variables: {product: $product, image: null}
    }')" | jq -e .data.productMediaCreate.media.id >/dev/null
  ;;
verify)
  product=$(graphql '{ product(slug: "kept-product") { name category { name } metadata { key value } media { alt url(size: 0) } } }' '{}' |
    jq -ce '.product | select(.name == "Kept product" and .category.name == "Kept category")') || { echo "the product is gone" >&2; exit 1; }
  [ "$(echo "$product" | jq -r '.metadata[] | select(.key == "kept") | .value')" = "$(key)" ] || { echo "the key that signs the logins changed" >&2; exit 1; }
  picture=$(echo "$product" | jq -re '.media[] | select(.alt == "Kept picture") | .url') || { echo "its picture is gone" >&2; exit 1; }
  type=$(curl -fsS -m 30 -o /dev/null -w '%{content_type}' "$url/${picture#https://app.example.com/}") || { echo "the picture's file is gone: $picture" >&2; exit 1; }
  [ "$type" = image/png ] || { echo "the picture's file is gone: $type" >&2; exit 1; }
  ;;
esac
