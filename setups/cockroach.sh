alias claude="roachdev claude --safe"

if [[ -d "${GOPATH}/src/github.com/cockroachdb/master/bin" ]]; then
  export PATH=${PATH}:${GOPATH}/src/github.com/cockroachdb/master/bin
fi

if [[ -d "${GOPATH}/src/github.com/cockroachdb/master" ]]; then
  export PATH=${PATH}:${GOPATH}/src/github.com/cockroachdb/master
fi

if [ -f ~/.cockroach.lic ]; then
  export COCKROACH_DEV_LICENSE="$(cat ~/.cockroach.lic)"
fi

if [ -f ~/.github_token ]; then                                                
   export GITHUB_TOKEN="$(cat ~/.github_token)"                        
fi  

if [[ "$(uname)" == "Darwin" ]]; then
  alias tailscale="/Applications/Tailscale.localized/Tailscale.app/Contents/MacOS/Tailscale"
fi

# gceworker
export GCEWORKER_NAME=gceworker-butler
if [[ "$(uname)" == "Linux" ]]; then
  export PATH=$PATH:/home/butler_cockroachlabs_com
fi

# roachprod
export CLUSTER=butler-test
ROACHPROD_USER=butler

# bazel configs
export ALWAYS_RUN_GAZELLE=1

# deals with a strange mac bug for crdb
export MACOSX_DEPLOYMENT_TARGET=12.0

export COCKROACH_ROOT=$GOPATH/src/github.com/cockroachdb/master

if [[ -d "${GOPATH}/src/github.com/cockroachdb/master/scripts" ]]; then
  export PATH=${PATH}:${GOPATH}/src/github.com/cockroachdb/master/scripts
fi

if [[ -d "${GOPATH}/src/github.com/cockroachlabs/managed-service" ]]; then
  export PATH=${PATH}:${GOPATH}/src/github.com/cockroachlabs/managed-service/bin
fi


function rwc() {
  if [ -z "$1" ]; then
    echo "Usage: rwc <branch-name>"
    return 1
  fi
  roachdev wt create "$1" --branch && cd "$HOME/.roachdev/worktrees/$(basename "$PWD")-$1"
}

function fork() {
  # create new cockroach fork e.g. fork 24_2
  git clone git@github.com:cockroachdb/cockroach.git $1
}

function cla() {
  curl -H "Authorization: token $GITHUB_TOKEN" \
    -d '{"state": "success", "context":"license/cla", "description": "curl"}' \
    https://api.github.com/repos/cockroachdb/cockroach/statuses/$1
}

# Specify  master, sha, or release (e.g. v22.1.5) and pull the cockroach binary
# to the current directory. If master or sha is specified, the workload binary 
# also gets pulled.
# 
# binaries master [os] [arch]; binaries sha [sha] [os] [arch]; binaries release [release] [os] [arch]
#
# as of july 27 2023, workload mac binaries cannot be grabbed
# examples:
#  on linux: binaries release v24.1.1
#  on linux arm64: binaries sha f306fb8 linux arm64
#  on mac with m1: binaries release v24.1.1 darwin arm64
function binaries() {
 roachprod destroy local 
 roachprod create -n 1 local
 
os="${2:-linux}"
arch="${3:-amd64}"

# For subcommands that take an argument (sha, release), os and arch shift to $3/$4
if [[ "$1" == "sha" || "$1" == "release" ]]; then
  os="${3:-linux}"
  arch="${4:-amd64}"
fi
 
 if [[ "$1" == "master" ]]; then
   roachprod stage local cockroach --os $os --arch $arch
   roachprod stage local workload --os $os --arch $arch
   mv ~/local/1/workload workload
 elif [[ "$1" == "sha" ]]; then
   roachprod stage local cockroach $2 --os $os --arch $arch
   mv ~/local/1/workload workload
 
 elif [[ "$1" == "release" ]]; then
   roachprod stage local release $2 --os $os --arch $arch
   mv ~/local/1/workload workload
 else
   # last ditch effort. works for bleeding edge of old releases (e.g. release-24.1)
	 roachprod stage local $1 --os $os --arch $arch
   roachprod stage local workload --os $os --arch $arch
   mv ~/local/1/workload workload

   return 1
 fi 

 mv ~/local/1/cockroach cockroach
 
 roachprod destroy local
 pwd
}

# nightly takes one arg: a sha associated with a nightly test run.
# to find a sha, go to the nightly build log, and grep for "computed"
function nightly() {
  roachprod stageurl cockroach --arch arm64 --os linux $1
}

# runs crlfmt on the diff in the latest commit
function mbfmt() {
    echo crlfmt
    git diff-tree --no-commit-id --name-only -r HEAD \
      | grep '\.go$' \
      | grep -vE 'zcgo.*|\.pb(\.gw)?\.go|\.([eo]g)\.go|/testdata/|^sql/parser/sql\.go$|(_)?generated(_test)?\.go$|^sql/pgrepl/pgreplparser/pgrepl\.go$|^sql/plpgsql/parser/plpgsql\.go$|^util/jsonpath/parser/jsonpath\.go$' \
      | xargs -n1 crlfmt -tab 2 -w
  }

function user() {
  roachprod list | grep \'$CLUSTER\'
  roachprod sql $1 --secure -- -e "CREATE ROLE \"michael\" WITH LOGIN PASSWORD 'butler'"
}

function gce_clean() {
 cd .
 echo "Before"
 du -h | sort -hr | head -10
 # TODO add docker removal
 echo "remove docker images manually for now"
 sudo du -hs /var/lib/docker
 cd $GOPATH/src/github.com/cockroachdb/cockroach
 ./dev cache --down
 ./dev cache --clean
 bazel clean --expunge
 cd .
 echo "After"
 du -h | sort -hr | head -10
}

# Delete the bazel output for every workspace except the ones given (default:
# master) to reclaim disk. Workspaces are dir names under cockroachdb/ or paths.
# Bazel's shared download cache and install dir are kept.
#
# bazel_prune                  keep master
# bazel_prune master 26_2      keep master and 26_2
# bazel_prune -n               dry run: only list what would be deleted
function bazel_prune() {
  setopt local_options null_glob
  local dry_run=0
  if [[ "$1" == "-n" ]]; then dry_run=1; shift; fi
  (( $# )) || set -- master

  # Bazel 9 moved the macOS default from /private/var/tmp to ~/Library/Caches,
  # so check every place an output root may live.
  local -a roots
  roots=("$HOME/.cache/bazel/_bazel_$USER")
  [[ "$(uname)" == "Darwin" ]] &&
    roots=("$HOME/Library/Caches/bazel/_bazel_$USER" "/private/var/tmp/_bazel_$USER")
  roots=(${^roots}(N/))
  (( ${#roots} )) || { echo "no bazel output root found"; return 1; }

  local ws
  local -a keep
  for ws in "$@"; do
    [[ -d "$ws" ]] || ws="$GOPATH/src/github.com/cockroachdb/$ws"
    [[ -d "$ws" ]] || { echo "no such workspace: $ws"; return 1; }
    keep+=("${ws:A}")
  done

  # Each output base's README names the workspace it was built from.
  local d note
  local -a doomed
  for d in ${^roots}/*(/); do
    [[ "${d:t}" == (install|cache) ]] && continue
    ws="$(sed -n 's/^WORKSPACE: //p' "$d/README" 2>/dev/null)"
    (( ${keep[(Ie)$ws]} )) && continue
    doomed+=("$d")
    note="${ws:-(no workspace)}"
    [[ -n "$ws" && ! -d "$ws" ]] && note="$note (checkout deleted)"
    printf '%6s  %s  %s\n' "$(du -sh "$d" 2>/dev/null | cut -f1)" "${d/#$HOME/~}" "$note"
  done

  (( ${#doomed} )) || { echo "nothing to delete"; return 0; }
  (( dry_run )) && return 0
  read -q "?Delete these ${#doomed} bazel output dirs? [y/N] " || { echo; return 1; }
  echo

  local pid
  for d in "${doomed[@]}"; do
    # Stop the bazel server so it isn't using files mid-delete.
    pid="$(cat "$d/server/server.pid.txt" 2>/dev/null)"
    [[ -n "$pid" ]] && kill "$pid" 2>/dev/null && sleep 1
    # Bazel makes much of its output read-only, which stops a plain rm -rf.
    chmod -R u+w "$d" && rm -rf "$d" && echo "deleted ${d/#$HOME/~}"
  done
  df -h "${roots[1]}" | tail -1 | awk '{print $4 " free"}'
}
