#!/bin/zsh
# Adds references.cnss.cnssi-1253 to the mSCP checkout as one commit per CNSSI-1253 code
# (CH, CM, CL, IH, IM, IL, AH, AM, AL) on the branch that is currently checked out there.
#
# Usage: scripts/contribute-references.sh [mscp-checkout] [version]
# Run it on a branch you created for the pull request, after the groundwork commit
# (schema, loader and template support for references.cnss.cnssi-1253).
# Nothing is pushed. Set CNSSI to a built cnssi binary to skip `swift run`.
set -euo pipefail

MSCP=${1:-../macos_security}
VERSION=${2:-27.0}
CNSSI=(${=CNSSI:-swift run --scratch-path /tmp/cnssi-spm cnssi})

if ! git -C "$MSCP" diff --quiet || ! git -C "$MSCP" diff --cached --quiet; then
    echo "The mSCP checkout at $MSCP has uncommitted changes; commit or stash them first." >&2
    exit 1
fi

for code in CH CM CL IH IM IL AH AM AL; do
    "${CNSSI[@]}" contribute references --version "$VERSION" --macos-security "$MSCP" --code "$code" --apply
    git -C "$MSCP" add src/mscp/data/rules
    if git -C "$MSCP" diff --cached --quiet; then
        echo "No changes for $code"
    else
        git -C "$MSCP" commit --quiet -m "refactor[rules] Added CNSSI-1253 $code references"
        echo "Committed $code"
    fi
done
