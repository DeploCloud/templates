#!/bin/sh
# An account with a book of its own, reviewed and in a collection, a body weight and the key of another app, through the app's own API.
set -eu
url=$2
ask() {
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" -H "Content-Type: application/json" "$url/backend/graphql" \
    --data "$(jq -n --arg query "$1" --argjson input "${2:-null}" '{query: $query, variables: {input: $input}}')" | jq -ce 'if .errors then error(.errors | tostring) else .data end'
}
login() {
  token=$(ask 'mutation ($input: AuthUserInput!) { loginUser(input: $input) { ... on ApiKeyResponse { apiKey } } }' \
    '{"password": {"username": "keeper", "password": "Kept-by-Deplo-2026"}}' | jq -re .loginUser.apiKey) || { echo "cannot log in" >&2; exit 1; }
}
collection() {
  ask 'query { userCollectionsList { response { name count description } } }' | jq -e '.userCollectionsList.response[] | select(.name == "Kept collection" and .count == 1)' >/dev/null
}
case $1 in
seed)
  ask 'mutation ($input: RegisterUserInput!) { registerUser(input: $input) { ... on StringIdObject { id } } }' \
    '{"data": {"password": {"username": "keeper", "password": "Kept-by-Deplo-2026"}}}' | jq -re .registerUser.id >/dev/null
  login
  user=$(ask 'query { userDetails { ... on UserDetails { id } } }' | jq -re .userDetails.id)
  assets='{"s3Images": [], "s3Videos": [], "remoteImages": [], "remoteVideos": []}'
  book=$(ask 'mutation ($input: CreateCustomMetadataInput!) { createCustomMetadata(input: $input) { id } }' \
    "{\"lot\": \"BOOK\", \"title\": \"Kept book\", \"description\": \"Kept text\", \"assets\": $assets, \"bookSpecifics\": {\"pages\": 42}}" | jq -re .createCustomMetadata.id)
  ask 'mutation ($input: CreateOrUpdateReviewInput!) { createOrUpdateReview(input: $input) { id } }' \
    "{\"entityId\": \"$book\", \"entityLot\": \"METADATA\", \"text\": \"Kept review\", \"rating\": \"80\"}" >/dev/null
  # The description of the collection says which book it is.
  ask 'mutation ($input: CreateOrUpdateCollectionInput!) { createOrUpdateCollection(input: $input) { id } }' "{\"name\": \"Kept collection\", \"description\": \"$book\"}" >/dev/null
  ask 'mutation ($input: ChangeCollectionToEntitiesInput!) { deployAddEntitiesToCollectionJob(input: $input) }' \
    "{\"creatorUserId\": \"$user\", \"collectionName\": \"Kept collection\", \"entities\": [{\"entityId\": \"$book\", \"entityLot\": \"METADATA\"}]}" >/dev/null
  ask 'mutation ($input: UserMeasurementInput!) { createOrUpdateUserMeasurement(input: $input) }' \
    "{\"name\": \"Kept weight\", \"timestamp\": \"2026-01-04T10:00:00Z\", \"information\": {\"assets\": $assets, \"statistics\": [{\"name\": \"weight\", \"value\": \"72.5\"}]}}" >/dev/null
  ask 'mutation ($input: CreateOrUpdateUserIntegrationInput!) { createOrUpdateUserIntegration(input: $input) }' \
    '{"name": "Kept shelf", "provider": "AUDIOBOOKSHELF", "isDisabled": true, "extraSettings": {"disableOnContinuousErrors": false}, "providerSpecifics": {"audiobookshelfBaseUrl": "https://shelf.example.com", "audiobookshelfToken": "Kept-secret-2026"}}' >/dev/null
  for _ in $(seq 30); do
    ! collection || exit 0
    sleep 1
  done
  echo "the book does not get into the collection" >&2
  exit 1
  ;;
verify)
  login
  collection || { echo "the collection is gone" >&2; exit 1; }
  book=$(ask 'query { userCollectionsList { response { name description } } }' | jq -re '.userCollectionsList.response[] | select(.name == "Kept collection") | .description')
  ask "query { metadataDetails(metadataId: \"$book\") { response { title description bookSpecifics { pages } } } }" |
    jq -e '.metadataDetails.response | .title == "Kept book" and .description == "<p>Kept text</p>" and .bookSpecifics.pages == 42' >/dev/null || { echo "the book is gone" >&2; exit 1; }
  ask "query { userMetadataDetails(metadataId: \"$book\") { response { reviews { textOriginal rating } collections { details { collectionName } } } } }" |
    jq -e '.userMetadataDetails.response | any(.reviews[]; .textOriginal == "Kept review") and any(.collections[]; .details.collectionName == "Kept collection")' >/dev/null || { echo "its review is gone" >&2; exit 1; }
  ask 'query ($input: UserMeasurementsListInput!) { userMeasurementsList(input: $input) { response { name information { statistics { name value } } } } }' '{}' |
    jq -e '.userMeasurementsList.response[] | select(.name == "Kept weight") | .information.statistics[] | select(.name == "weight" and .value == "72.5")' >/dev/null || { echo "the weight is gone" >&2; exit 1; }
  ask 'query { userIntegrations { name providerSpecifics { audiobookshelfToken } } }' |
    jq -e '.userIntegrations[] | select(.name == "Kept shelf" and .providerSpecifics.audiobookshelfToken == "Kept-secret-2026")' >/dev/null || { echo "the key of the other app is gone" >&2; exit 1; }
  ;;
esac
