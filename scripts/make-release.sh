#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 j4ckk0
# Builds the release zip from the git tag vVERSION, never from the working tree, so that it holds
# committed files only: what deploys Keycloak, in one folder, with README.txt and LICENSE. Neither
# Keycloak nor procrun is included: the administrator downloads them (see README.txt).
#
# Usage: scripts/make-release.sh VERSION     e.g. 0.1.0, for the tag v0.1.0
# Output: dist/windows-service-scripts-for-keycloak-VERSION.zip and its .sha256 file.
set -euo pipefail

readonly NAME="windows-service-scripts-for-keycloak"
readonly CONTENT=(scripts/windows/deploy-keycloak-service.bat scripts/windows/service.bat
                  scripts/windows/procrun-release.properties scripts/windows/README.txt LICENSE)

version="${1:-}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]] || {
    echo "usage: $0 VERSION   (e.g. 0.1.0, for the tag v0.1.0)" >&2; exit 1; }
tag="v${version}"

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$project_root"
git rev-parse -q --verify "refs/tags/${tag}" >/dev/null || { echo "error: no tag ${tag}" >&2; exit 1; }

mkdir -p dist
zip_path="dist/${NAME}-${version}.zip"
rm -f "$zip_path"
# git archive applies .gitattributes: the .bat files and README.txt get their CRLF line endings, as
# Windows needs. It cannot flatten folders: the files are extracted, then zipped in one folder.
work_dir="$(mktemp -d)"
trap 'rm -rf -- "$work_dir"' EXIT
git archive --format=tar "$tag" -- "${CONTENT[@]}" | tar -x -C "$work_dir"
release_dir="${work_dir}/${NAME}-${version}"
mkdir "$release_dir"
for file in "${CONTENT[@]}"; do
    mv "${work_dir}/${file}" "${release_dir}/"
done
(cd "$work_dir" && zip -q -X -r "${project_root}/${zip_path}" "${NAME}-${version}")
(cd dist && sha256sum "$(basename "$zip_path")" > "$(basename "$zip_path").sha256")

echo "${zip_path}, from ${tag} ($(git rev-parse --short "${tag}^{commit}")):"
unzip -Z1 "$zip_path" | grep -v '/$' | sed 's/^/  /'
echo "SHA-256: $(cut -d' ' -f1 "${zip_path}.sha256")"
