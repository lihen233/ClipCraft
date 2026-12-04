#!/usr/bin/env bash
# Shared VERSION helpers for ClipCraft's packaging scripts.
#
# Sourced by scripts/check.sh, scripts/bundle-app.sh, and
# scripts/package-release.sh so the VERSION file format and the Info.plist
# parity rule live in one place.

# Prints the value of KEY from a MARKETING_VERSION=.../BUILD_NUMBER=... file.
version_file_value() {
  local file="$1"
  local key="$2"
  local value
  value="$(sed -n "s/^${key}=//p" "${file}" | head -n 1)"
  value="${value%\"}"
  value="${value#\"}"
  printf '%s' "${value}"
}

# Prints a raw string value from an Info.plist, or nothing when the key is absent.
plist_value() {
  local plist="$1"
  local key="$2"
  plutil -extract "${key}" raw -o - "${plist}" 2>/dev/null || true
}

# Fails loudly unless Info.plist's versions match the tool's VERSION file.
assert_plist_versions_match() {
  local plist="$1"
  local version_file="$2"
  local expected_marketing_version expected_build_number
  local actual_marketing_version actual_build_number

  expected_marketing_version="$(version_file_value "${version_file}" MARKETING_VERSION)"
  expected_build_number="$(version_file_value "${version_file}" BUILD_NUMBER)"
  if [[ -z "${expected_marketing_version}" || -z "${expected_build_number}" ]]; then
    echo "error: ${version_file} must define MARKETING_VERSION and BUILD_NUMBER" >&2
    return 1
  fi

  actual_marketing_version="$(plist_value "${plist}" CFBundleShortVersionString)"
  actual_build_number="$(plist_value "${plist}" CFBundleVersion)"
  if [[ "${actual_marketing_version}" != "${expected_marketing_version}" ]]; then
    echo "error: CFBundleShortVersionString '${actual_marketing_version}' does not match VERSION MARKETING_VERSION '${expected_marketing_version}'" >&2
    return 1
  fi
  if [[ "${actual_build_number}" != "${expected_build_number}" ]]; then
    echo "error: CFBundleVersion '${actual_build_number}' does not match VERSION BUILD_NUMBER '${expected_build_number}'" >&2
    return 1
  fi
}
