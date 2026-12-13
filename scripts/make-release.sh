#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 j4ckk0
# Builds the release zip for a Windows administrator from the git tag vVERSION, never from the working
# tree, so that it holds committed project files only: scripts/windows, docs, README.md, LICENSE and
# NOTICE. Neither Keycloak nor procrun is included: the administrator downloads them (see docs/HOWTO.md).
#
# Usage: scripts/make-release.sh VERSION     e.g. 0.1.0, for the tag v0.1.0
# Output: dist/windows-service-scripts-for-keycloak-VERSION.zip and its .sha256 file.
set -euo pipefail

readonly NAME="windows-service-scripts-for-keycloak"
readonly CONTENT=(scripts/windows docs README.md LICENSE NOTICE CHANGELOG.md)

version="${1:-}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]] || {
    echo "usage: $0 VERSION   (e.g. 0.1.0, for the tag v0.1.0)" >&2; exit 1; }
tag="v${version}"

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$project_root"
git rev-parse -q --verify "refs/tags/${tag}" >/dev/null || { echo "error: no tag ${tag}" >&2; exit 1; }

mkdir -p dist
zip_path="dist/${NAME}-${version}.zip"
# git archive applies .gitattributes: the .bat files get their CRLF line endings, as cmd.exe needs.
git archive --format=zip --prefix="${NAME}-${version}/" -o "$zip_path" "$tag" -- "${CONTENT[@]}"
(cd dist && sha256sum "$(basename "$zip_path")" > "$(basename "$zip_path").sha256")

echo "${zip_path}, from ${tag} ($(git rev-parse --short "${tag}^{commit}")):"
unzip -Z1 "$zip_path" | grep -v '/$' | sed 's/^/  /'
echo "SHA-256: $(cut -d' ' -f1 "${zip_path}.sha256")"
