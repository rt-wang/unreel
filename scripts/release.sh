#!/bin/zsh
# Runs scripts/release.py in a durable, git-ignored venv (.venv-asc),
# creating it on first use.
#
#   scripts/release.sh <command> [options]     # see: scripts/release.sh --help
set -e
ROOT=${0:A:h:h}
VENV=$ROOT/.venv-asc
if [[ ! -x $VENV/bin/python ]]; then
  echo "Creating $VENV ..." >&2
  python3 -m venv $VENV
  $VENV/bin/pip install -q pyjwt cryptography requests
fi
cd $ROOT
exec $VENV/bin/python scripts/release.py "$@"
