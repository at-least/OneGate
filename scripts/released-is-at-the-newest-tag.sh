#!/usr/bin/env bash
# Refuses a checkout whose version is above the newest tag v<x>.<y>.<z> while origin's branch released is not at that
# tag's commit: the move of the branch, which is made by hand after each tag, was forgotten. Where the version is the
# newest tag's nothing is refused, as the move comes after the tag. It goes by the refs that the checkout has and asks no
# network. It is run in the folder of the checkout.
set -euo pipefail

# The tags of versions among those that git tag lists by the words given, the newest version first.
versions() {
  git tag --list --sort=-version:refname "$@" | sed -nE '/^v[0-9]+\.[0-9]+\.[0-9]+$/p'
}

file=Sources/OneGateSteps/Version.swift
version=$(sed -nE 's/^package let oneGateVersion = "([0-9]+\.[0-9]+\.[0-9]+)"$/\1/p' "$file")
if [[ -z $version ]]; then
  echo "released: $file has no line package let oneGateVersion = \"<x>.<y>.<z>\", by which this check knows the version: write it so, or mend the pattern in $0"
  exit 1
fi

released=$(git for-each-ref --format='%(objectname)' refs/remotes/origin/released)
if [[ -z $released ]]; then
  echo "released: not looked at, as this checkout has no refs/remotes/origin/released"
  exit 0
fi
tags=$(versions)
if [[ -z $tags ]]; then
  echo "released: not looked at, as this checkout has no tag v<x>.<y>.<z>"
  exit 0
fi
newest=${tags%%$'\n'*}

higher=$(printf '%s\n' "$newest" "v$version" | sort -V | sed -n '$p')
if [[ $higher == "$newest" ]]; then
  echo "released: nothing to refuse, as the version here, $version, is not above the newest tag, $newest"
  exit 0
fi
tagged=$(git rev-parse --verify "$newest^{commit}")
if [[ $released == "$tagged" ]]; then
  echo "released: it is at the newest tag, $newest"
  exit 0
fi

at=$(versions --points-at "$released" | sed -n 1p)
[[ -n $at ]] || at="a commit with no version's tag"
cat <<END
released: origin's branch released is at $released ($at), and the newest tag, $newest, is at $tagged. The version here is $version already, so the branch was to be moved to $newest before now: GitHub's runs of every public repository take the gate that stands at it.
released: These are the refs that this checkout has, which may be old. Fetch the branch and the tags, then run the gate again:
git fetch --tags origin '+refs/heads/released:refs/remotes/origin/released'
END
status=0
git merge-base --is-ancestor "$released" "$tagged" || status=$?
case $status in
  0)
    cat <<END
released: Where it is refused again, move the branch, which this does by a fast-forward alone, and never force it:
git push origin $tagged:refs/heads/released
END
    ;;
  1)
    cat <<END
released: Where it is refused again, no fast-forward moves the branch, as it holds commits that $newest does not. What mends that is not known here: look at them, and force no push:
git log $newest..refs/remotes/origin/released
END
    ;;
  *) echo "released: whether a fast-forward moves the branch is not known, as git merge-base ended with $status, for what it says above" ;;
esac
exit 1
