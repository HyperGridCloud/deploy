#!/usr/bin/env bash
# Runs deploy.sh against a stub `hg`: bash tests/deploy.test.sh
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
cat > "$tmp/bin/hg" <<'STUB'
#!/usr/bin/env bash
if [ "$1" = deploys ]; then cat "$STUB/history.json"; exit 0; fi
printf '%s\n' "$@" > "$STUB/args"
[ ! -f "$STUB/next.json" ] || cp "$STUB/next.json" "$STUB/history.json"
exit "$(cat "$STUB/exit")"
STUB
chmod +x "$tmp/bin/hg"
export PATH="$tmp/bin:$PATH" STUB="$tmp" GITHUB_OUTPUT="$tmp/out" GITHUB_STEP_SUMMARY="$tmp/summary"

failed=0
check() { # name, expected, actual
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$2], got [$3]"; failed=1; fi
}
has() { # name, file, text
  if grep -qF -- "$3" "$2"; then echo "ok   $1"; else echo "FAIL $1: no [$3] in $(cat "$2")"; failed=1; fi
}
run() { # env assignments…; sets $status
  : > "$GITHUB_OUTPUT"; : > "$GITHUB_STEP_SUMMARY"; : > "$tmp/args"
  status=0
  env GITHUB_SHA=abcdef0123456 "$@" bash "$root/deploy.sh" > "$tmp/log" 2>&1 || status=$?
}
old='[{"id":"old","filesWritten":9,"filesDeleted":0,"bytes":5}]'
new='[{"id":"new","filesWritten":2,"filesDeleted":1,"bytes":77},{"id":"old"}]'
echo 0 > "$tmp/exit"

run HG_TOKEN=; check "no token fails" 1 "$status"; has "no token explains" "$tmp/log" "Brak tokenu"
run HG_TOKEN=abc; check "wrong token fails" 1 "$status"

echo "$old" > "$tmp/history.json"; echo "$new" > "$tmp/next.json"
run HG_TOKEN=hgp_x INPUT_SERVER=srv INPUT_MESSAGE='fix | <b> `x`'
check "deploy succeeds" 0 "$status"
has "deployment output" "$GITHUB_OUTPUT" "deployment=new"
has "files output" "$GITHUB_OUTPUT" "files=2"
has "summary escapes the title" "$GITHUB_STEP_SUMMARY" 'fix \| &lt;b> \`x\`'
check "keeps remote files by default" "deploy --yes -m fix | <b> \`x\` -s srv --no-delete" "$(paste -sd' ' "$tmp/args")"

rm "$tmp/next.json"
run HG_TOKEN=hgp_x INPUT_MESSAGE=same
check "nothing to send: no deployment" "files=0" "$(cat "$GITHUB_OUTPUT")"
has "nothing to send: summary" "$GITHUB_STEP_SUMMARY" "aktualne"

echo '[]' > "$tmp/history.json"; echo "$new" > "$tmp/next.json"
run HG_TOKEN=hgp_x INPUT_DELETE=true INPUT_RESTART=false INPUT_MESSAGE=$'a\nb'
has "first deployment" "$GITHUB_OUTPUT" "deployment=new"
check "delete and no restart" "deploy --yes -m a b --no-restart" "$(paste -sd' ' "$tmp/args")"

for code in 3 4 5 1; do
  echo "$code" > "$tmp/exit"; run HG_TOKEN=hgp_x; check "exit code $code passes through" "$code" "$status"
done
has "failure in summary" "$GITHUB_STEP_SUMMARY" "nie powiodło się"
exit "$failed"
