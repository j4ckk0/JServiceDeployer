#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 j4ckk0
# Downloads Apache Commons Daemon procrun, which the Windows deployer needs, into externals/procrun/,
# checks its SHA-512, and unzips it next to the zip, which is kept. The deployer, run from this
# project's folder, finds the zip there: copy the project to an offline server with it.
# The version, URL and SHA-512 come from scripts/windows/procrun-release.properties, which the
# deployer reads too.
#
# Usage: scripts/download-procrun.sh
#
# Procrun is licensed under the Apache License 2.0 (see NOTICE).
set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
release_file="${project_root}/scripts/windows/procrun-release.properties"
target_dir="${project_root}/externals/procrun"

for tool in curl sha512sum sed unzip; do
    command -v "$tool" >/dev/null || { echo "error: '$tool' is required" >&2; exit 1; }
done

# Reads NAME's value from the KEY=value release file.
release_value() {
    sed -nE "s/^$1=([^\r]*)\r?$/\1/p" "$release_file" | head -n1
}

version="$(release_value PROCRUN_VERSION)"
sha512="$(release_value PROCRUN_SHA512)"
url="$(release_value PROCRUN_URL)"
zip_name="$(release_value PROCRUN_ZIP)"
if [[ -z "$version" || -z "$zip_name" || ! "$sha512" =~ ^[0-9a-f]{128}$ || "$url" != https://* ]]; then
    echo "error: cannot read procrun's version, zip, URL and SHA-512 from ${release_file}" >&2
    exit 1
fi

zip_path="${target_dir}/${zip_name}"
extract_dir="${target_dir}/${zip_name%.zip}"
mkdir -p "$target_dir"

zip_is_valid() {
    [[ -f "$zip_path" ]] && echo "${sha512}  ${zip_path}" | sha512sum --check --status
}

if zip_is_valid; then
    echo "Procrun ${version}: ${zip_name} already downloaded and verified."
else
    echo "Downloading ${url}"
    # Under a temporary name, so that an interrupted download never looks like a complete zip.
    curl -fL --progress-bar -o "${zip_path}.part" "$url"
    mv "${zip_path}.part" "$zip_path"
    if ! zip_is_valid; then
        rm -f "$zip_path"
        echo "error: ${zip_name} does not match the pinned SHA-512: it is not the procrun ${version} release." >&2
        exit 1
    fi
    echo "Procrun ${version}: ${zip_path} (SHA-512 verified)"
fi

if [[ -d "$extract_dir" ]]; then
    echo "Procrun ${version}: already extracted in ${extract_dir}."
else
    # The zip has no top-level folder. Unzip into a temporary folder first, so that an interrupted
    # run never leaves a half-extracted one behind.
    tmp_dir="${target_dir}/.extract.tmp"
    rm -rf "$tmp_dir"
    unzip -q "$zip_path" -d "$tmp_dir"
    mv "$tmp_dir" "$extract_dir"
    echo "Extracted to ${extract_dir}."
fi
