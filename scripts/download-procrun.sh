#!/usr/bin/env bash
# Downloads Apache Commons Daemon procrun, which the Windows deployer needs, into scripts/windows/,
# where deploy-keycloak-service.bat looks first: copy that folder to an offline server.
# The version, URL and SHA-512 come from scripts/windows/download-procrun.bat, their only source.
#
# Usage: scripts/download-procrun.sh
#
# Procrun is licensed under the Apache License 2.0 (see NOTICE).
set -euo pipefail

windows_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/windows"
source_bat="${windows_dir}/download-procrun.bat"

for tool in curl sha512sum sed; do
    command -v "$tool" >/dev/null || { echo "error: '$tool' is required" >&2; exit 1; }
done

# Reads the value of 'set "NAME=value"' from the CRLF batch file.
bat_value() {
    sed -nE "s/^set \"$1=([^\"]*)\"\r?$/\1/p" "$source_bat" | head -n1
}

version="$(bat_value PROCRUN_VERSION)"
sha512="$(bat_value PROCRUN_SHA512)"
url_template="$(bat_value PROCRUN_URL)"
zip_name="$(bat_value PROCRUN_ZIP)"
zip_name="${zip_name//%PROCRUN_VERSION%/$version}"
url="${url_template//%PROCRUN_ZIP%/$zip_name}"
if [[ -z "$version" || ! "$sha512" =~ ^[0-9a-f]{128}$ || "$url" != https://* ]]; then
    echo "error: cannot read procrun's version, URL and SHA-512 from ${source_bat}" >&2
    exit 1
fi

zip_path="${windows_dir}/${zip_name}"

zip_is_valid() {
    [[ -f "$zip_path" ]] && echo "${sha512}  ${zip_path}" | sha512sum --check --status
}

if zip_is_valid; then
    echo "Procrun ${version}: ${zip_name} already downloaded and verified."
    exit 0
fi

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
