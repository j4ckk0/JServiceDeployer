#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 j4ckk0
# Builds one release zip per product from the git tag vVERSION, never from the working tree, so that
# each holds committed files only: what deploys that product, in one folder, with its README.txt,
# the subroutines the deployers share (if the tag has them), the shared procrun pin and LICENSE.
# Neither the product nor procrun is included: the administrator downloads them (see README.txt).
#
# Usage: scripts/make-release.sh VERSION [PRODUCT...]   e.g. 1.1.0 keycloak, for the tag v1.1.0
#        Without PRODUCT, every folder of scripts/windows/ at the tag that holds a deployer.
# Output: dist/windows-service-scripts-PRODUCT-VERSION.zip and its .sha256 file, per product.
set -euo pipefail

readonly NAME="windows-service-scripts"
readonly WINDOWS_DIR="scripts/windows"

version="${1:-}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]] || {
    echo "usage: $0 VERSION [PRODUCT...]   (e.g. 1.1.0 keycloak, for the tag v1.1.0)" >&2; exit 1; }
tag="v${version}"

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$project_root"
git rev-parse -q --verify "refs/tags/${tag}" >/dev/null || { echo "error: no tag ${tag}" >&2; exit 1; }

if (( $# > 1 )); then
    products=("${@:2}")
else
    mapfile -t products < <(git ls-tree --name-only "${tag}:${WINDOWS_DIR}" |
        while read -r entry; do
            git cat-file -e "${tag}:${WINDOWS_DIR}/${entry}/deploy-${entry}-service.bat" 2>/dev/null &&
                echo "$entry"
        done)
fi
(( ${#products[@]} )) || { echo "error: no product in ${WINDOWS_DIR} at ${tag}" >&2; exit 1; }

mkdir -p dist
work_dir="$(mktemp -d)"
trap 'rm -rf -- "$work_dir"' EXIT

for product in "${products[@]}"; do
    content=("${WINDOWS_DIR}/${product}/deploy-${product}-service.bat" "${WINDOWS_DIR}/${product}/service.bat"
             "${WINDOWS_DIR}/${product}/README.txt" "${WINDOWS_DIR}/procrun-release.properties" LICENSE)
    # Tags up to v1.2.0 have no shared subroutines: each deployer held its own.
    if git cat-file -e "${tag}:${WINDOWS_DIR}/deploy-common.bat" 2>/dev/null; then
        content+=("${WINDOWS_DIR}/deploy-common.bat")
    fi
    for file in "${content[@]}"; do
        git cat-file -e "${tag}:${file}" 2>/dev/null || { echo "error: no ${file} at ${tag}" >&2; exit 1; }
    done
    release_name="${NAME}-${product}-${version}"
    zip_path="dist/${release_name}.zip"
    rm -f "$zip_path"
    # git archive applies .gitattributes: the .bat files and README.txt get their CRLF line endings, as
    # Windows needs. It cannot flatten folders: the files are extracted, then zipped in one folder.
    extract_dir="${work_dir}/${product}"
    mkdir "$extract_dir"
    git archive --format=tar "$tag" -- "${content[@]}" | tar -x -C "$extract_dir"
    release_dir="${work_dir}/${release_name}"
    mkdir "$release_dir"
    for file in "${content[@]}"; do
        mv "${extract_dir}/${file}" "${release_dir}/"
    done
    (cd "$work_dir" && zip -q -X -r "${project_root}/${zip_path}" "${release_name}")
    (cd dist && sha256sum "$(basename "$zip_path")" > "$(basename "$zip_path").sha256")

    echo "${zip_path}, from ${tag} ($(git rev-parse --short "${tag}^{commit}")):"
    unzip -Z1 "$zip_path" | grep -v '/$' | sed 's/^/  /'
    echo "SHA-256: $(cut -d' ' -f1 "${zip_path}.sha256")"
done
