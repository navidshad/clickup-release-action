#!/usr/bin/env bash
#
# Post a GitHub Release's notes into a ClickUp Chat channel.
# Driven entirely by environment variables (set by action.yml or a local shell).
#
# Required env: CLICKUP_TOKEN, WORKSPACE_ID, CHANNEL_ID
# Optional env: VERSION RELEASE_NAME RELEASE_NOTES RELEASE_URL REPOSITORY
#               MESSAGE_TEMPLATE CONTENT_FORMAT DRY_RUN FAIL_ON_ERROR
#
set -euo pipefail

API_BASE="${CLICKUP_API_BASE:-https://api.clickup.com/api/v3}"
MAX_LEN=40000

# --- helpers ----------------------------------------------------------------

# Emit a GitHub Actions notice/warning if running in CI; always echo too.
log()  { echo "$*"; }
warn() { echo "::warning::$*" 2>/dev/null || true; echo "WARN: $*" >&2; }

# Write a key=value output for the action (no-op when run locally).
set_output() {
  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    echo "$1=$2" >>"$GITHUB_OUTPUT"
  fi
}

# Fail or warn depending on FAIL_ON_ERROR.
die_or_warn() {
  set_output message_id ""
  if [[ "${FAIL_ON_ERROR:-true}" == "true" ]]; then
    echo "::error::$*" 2>/dev/null || true
    echo "ERROR: $*" >&2
    exit 1
  fi
  warn "$*"
  exit 0
}

# --- validate ---------------------------------------------------------------

: "${CLICKUP_TOKEN:?CLICKUP_TOKEN is required}"
: "${WORKSPACE_ID:?WORKSPACE_ID is required}"
: "${CHANNEL_ID:?CHANNEL_ID is required}"

command -v jq   >/dev/null 2>&1 || { echo "jq is required" >&2; exit 1; }
command -v curl >/dev/null 2>&1 || { echo "curl is required" >&2; exit 1; }

CONTENT_FORMAT="${CONTENT_FORMAT:-text/md}"
DRY_RUN="${DRY_RUN:-false}"

DEFAULT_TEMPLATE='🚀 *{repo}* released *{version}*

{notes}

🔗 {url}'
MESSAGE_TEMPLATE="${MESSAGE_TEMPLATE:-$DEFAULT_TEMPLATE}"

# {date} = current UTC date (YYYY-MM-DD).
DATE_UTC="$(date -u +%Y-%m-%d)"

# --- render template --------------------------------------------------------
# Substitute placeholders without invoking a shell on the values (safe for
# arbitrary notes containing quotes, backticks, $, etc.). We build the content
# with jq so each placeholder value is injected literally.

CONTENT="$(
  jq -nr \
    --arg tpl   "$MESSAGE_TEMPLATE" \
    --arg version "${VERSION:-}" \
    --arg name    "${RELEASE_NAME:-}" \
    --arg notes   "${RELEASE_NOTES:-}" \
    --arg url     "${RELEASE_URL:-}" \
    --arg repo    "${REPOSITORY:-}" \
    --arg date    "$DATE_UTC" \
    '
    $tpl
    | gsub("\\{version\\}"; $version)
    | gsub("\\{name\\}";    $name)
    | gsub("\\{notes\\}";   $notes)
    | gsub("\\{url\\}";     $url)
    | gsub("\\{repo\\}";    $repo)
    | gsub("\\{date\\}";    $date)
    '
)"

# --- truncate to ClickUp's 40k limit ----------------------------------------

if (( ${#CONTENT} > MAX_LEN )); then
  suffix=$'\n\n… (full notes: '"${RELEASE_URL:-}"$')'
  keep=$(( MAX_LEN - ${#suffix} ))
  (( keep < 0 )) && keep=0
  CONTENT="${CONTENT:0:keep}${suffix}"
  warn "Release notes exceeded ${MAX_LEN} chars; truncated with a link to the release."
fi

URL="${API_BASE}/workspaces/${WORKSPACE_ID}/chat/channels/${CHANNEL_ID}/messages"

# Build the JSON body with jq so content is always valid JSON.
BODY="$(
  jq -nc \
    --arg content "$CONTENT" \
    --arg fmt "$CONTENT_FORMAT" \
    '{type: "message", content: $content, content_format: $fmt}'
)"

# --- dry run ----------------------------------------------------------------

if [[ "$DRY_RUN" == "true" ]]; then
  log "DRY RUN — not posting to ClickUp."
  log "POST ${URL}"
  log "Content-Format: ${CONTENT_FORMAT}"
  log "----- rendered message -----"
  log "$CONTENT"
  log "----------------------------"
  set_output message_id ""
  exit 0
fi

# --- post -------------------------------------------------------------------

resp_file="$(mktemp)"
trap 'rm -f "$resp_file"' EXIT

http_code="$(
  curl -sS -X POST "$URL" \
    -H "Authorization: ${CLICKUP_TOKEN}" \
    -H "Content-Type: application/json" \
    -H "Accept: application/json" \
    -d "$BODY" \
    -o "$resp_file" \
    -w '%{http_code}' || true
)"

resp_body="$(cat "$resp_file")"

if [[ "$http_code" != "200" && "$http_code" != "201" ]]; then
  log "ClickUp API responded HTTP ${http_code}:"
  log "$resp_body"
  die_or_warn "Failed to post release to ClickUp (HTTP ${http_code})."
fi

message_id="$(echo "$resp_body" | jq -r '.id // .data.id // empty' 2>/dev/null || true)"
log "Posted release to ClickUp channel ${CHANNEL_ID} (HTTP ${http_code}, message id: ${message_id:-unknown})."
set_output message_id "$message_id"
