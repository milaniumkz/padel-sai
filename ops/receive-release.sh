#!/usr/bin/env bash
# Installed on the dedicated VPS as root-owned script. Restricted SSH key can only call it.
set -Eeuo pipefail
umask 077
BASE=/opt/padel-sai
cd "$BASE"
exec 9>"$BASE/deploy.lock"
flock -n 9 || { echo "Deployment already running"; exit 2; }
[[ "${SSH_ORIGINAL_COMMAND:-}" == deploy ]] || { echo "Command prohibited"; exit 3; }
incoming=$(mktemp -d "$BASE/incoming.XXXXXX")
trap 'rm -rf -- "$incoming"' EXIT
mkdir -p releases backups
# Bound input and reject archive traversal/special files/symlinks.
head -c 1800000001 > "$incoming/bundle.tar"
[[ $(stat -c %s "$incoming/bundle.tar") -le 1800000000 ]]
python3 - "$incoming" <<'PY'
import sys,tarfile,pathlib
d=pathlib.Path(sys.argv[1])
with tarfile.open(d/'bundle.tar','r:') as t:
    for m in t.getmembers():
        p=pathlib.PurePosixPath(m.name)
        if p.is_absolute() or '..' in p.parts or not (m.isfile() or m.isdir()):
            raise SystemExit('Unsafe archive entry')
    t.extractall(d/'payload',filter='data')
PY
rm "$incoming/bundle.tar"
cd "$incoming/payload"
sha256sum -c SHA256SUMS --quiet
mapfile -t identity < image-identity.txt
[[ ${#identity[@]} == 3 && ${identity[2]} =~ ^[a-f0-9]{40}$ && ${identity[0]} == "padel-sai-api:${identity[2]}" && ${identity[1]} =~ ^sha256:[a-f0-9]{64}$ ]]
sha="${identity[2]}"; image="${identity[0]}"
[[ -f compose.production.yaml && -f web/index.html && -f web/main.dart.js ]]
# Immutable app image and identity checked before changing runtime.
gzip -dc padel-sai-api.tar.gz | docker load >/dev/null
[[ $(docker image inspect --format '{{.Id}}' "$image") == "${identity[1]}" ]]
[[ $(docker image inspect --format '{{ index .Config.Labels "org.opencontainers.image.revision" }}' "$image") == "$sha" ]]
old=$(readlink -f "$BASE/current" || true)
if [[ ! -d "$old" || "$old" == "$BASE/current" ]]; then old=; fi
if [[ -n "$old" && "$old" == "$BASE/releases/$sha" ]]; then
    echo "Already active: $sha"; exit 0
fi
compose() {
    local release=$1; shift
    SAI_IMAGE="padel-sai-api:$(basename "$release")" docker compose --project-name padel-sai --project-directory "$BASE" --env-file "$BASE/.env" -f "$release/compose.production.yaml" -f "$BASE/compose.host.yaml" "$@"
}
# Verify recoverability before any migration of a populated existing database.
if [[ -n "$old" ]]; then
    stamp=$(date -u +%Y%m%dT%H%M%SZ)
    backup="$BASE/backups/pre-$stamp-$(basename "$old").dump"
    [[ $(df -PB1 "$BASE" | awk 'NR==2 {print $4}') -gt 2147483648 ]]
    compose "$old" exec -T db pg_dump -U padel_sai -d padel_sai -Fc > "$backup"
    sha256sum "$backup" > "$backup.sha256"
    test -s "$backup"
    restoredb="sai_restore_${stamp//[^0-9]/}"
    compose "$old" exec -T db createdb -U padel_sai "$restoredb"
    if ! compose "$old" exec -T db pg_restore -U padel_sai --exit-on-error -d "$restoredb" < "$backup"; then
        compose "$old" exec -T db dropdb -U padel_sai "$restoredb" || true
        echo "Backup restore verification failed; deployment stopped"; exit 5
    fi
    compose "$old" exec -T db psql -U padel_sai -d "$restoredb" -Atc 'SELECT 1' | grep -qx 1
    compose "$old" exec -T db dropdb -U padel_sai "$restoredb"
    echo "Pre-release backup verified: $stamp"
fi
release="$BASE/releases/$sha"
mkdir -p "$release"
install -m 600 compose.production.yaml "$release/compose.production.yaml"
mkdir -p "$release/web"
cp -a web/. "$release/web/"
chmod -R a+rX "$release/web"
chmod 755 "$BASE/releases" "$release"
# Set up database, execute migration, then activate app; keep old web until health gate.
compose "$release" config --quiet
if ! compose "$release" up -d --wait --wait-timeout 180; then
    echo "New runtime health gate failed; attempt previous application, preserve DB and backup."
    if [[ -n "$old" ]]; then compose "$old" up -d --wait --wait-timeout 180 || true; fi
    exit 6
fi
if ! curl -fsS --max-time 10 http://127.0.0.1:3000/api/v1/health | grep -q '"ok":true'; then
    if [[ -n "$old" ]]; then compose "$old" up -d --wait --wait-timeout 180 || true; fi
    exit 7
fi
ln -s "$release" "$BASE/current.next"
mv -Tf "$BASE/current.next" "$BASE/current"
printf '%s\n' "$sha" > "$BASE/active-revision"
echo "DEPLOYED $sha"
