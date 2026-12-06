#!/usr/bin/env bash
#
# Publishes spg.sh to https://luc.sh/files/spg.sh, the "Bash version" link
# on pass.luc.sh. That file lives only on the server, outside both sites'
# builds, so their deploy scripts never touch it.
#
#   scripts/deploy.sh             dry run: run tests, compare with live
#   scripts/deploy.sh --deploy    publish the committed, pushed master
#
# Every deploy backs up the live file under ~/site-releases/spg/<release>/
# on the server with a rollback.sh; run that over SSH to restore the
# previous version.
#
# The server's connection settings come from SPG_DEPLOY_* variables, read
# from the environment or from a gitignored .env (copy .env.example), so
# none of them live in this repo.

set -euo pipefail
cd "$(dirname "$0")/.."

case ${1:---dry-run} in
  --dry-run) deploy=false ;;
  --deploy) deploy=true ;;
  *) echo 'Usage: scripts/deploy.sh [--dry-run|--deploy]' >&2; exit 2 ;;
esac

if [[ -f .env ]]; then set -a; source .env; set +a; fi
: "${SPG_DEPLOY_HOST:?Set SPG_DEPLOY_HOST (see .env.example)}"
: "${SPG_DEPLOY_USER:?Set SPG_DEPLOY_USER (see .env.example)}"
: "${SPG_DEPLOY_PORT:=22}"

readonly target=$SPG_DEPLOY_USER@$SPG_DEPLOY_HOST
# Relative to the remote home directory, where SSH commands start.
readonly dir=luc.sh/files
readonly releases=site-releases/spg
readonly url=https://luc.sh/files/spg.sh
ssh_args=(-p "$SPG_DEPLOY_PORT" -o BatchMode=yes -o StrictHostKeyChecking=yes -o ConnectTimeout=15)
if [[ -n ${SPG_DEPLOY_KEY:-} ]]; then ssh_args+=(-i "$SPG_DEPLOY_KEY" -o IdentitiesOnly=yes); fi

remote() { ssh "${ssh_args[@]}" "$target" "$@"; }
sha() { shasum -a 256 | awk '{print $1}'; }

echo '==> Compatibility tests'
tests/compat.sh | tail -1

local_sha=$(sha < spg.sh)
remote_sha=$(remote "sha256sum $dir/spg.sh" | awk '{print $1}')
echo "==> local  $local_sha"
echo "    remote $remote_sha"
if [[ $local_sha == "$remote_sha" ]]; then
  echo 'Live file is already up to date.'
  exit 0
fi

if [[ $deploy == false ]]; then
  echo 'Live file differs. Run with --deploy to publish.'
  exit 0
fi

# Only publish what is merged, so the live file always matches a commit
# anyone can look up.
[[ -z $(git status --porcelain) ]] || { echo 'Commit your changes first.' >&2; exit 1; }
git fetch -q origin master
[[ $(git rev-parse HEAD) == "$(git rev-parse origin/master)" ]] \
  || { echo 'Check out the pushed origin/master before deploying.' >&2; exit 1; }

commit=$(git rev-parse HEAD)
release="$releases/$(date -u +%Y%m%dT%H%M%SZ)-${commit:0:12}"

echo "==> Backing up live file to $release"
remote "bash -s -- '$dir' '$release' '$commit'" <<'REMOTE'
set -euo pipefail
dir=$(cd "$1" && pwd) release=$2 commit=$3
mkdir -p "$(dirname "$release")"
mkdir -m 700 "$release"
release=$(cd "$release" && pwd)
cp -p "$dir/spg.sh" "$release/previous-spg.sh"
printf '%s\n' "$commit" > "$release/commit.txt"
{
  printf '#!/usr/bin/env bash\nset -euo pipefail\n'
  printf 'cp -p %q %q\n' "$release/previous-spg.sh" "$dir/.spg.sh.next"
  printf 'mv -f %q %q\n' "$dir/.spg.sh.next" "$dir/spg.sh"
} > "$release/rollback.sh"
chmod 700 "$release/rollback.sh"
REMOTE

echo '==> Uploading'
remote "cat > '$dir/.spg.sh.next'" < spg.sh

# Swap in with a rename so visitors never get a partly written file.
remote "bash -s -- '$dir' '$release' '$local_sha'" <<'REMOTE'
set -euo pipefail
dir=$1 release=$2 expected=$3
[[ $(sha256sum "$dir/.spg.sh.next" | awk '{print $1}') == "$expected" ]] \
  || { rm -f "$dir/.spg.sh.next"; echo 'Upload corrupted; live file unchanged.' >&2; exit 1; }
chmod 644 "$dir/.spg.sh.next"
mv -f "$dir/.spg.sh.next" "$dir/spg.sh"
sha256sum "$dir/spg.sh" > "$release/deployed.sha256"
REMOTE

live_sha=$(curl -fsS "$url?nocache=$(date +%s)" | sha)
if [[ $live_sha != "$local_sha" ]]; then
  echo "Warning: $url serves $live_sha, expected $local_sha" >&2
  exit 1
fi
echo "==> Deployed $commit to $url"
echo "    Rollback: ssh -p $SPG_DEPLOY_PORT $target bash $release/rollback.sh"
