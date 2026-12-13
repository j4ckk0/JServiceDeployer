#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 j4ckk0
# Downloads the Keycloak server distribution into externals/keycloak, checks its SHA-1, and unzips
# it next to the zip, which is kept, with its .sha1 file: the Windows deployer checks it again.
#
# Usage: scripts/download-keycloak.sh [VERSION]
#   VERSION  e.g. 26.8.2; defaults to the latest one linked from https://www.keycloak.org/downloads
#
# Keycloak is licensed under the Apache License 2.0 (see NOTICE).
set -euo pipefail

readonly DOWNLOADS_PAGE="https://www.keycloak.org/downloads"
readonly RELEASES_URL="https://github.com/keycloak/keycloak/releases/download"

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
target_dir="${project_root}/externals/keycloak"

for tool in curl unzip sha1sum; do
    command -v "$tool" >/dev/null || { echo "error: '$tool' is required" >&2; exit 1; }
done

version="${1:-}"
if [[ -z "$version" ]]; then
    # The server zip is the only link of the form .../keycloak-<digits...>.zip on the page.
    version="$(curl -fsSL "$DOWNLOADS_PAGE" \
        | grep -oE "${RELEASES_URL}/[0-9][^/\"]*/keycloak-[0-9][^/\"]*\.zip\"" \
        | head -n1 \
        | sed -E 's#.*/keycloak-(.*)\.zip"#\1#')" || true
    [[ -n "$version" ]] || { echo "error: no Keycloak version found on $DOWNLOADS_PAGE" >&2; exit 1; }
fi

zip_name="keycloak-${version}.zip"
zip_path="${target_dir}/${zip_name}"
extract_dir="${target_dir}/keycloak-${version}"
zip_url="${RELEASES_URL}/${version}/${zip_name}"

mkdir -p "$target_dir"

curl -fsSL -o "${zip_path}.sha1" "${zip_url}.sha1"
expected_sha1="$(grep -oE '^[0-9a-f]{40}' "${zip_path}.sha1")"

zip_is_valid() {
    [[ -f "$zip_path" ]] && echo "${expected_sha1}  ${zip_path}" | sha1sum --check --status
}

if zip_is_valid; then
    echo "Keycloak ${version}: ${zip_name} already downloaded and verified."
else
    echo "Downloading ${zip_url}"
    # Download to a temporary name so an interrupted run never leaves a truncated zip behind.
    curl -fL --progress-bar -o "${zip_path}.part" "$zip_url"
    mv "${zip_path}.part" "$zip_path"
    zip_is_valid || { echo "error: SHA-1 mismatch for ${zip_path}" >&2; rm -f "$zip_path"; exit 1; }
    echo "SHA-1 verified."
fi

if [[ -d "$extract_dir" ]]; then
    echo "Keycloak ${version}: already extracted in ${extract_dir}."
else
    # The zip holds a single top-level keycloak-<version>/ folder. Unzip into a temporary
    # folder first so an interrupted run never leaves a half-extracted one behind.
    tmp_dir="${target_dir}/.extract.tmp"
    rm -rf "$tmp_dir"
    unzip -q "$zip_path" -d "$tmp_dir"
    mv "${tmp_dir}/keycloak-${version}" "$extract_dir"
    rm -rf "$tmp_dir"
    echo "Extracted to ${extract_dir}."
fi
