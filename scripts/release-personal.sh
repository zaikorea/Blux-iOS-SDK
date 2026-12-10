#!/bin/bash
#
# 개인 테스트용 태그 생성 스크립트
#
# 배포는 태그 push로 끝난다: SPM이 태그로 버전을 받아 간다. CocoaPods Trunk는 2026-12-02부터
# 새 버전을 받지 않아 등록 단계가 없다.
#
# 사용법:
#   ./scripts/release-personal.sh [GITHUB_USERNAME]
#
# 예시:
#   ./scripts/release-personal.sh           # GitHub username 자동 감지
#   ./scripts/release-personal.sh johndoe   # username 직접 지정
#
# 생성되는 태그: BASE_VERSION-USERNAME.YYYYMMDD.COMMIT_HASH
# 예: BASE_VERSION=0.0.1 → 0.0.1-johndoe.20260225.abc1234
#
# 버전 SSoT: SdkConfig.swift의 sdkVersion. 태그가 가리키는 소스의 sdkVersion은 BASE_VERSION 그대로다.
#
# 받는 쪽: Xcode의 Package Dependencies에서 이 태그를 Exact Version으로 지정하고,
# stg로 붙이려면 앱(과 NSE)의 Info.plist에 BluxStage=stg를 넣는다.

set -euo pipefail
IFS=$'\n\t'

START_SECONDS=$SECONDS

SDK_CONFIG_PATH="${SDK_CONFIG_PATH:-BluxClient/Classes/SdkConfig.swift}"
GITHUB_USERNAME="${1:-}"

die() {
    echo "Error: $*" >&2
    exit 1
}

require_cmd() {
    command -v "$1" >/dev/null 2>&1 || die "Missing required command: $1"
}

parse_sdk_version() {
    ruby -ne 'if $_ =~ /sdkVersion\s*=\s*"([^"]+)"/; puts $1; exit; end' "$1"
}

# publish.sh와 동일한 태그 형식 검증 (stg personal만 허용)
STG_PERSONAL_RE='^[0-9]+\.[0-9]+\.[0-9]+-[a-z0-9][a-z0-9-]*\.[0-9]{8}\.[a-f0-9]{7,40}$'

validate_tag() {
    local v="$1"
    if [[ "${v}" =~ ${STG_PERSONAL_RE} ]] && [[ ! "${v}" =~ -internal\. ]]; then
        return 0
    fi
    die "Invalid personal tag format: '${v}' (expected: x.y.z-USERNAME.YYYYMMDD.COMMIT_HASH)"
}

require_cmd git
require_cmd ruby

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    die "This script must be run inside a git repository."
fi

if ! git remote get-url origin >/dev/null 2>&1; then
    die "Remote 'origin' not found. Configure origin first."
fi

if [ ! -f "$SDK_CONFIG_PATH" ]; then
    die "SdkConfig not found: $SDK_CONFIG_PATH"
fi

# SdkConfig.swift에서 BASE_VERSION 읽기 (SSoT)
BASE_VERSION="$(parse_sdk_version "$SDK_CONFIG_PATH")"
if [ -z "$BASE_VERSION" ]; then
    die "Failed to parse sdkVersion from $SDK_CONFIG_PATH"
fi

# GitHub username 자동 감지 (gh CLI 사용) 또는 git config에서 추출
if [ -z "$GITHUB_USERNAME" ]; then
    if command -v gh &> /dev/null && gh auth status &> /dev/null 2>&1; then
        GITHUB_USERNAME=$(gh api user -q '.login' 2>/dev/null | tr '[:upper:]' '[:lower:]')
    fi

    if [ -z "$GITHUB_USERNAME" ]; then
        GITHUB_USERNAME=$(git config user.name 2>/dev/null | tr ' ' '-' | tr '[:upper:]' '[:lower:]')
    fi
fi

if [ -z "$GITHUB_USERNAME" ]; then
    echo "Error: Could not detect GitHub username. Please provide it as argument." >&2
    echo "Example: $0 johndoe" >&2
    exit 1
fi

DATE=$(date +%Y%m%d)
COMMIT_HASH=$(git rev-parse --short HEAD)

TAG="${BASE_VERSION}-${GITHUB_USERNAME}.${DATE}.${COMMIT_HASH}"

validate_tag "$TAG"

echo "=== Blux iOS SDK: Personal Release ==="
echo "BASE_VERSION : $BASE_VERSION (from $SDK_CONFIG_PATH)"
echo "Tag          : $TAG"
echo ""

# dirty check
ALLOW_DIRTY="${ALLOW_DIRTY:-0}"
if [ "$ALLOW_DIRTY" != "1" ]; then
    if ! git diff --quiet || ! git diff --cached --quiet; then
        die "Working tree is dirty. Commit/stash changes or run with ALLOW_DIRTY=1."
    fi
fi

# 태그 생성 (이미 있으면 재사용)
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null 2>&1; then
    echo "Tag already exists locally: $TAG (reusing)"
else
    git tag "$TAG"
    echo "Created tag: $TAG"
fi

# 태그 푸시
echo "Pushing tag to origin..."
git push origin "$TAG"

echo ""
echo "Waiting for remote to recognize the tag..."

REMOTE_WAIT_MAX="${REMOTE_WAIT_MAX:-60}"
REMOTE_WAITED=0
REMOTE_INTERVAL="${REMOTE_INTERVAL:-2}"
while [ "$REMOTE_WAITED" -lt "$REMOTE_WAIT_MAX" ]; do
    if git ls-remote --exit-code --tags origin "refs/tags/$TAG" >/dev/null 2>&1; then
        echo "Remote tag is visible: $TAG"
        break
    fi
    echo "Remote tag not visible yet... (${REMOTE_WAITED}s)"
    sleep "$REMOTE_INTERVAL"
    REMOTE_WAITED=$((REMOTE_WAITED + REMOTE_INTERVAL))
done

if ! git ls-remote --exit-code --tags origin "refs/tags/$TAG" >/dev/null 2>&1; then
    die "Remote did not expose tag '$TAG' within ${REMOTE_WAIT_MAX}s. Please retry later."
fi

echo ""
echo "=== Done! ==="
echo "Tag    : $TAG"
echo "Elapsed: $((SECONDS - START_SECONDS))s"
