#!/usr/bin/env bash
set -euo pipefail

# Builds the Windows x64 All-in-One Offline Orca Installer (.exe) using NSIS (makensis).
# Usage:
#   ./scripts/build.sh
#   ORCA_VERSION=v1.4.304 GLAB_VERSION=v1.138.0 ./scripts/build.sh
#   ./scripts/build.sh --syntax-check

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${ROOT_DIR}/build"
DIST_DIR="${ROOT_DIR}/dist"

ORCA_VERSION="${ORCA_VERSION:-latest}"
GLAB_VERSION="${GLAB_VERSION:-latest}"
SYNTAX_CHECK=false

for arg in "$@"; do
  case "$arg" in
    --syntax-check)
      SYNTAX_CHECK=true
      ;;
    -h|--help)
      echo "Usage: $0 [--syntax-check]"
      echo "Env vars:"
      echo "  ORCA_VERSION=latest|v1.4.304"
      echo "  GLAB_VERSION=latest|v1.138.0"
      exit 0
      ;;
    *)
      echo "Unknown argument: $arg" >&2
      exit 1
      ;;
  esac
done

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "[ERROR] Required tool not found: $1" >&2
    exit 1
  fi
}

require_cmd makensis

mkdir -p "${BUILD_DIR}" "${DIST_DIR}"

if [[ "${SYNTAX_CHECK}" == "true" ]]; then
  echo "[INFO] Running NSIS syntax/compilation check with dummy payloads..."
  DUMMY_DIR="${BUILD_DIR}/syntax-check"
  mkdir -p "${DUMMY_DIR}"
  printf 'dummy-orca' > "${DUMMY_DIR}/orca-windows-setup.exe"
  printf 'dummy-glab' > "${DUMMY_DIR}/glab.exe"
  printf 'MIT License' > "${DUMMY_DIR}/LICENSE"
  OUT_EXE="${DUMMY_DIR}/syntax-check.exe"

  makensis \
    -V3 \
    -DORCA_VERSION="v0.0.0-check" \
    -DGLAB_VERSION="v0.0.0-check" \
    -DORCA_SETUP_PATH="${DUMMY_DIR}/orca-windows-setup.exe" \
    -DGLAB_EXE_PATH="${DUMMY_DIR}/glab.exe" \
    -DGLAB_LICENSE_PATH="${DUMMY_DIR}/LICENSE" \
    -DOUTPUT_FILE="${OUT_EXE}" \
    "${ROOT_DIR}/installer/orca-offline-bundle.nsi"

  echo "[OK] NSIS syntax check passed: ${OUT_EXE}"
  rm -rf "${DUMMY_DIR}"
  exit 0
fi

require_cmd curl
require_cmd jq
require_cmd unzip
require_cmd sha256sum

# -------- 1. Resolve & download official Orca Windows x64 installer --------
echo "[1/4] Resolving stablyai/orca release (${ORCA_VERSION})..."
GH_AUTH_HEADER=()
if [[ -n "${GITHUB_TOKEN:-}" ]]; then
  GH_AUTH_HEADER=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
elif [[ -n "${GH_TOKEN:-}" ]]; then
  GH_AUTH_HEADER=(-H "Authorization: Bearer ${GH_TOKEN}")
fi

if [[ "${ORCA_VERSION}" == "latest" ]]; then
  ORCA_API_URL="https://api.github.com/repos/stablyai/orca/releases/latest"
else
  ORCA_API_URL="https://api.github.com/repos/stablyai/orca/releases/tags/${ORCA_VERSION}"
fi

ORCA_RELEASE_JSON="$(curl -fsSL -H "Accept: application/vnd.github+json" "${GH_AUTH_HEADER[@]}" "${ORCA_API_URL}")"
ORCA_TAG="$(printf '%s' "${ORCA_RELEASE_JSON}" | jq -r '.tag_name')"
ORCA_WIN_URL="$(printf '%s' "${ORCA_RELEASE_JSON}" | jq -r '.assets[] | select(.name == "orca-windows-setup.exe") | .browser_download_url')"
ORCA_LATEST_YML_URL="$(printf '%s' "${ORCA_RELEASE_JSON}" | jq -r '.assets[] | select(.name == "latest.yml") | .browser_download_url // empty')"

if [[ -z "${ORCA_TAG}" || "${ORCA_TAG}" == "null" || -z "${ORCA_WIN_URL}" || "${ORCA_WIN_URL}" == "null" ]]; then
  echo "[ERROR] Could not find orca-windows-setup.exe in stablyai/orca release (${ORCA_VERSION})." >&2
  exit 1
fi

ORCA_STAGE_DIR="${BUILD_DIR}/orca-${ORCA_TAG}"
mkdir -p "${ORCA_STAGE_DIR}"
ORCA_SETUP_FILE="${ORCA_STAGE_DIR}/orca-windows-setup.exe"

if [[ ! -f "${ORCA_SETUP_FILE}" ]]; then
  echo "[INFO] Downloading Orca ${ORCA_TAG}: ${ORCA_WIN_URL}"
  curl -fL --retry 3 --retry-delay 2 "${ORCA_WIN_URL}" -o "${ORCA_SETUP_FILE}.part"
  mv "${ORCA_SETUP_FILE}.part" "${ORCA_SETUP_FILE}"
else
  echo "[INFO] Reusing cached ${ORCA_SETUP_FILE}"
fi

# Verify Orca SHA512 against latest.yml when available
if [[ -n "${ORCA_LATEST_YML_URL}" ]] && command -v openssl >/dev/null 2>&1; then
  echo "[INFO] Verifying Orca SHA512 from latest.yml..."
  LATEST_YML="$(curl -fsSL "${ORCA_LATEST_YML_URL}")"
  EXPECTED_B64="$(printf '%s\n' "${LATEST_YML}" | awk '/^sha512:/{print $2; exit}' | tr -d '\r')"
  if [[ -n "${EXPECTED_B64}" ]]; then
    ACTUAL_B64="$(openssl dgst -sha512 -binary "${ORCA_SETUP_FILE}" | openssl base64 -A)"
    if [[ "${EXPECTED_B64}" != "${ACTUAL_B64}" ]]; then
      echo "[ERROR] SHA512 mismatch for ${ORCA_SETUP_FILE}!" >&2
      rm -f "${ORCA_SETUP_FILE}"
      exit 1
    fi
    echo "[OK] Orca SHA512 verified."
  fi
fi

# -------- 2. Resolve & download official GitLab CLI (glab) Windows x64 --------
echo "[2/4] Resolving gitlab-org/cli release (${GLAB_VERSION})..."
if [[ "${GLAB_VERSION}" == "latest" ]]; then
  GLAB_RELEASE_JSON="$(curl -fsSL "https://gitlab.com/api/v4/projects/gitlab-org%2Fcli/releases?per_page=1" | jq '.[0]')"
else
  GLAB_RELEASE_JSON="$(curl -fsSL "https://gitlab.com/api/v4/projects/gitlab-org%2Fcli/releases/${GLAB_VERSION}")"
fi

GLAB_TAG="$(printf '%s' "${GLAB_RELEASE_JSON}" | jq -r '.tag_name')"
GLAB_ZIP_NAME="$(printf '%s' "${GLAB_RELEASE_JSON}" | jq -r '.assets.links[] | select(.name | test("windows_amd64\\.zip$")) | .name' | head -n1)"
GLAB_ZIP_URL="$(printf '%s' "${GLAB_RELEASE_JSON}" | jq -r '.assets.links[] | select(.name | test("windows_amd64\\.zip$")) | (.direct_asset_url // .url)' | head -n1)"
GLAB_CHECKSUMS_URL="$(printf '%s' "${GLAB_RELEASE_JSON}" | jq -r '.assets.links[] | select(.name == "checksums.txt") | (.direct_asset_url // .url)' | head -n1)"

if [[ -z "${GLAB_TAG}" || "${GLAB_TAG}" == "null" || -z "${GLAB_ZIP_URL}" || "${GLAB_ZIP_URL}" == "null" ]]; then
  echo "[ERROR] Could not find windows_amd64.zip in gitlab-org/cli release (${GLAB_VERSION})." >&2
  exit 1
fi

GLAB_STAGE_DIR="${BUILD_DIR}/glab-${GLAB_TAG}"
mkdir -p "${GLAB_STAGE_DIR}"
GLAB_ZIP_FILE="${GLAB_STAGE_DIR}/${GLAB_ZIP_NAME}"

if [[ ! -f "${GLAB_ZIP_FILE}" ]]; then
  echo "[INFO] Downloading glab ${GLAB_TAG}: ${GLAB_ZIP_URL}"
  curl -fL --retry 3 --retry-delay 2 "${GLAB_ZIP_URL}" -o "${GLAB_ZIP_FILE}.part"
  mv "${GLAB_ZIP_FILE}.part" "${GLAB_ZIP_FILE}"
else
  echo "[INFO] Reusing cached ${GLAB_ZIP_FILE}"
fi

# Verify glab SHA256 against official checksums.txt
if [[ -n "${GLAB_CHECKSUMS_URL}" && "${GLAB_CHECKSUMS_URL}" != "null" ]]; then
  echo "[INFO] Verifying glab SHA256 from checksums.txt..."
  curl -fsSL "${GLAB_CHECKSUMS_URL}" -o "${GLAB_STAGE_DIR}/checksums.txt"
  EXPECTED_SHA="$(awk -v name="${GLAB_ZIP_NAME}" '$2 == name || $2 == ("*" name) {print $1; exit}' "${GLAB_STAGE_DIR}/checksums.txt")"
  if [[ -n "${EXPECTED_SHA}" ]]; then
    ACTUAL_SHA="$(sha256sum "${GLAB_ZIP_FILE}" | awk '{print $1}')"
    if [[ "${EXPECTED_SHA,,}" != "${ACTUAL_SHA,,}" ]]; then
      echo "[ERROR] SHA256 mismatch for ${GLAB_ZIP_FILE} (expected ${EXPECTED_SHA}, got ${ACTUAL_SHA})" >&2
      rm -f "${GLAB_ZIP_FILE}"
      exit 1
    fi
    echo "[OK] glab SHA256 verified."
  fi
fi

echo "[3/4] Extracting glab.exe..."
rm -rf "${GLAB_STAGE_DIR}/unpacked"
unzip -q -o "${GLAB_ZIP_FILE}" -d "${GLAB_STAGE_DIR}/unpacked"
GLAB_EXE_FILE="$(find "${GLAB_STAGE_DIR}/unpacked" -type f -name 'glab.exe' | head -n1)"
GLAB_LICENSE_FILE="$(find "${GLAB_STAGE_DIR}/unpacked" -maxdepth 2 -type f -name 'LICENSE' | head -n1 || true)"

if [[ -z "${GLAB_EXE_FILE}" || ! -f "${GLAB_EXE_FILE}" ]]; then
  echo "[ERROR] glab.exe not found inside ${GLAB_ZIP_FILE}" >&2
  exit 1
fi

# -------- 4. Build single NSIS Windows x64 offline installer --------
OUT_FILENAME="Orca-Offline-Bundle-${ORCA_TAG}-glab-${GLAB_TAG}-win64.exe"
OUT_FILE="${DIST_DIR}/${OUT_FILENAME}"

echo "[4/4] Building single installer: ${OUT_FILE}"
NSIS_ARGS=(
  -V3
  "-DORCA_VERSION=${ORCA_TAG}"
  "-DGLAB_VERSION=${GLAB_TAG}"
  "-DORCA_SETUP_PATH=${ORCA_SETUP_FILE}"
  "-DGLAB_EXE_PATH=${GLAB_EXE_FILE}"
  "-DOUTPUT_FILE=${OUT_FILE}"
)
if [[ -n "${GLAB_LICENSE_FILE}" && -f "${GLAB_LICENSE_FILE}" ]]; then
  NSIS_ARGS+=("-DGLAB_LICENSE_PATH=${GLAB_LICENSE_FILE}")
fi

makensis "${NSIS_ARGS[@]}" "${ROOT_DIR}/installer/orca-offline-bundle.nsi"

(cd "${DIST_DIR}" && sha256sum "${OUT_FILENAME}" > "${OUT_FILENAME}.sha256")

echo ""
echo "============================================================"
echo "  Build complete!"
echo "  Installer : ${OUT_FILE}"
echo "  SHA256    : $(cat "${OUT_FILE}.sha256")"
echo "  Orca      : ${ORCA_TAG}"
echo "  glab      : ${GLAB_TAG}"
echo "============================================================"

# Export metadata for GitHub Actions if running in CI
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    echo "orca_tag=${ORCA_TAG}"
    echo "glab_tag=${GLAB_TAG}"
    echo "installer_filename=${OUT_FILENAME}"
    echo "installer_path=${OUT_FILE}"
    echo "checksum_path=${OUT_FILE}.sha256"
  } >> "${GITHUB_OUTPUT}"
fi
