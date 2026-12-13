#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 j4ckk0
# Starts the Keycloak downloaded by scripts/download-keycloak.sh in development mode
# (HTTP on port 8080, embedded H2 database, caches and themes not optimised).
# Never use dev mode in production.
#
# Usage: scripts/start-keycloak-dev.sh [KC_OPTIONS...]
#   KC_OPTIONS  extra options for 'kc.sh start-dev', e.g. --http-port=8180
#
# Environment:
#   KEYCLOAK_VERSION             version to start; defaults to the newest one in externals/keycloak
#   KC_BOOTSTRAP_ADMIN_USERNAME  temporary admin created on first start (default: admin)
#   KC_BOOTSTRAP_ADMIN_PASSWORD  its password (default: admin)
set -euo pipefail

readonly MIN_JAVA_VERSION=21

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
keycloak_root="${project_root}/externals/keycloak"

if [[ -n "${KEYCLOAK_VERSION:-}" ]]; then
    keycloak_home="${keycloak_root}/keycloak-${KEYCLOAK_VERSION}"
else
    # || true: without externals/keycloak, find fails, and set -e would exit before the message below.
    keycloak_home="$(find "$keycloak_root" -mindepth 1 -maxdepth 1 -type d -name 'keycloak-[0-9]*' 2>/dev/null \
        | sort -V | tail -n1 || true)"
fi

if [[ -z "$keycloak_home" || ! -x "${keycloak_home}/bin/kc.sh" ]]; then
    echo "error: Keycloak${KEYCLOAK_VERSION:+ ${KEYCLOAK_VERSION}} not found in ${keycloak_root}." >&2
    echo "       Run scripts/download-keycloak.sh${KEYCLOAK_VERSION:+ ${KEYCLOAK_VERSION}} first." >&2
    exit 1
fi

command -v java >/dev/null || { echo "error: Java ${MIN_JAVA_VERSION}+ is required" >&2; exit 1; }
# The version line, not the first one: JAVA_TOOL_OPTIONS makes Java print "Picked up ..." first.
java_version="$(java -version 2>&1 | sed -nE '/version "/{s/.*version "([0-9]+).*/\1/p;q}')"
if [[ -z "$java_version" || "$java_version" -lt "$MIN_JAVA_VERSION" ]]; then
    echo "error: Java ${MIN_JAVA_VERSION}+ is required, found: $(java -version 2>&1 | grep -m1 'version "')" >&2
    exit 1
fi

# Keycloak only creates this admin when its database has no admin yet, i.e. on the first start.
export KC_BOOTSTRAP_ADMIN_USERNAME="${KC_BOOTSTRAP_ADMIN_USERNAME:-admin}"
export KC_BOOTSTRAP_ADMIN_PASSWORD="${KC_BOOTSTRAP_ADMIN_PASSWORD:-admin}"

echo "Starting $(basename "$keycloak_home") in dev mode; admin console at http://localhost:8080/admin unless --http-port is given"
exec "${keycloak_home}/bin/kc.sh" start-dev "$@"
