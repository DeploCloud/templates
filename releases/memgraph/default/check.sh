#!/bin/sh
# A graph with an index, a stored trigger and a second user, through the database's own client, signed in with its password.
set -eu
db=$3-memgraph-1
query() {
  user=$1 password=$2
  docker exec -i "$db" mgconsole --username "$user" --password "$password" --output-format csv
}
password=$(docker exec "$db" printenv MEMGRAPH_PASSWORD)
admin() { query memgraph "$password"; }
curl -fsS -m 30 "$2/" | grep -qi "memgraph" || { echo "Memgraph Lab does not answer" >&2; exit 1; }
! echo "RETURN 1;" | query memgraph wrong >/dev/null 2>&1 || { echo "it lets in a wrong password" >&2; exit 1; }
case $1 in
seed)
  admin <<'CYPHER'
CREATE INDEX ON :Kept(name);
CREATE TRIGGER kept ON () CREATE BEFORE COMMIT EXECUTE UNWIND createdVertices AS v SET v.marked = "Kept mark";
CREATE (:Kept {name: "Keeper"})-[:KEEPS {since: 2026}]->(:Kept {name: "Kept thing"});
CREATE USER keeper IDENTIFIED BY "Kept-by-Deplo-2026";
CYPHER
  ;;
verify)
  thing=$(echo 'MATCH (:Kept {name: "Keeper"})-[k:KEEPS {since: 2026}]->(t:Kept) RETURN t.name, t.marked;' | query keeper Kept-by-Deplo-2026) || { echo "the second user cannot log in" >&2; exit 1; }
  echo "$thing" | grep -q "Kept thing.*Kept mark" || { echo "the graph is gone: $thing" >&2; exit 1; }
  echo "SHOW INDEX INFO;" | admin | grep -q "Kept.*name" || { echo "the index is gone" >&2; exit 1; }
  echo "SHOW TRIGGERS;" | admin | grep -q "Kept mark" || { echo "the trigger is gone" >&2; exit 1; }
  ;;
esac
