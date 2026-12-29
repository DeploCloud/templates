#!/bin/sh
# A book with its file, in the library the app proposes, through the app's own command line.
set -eu
password=$(docker exec "$3-calibre-1" printenv PASSWORD)
[ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' -u "admin:$password" "$2/")" = 200 ] || { echo "cannot log in" >&2; exit 1; }
# calibredb refuses to work while the desktop runs: this is what it calls.
library() { docker exec -i -u abc -e HOME=/config "$3-calibre-1" calibre-debug -c "from calibre.library import db; library = db('/config/Calibre Library').new_api; $4"; }
case $1 in
seed)
  docker exec -u abc "$3-calibre-1" sh -c 'printf "Kept words" >/tmp/kept.txt'
  library "$@" "
from calibre.ebooks.metadata.book.base import Metadata
book = Metadata('Kept book', ['Keeper'])
book.comments = 'Kept text'
library.add_books([(book, {'TXT': '/tmp/kept.txt'})])"
  ;;
verify)
  found=$(library "$@" "
for book in library.search('title:\"Kept book\"'):
    print(library.field_for('authors', book), library.field_for('comments', book), library.format(book, 'TXT').decode())")
  [ "$found" = "('Keeper',) Kept text Kept words" ] || { echo "the book is gone: $found" >&2; exit 1; }
  ;;
esac
