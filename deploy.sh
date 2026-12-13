#!/usr/bin/env bash
# Runs `hg deploy` for the HyperGrid GitHub Action and reports the result.
# Inputs come from the environment (see action.yml); runnable by hand too:
#   HG_TOKEN=hgp_… INPUT_SERVER=… bash deploy.sh
set -euo pipefail

export HG_NO_UPDATE_CHECK=1
[ -n "${HG_API_URL:-}" ] || unset HG_API_URL

if [ -z "${HG_TOKEN:-}" ]; then
  echo "::error title=HyperGrid::Brak tokenu. Dodaj sekret HYPERGRID_TOKEN i przekaż go jako 'token'."
  exit 1
fi
case "$HG_TOKEN" in
  hgp_*) ;;
  *)
    echo "::error title=HyperGrid::To nie wygląda na token HyperGrid (zaczyna się od hgp_). Utwórz go w panelu: CLI → Wdrażanie z GitHuba."
    exit 1
    ;;
esac

message="${INPUT_MESSAGE:-}"
if [ -z "$message" ]; then
  subject="$(git log -1 --format=%s 2>/dev/null || true)"
  sha="${GITHUB_SHA:-}"
  message="${sha:0:7}${subject:+ $subject}"
  [ -n "$message" ] || message="GitHub Actions"
fi
# One line only: the message ends up in the history table and the run summary.
message="$(printf '%s' "$message" | tr '\r\n\t' '   ')"
message="${message:0:200}"

# The newest deployment as "id<TAB>files<TAB>deleted<TAB>bytes", empty when there is none.
latest_deployment() {
  hg deploys --json ${INPUT_SERVER:+-s "$INPUT_SERVER"} 2>/dev/null | node -e '
let raw = "";
process.stdin.on("data", (c) => (raw += c)).on("end", () => {
  const row = JSON.parse(raw || "[]")[0];
  if (row) console.log([row.id, row.filesWritten, row.filesDeleted, row.bytes].join("\t"));
});' 2>/dev/null || true
}

args=(deploy --yes -m "$message")
[ -z "${INPUT_SERVER:-}" ] || args+=(-s "$INPUT_SERVER")
[ "${INPUT_DELETE:-false}" = "true" ] || args+=(--no-delete)
[ "${INPUT_RESTART:-true}" = "true" ] || args+=(--no-restart)

# Comparing with the state before tells a new deployment from "nothing to send".
before="$(latest_deployment)"

echo "hg ${args[*]}"
set +e
hg "${args[@]}"
status=$?
set -e

out="${GITHUB_OUTPUT:-/dev/null}"
summary="${GITHUB_STEP_SUMMARY:-/dev/null}"

if [ $status -ne 0 ]; then
  case $status in
    2) hint="Akcja nie znalazła plików bota. Sprawdź opcję 'path': ma wskazywać folder z package.json albo requirements.txt." ;;
    3) hint="Token jest nieważny, odwołany albo wygasł. Utwórz nowy w panelu." ;;
    4) hint="Token nie ma dostępu do tego serwera albo tej operacji." ;;
    5) hint="Na serwerze trwa inne wdrożenie albo serwer nie jest gotowy." ;;
    *) hint="Szczegóły w logu powyżej." ;;
  esac
  echo "::error title=Wdrożenie na HyperGrid nie powiodło się::$hint"
  printf '### HyperGrid: wdrożenie nie powiodło się\n\n%s\n' "$hint" >> "$summary"
  exit $status
fi

latest="$(latest_deployment)"
if [ -n "$latest" ] && [ "${latest%%$'\t'*}" != "${before%%$'\t'*}" ]; then
  IFS=$'\t' read -r id files deleted bytes <<< "$latest"
  {
    echo "deployment=$id"
    echo "files=$files"
  } >> "$out"
  # A commit title may contain characters that mean something in Markdown.
  title="$(printf '%s' "$message" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/[][|`*_\\]/\\&/g')"
  printf '### HyperGrid: wdrożono\n\n| Pliki | Usunięte | Rozmiar | Opis |\n| --- | --- | --- | --- |\n| %s | %s | %s B | %s |\n\nCofnięcie: `hg rollback` w terminalu.\n' \
    "$files" "$deleted" "$bytes" "$title" >> "$summary"
elif command -v node > /dev/null 2>&1; then
  echo "files=0" >> "$out"
  printf '### HyperGrid\n\nSerwer miał już wszystko aktualne.\n' >> "$summary"
else
  # A self-hosted runner without Node.js: the deployment worked, its numbers are in the log.
  printf '### HyperGrid\n\nWdrożenie zakończone. Szczegóły są w logu.\n' >> "$summary"
fi
