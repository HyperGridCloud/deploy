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
message="${message:0:200}"

args=(deploy --yes -m "$message")
[ -z "${INPUT_SERVER:-}" ] || args+=(-s "$INPUT_SERVER")
[ "${INPUT_DELETE:-false}" = "true" ] || args+=(--no-delete)
[ "${INPUT_RESTART:-true}" = "true" ] || args+=(--no-restart)

echo "hg ${args[*]}"
set +e
hg "${args[@]}"
status=$?
set -e

out="${GITHUB_OUTPUT:-/dev/null}"
summary="${GITHUB_STEP_SUMMARY:-/dev/null}"

if [ $status -ne 0 ]; then
  case $status in
    3) hint="Token jest nieważny, odwołany albo wygasł. Utwórz nowy w panelu." ;;
    4) hint="Token nie ma dostępu do tego serwera albo tej operacji." ;;
    5) hint="Na serwerze trwa inne wdrożenie albo serwer nie jest gotowy." ;;
    *) hint="Szczegóły w logu powyżej." ;;
  esac
  echo "::error title=Wdrożenie na HyperGrid nie powiodło się::$hint"
  printf '### HyperGrid: wdrożenie nie powiodło się\n\n%s\n' "$hint" >> "$summary"
  exit $status
fi

# The newest deployment is the one just made (one deployment at a time per server).
history="$(hg deploys --json ${INPUT_SERVER:+-s "$INPUT_SERVER"} 2>/dev/null || echo '[]')"
latest="$(printf '%s' "$history" | node -e '
let raw = "";
process.stdin.on("data", (c) => (raw += c)).on("end", () => {
  const rows = JSON.parse(raw || "[]");
  const row = rows[0];
  if (!row) return;
  console.log([row.id, row.filesWritten, row.filesDeleted, row.bytes, row.message ?? ""].join("\t"));
});' 2>/dev/null || true)"

if [ -n "$latest" ] && printf '%s' "$latest" | grep -qF "$message"; then
  IFS=$'\t' read -r id files deleted bytes _ <<< "$latest"
  {
    echo "deployment=$id"
    echo "files=$files"
  } >> "$out"
  printf '### HyperGrid: wdrożono\n\n| Pliki | Usunięte | Rozmiar | Opis |\n| --- | --- | --- | --- |\n| %s | %s | %s B | %s |\n\nCofnięcie: `hg rollback` albo zakładka Aktywność w panelu.\n' \
    "$files" "$deleted" "$bytes" "$message" >> "$summary"
else
  echo "files=0" >> "$out"
  printf '### HyperGrid\n\nSerwer miał już wszystko aktualne.\n' >> "$summary"
fi
