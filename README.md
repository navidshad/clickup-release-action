# Post Release to ClickUp

A tiny, dependency-free GitHub **composite action** that posts a GitHub Release's
notes into a **ClickUp Chat channel** using the [ClickUp Chat v3 API](https://developer.clickup.com/reference/createchatmessage).

No Node build, no Docker — just `bash` + `curl` + `jq` (all preinstalled on GitHub-hosted runners).

```yaml
- uses: navidshad/clickup-release-action@v1
  with:
    clickup_token: ${{ secrets.CLICKUP_TOKEN }}
    workspace_id:  ${{ vars.CLICKUP_WORKSPACE_ID }}
    channel_id:    ${{ vars.CLICKUP_CHANNEL_ID }}
```

---

## Quick start

### Pattern A — standalone, on every published release (recommended for most repos)

Create `.github/workflows/release-to-clickup.yml`:

```yaml
name: Announce release in ClickUp
on:
  release:
    types: [published]

jobs:
  announce:
    runs-on: ubuntu-latest
    steps:
      - uses: navidshad/clickup-release-action@v1
        with:
          clickup_token: ${{ secrets.CLICKUP_TOKEN }}
          workspace_id:  ${{ vars.CLICKUP_WORKSPACE_ID }}
          channel_id:    ${{ vars.CLICKUP_CHANNEL_ID }}
```

The action defaults `version`, `release_notes` and `release_url` from the release
that triggered the workflow, so no other inputs are required.

> ⚠️ **GITHUB_TOKEN caveat.** A release created by a workflow using the built-in
> `GITHUB_TOKEN` (e.g. `gh release create` or `actions/create-release`) does **not**
> trigger `on: release` workflows — GitHub blocks that to prevent recursion. If your
> releases are created by automation, use **Pattern B** (call this action in the same
> job) or create releases with a PAT.

### Pattern B — inside an existing deploy/release job

```yaml
- name: Create GitHub Release
  id: release
  run: |
    gh release create "$TAG" --generate-notes
    echo "url=$(gh release view "$TAG" --json url -q .url)" >>"$GITHUB_OUTPUT"
    echo "notes=$(gh release view "$TAG" --json body -q .body)" >>"$GITHUB_OUTPUT"
  env:
    GH_TOKEN: ${{ github.token }}

- name: Announce in ClickUp
  uses: navidshad/clickup-release-action@v1
  with:
    clickup_token: ${{ secrets.CLICKUP_TOKEN }}
    workspace_id:  ${{ vars.CLICKUP_WORKSPACE_ID }}
    channel_id:    ${{ vars.CLICKUP_CHANNEL_ID }}
    version:       ${{ env.TAG }}
    release_notes: ${{ steps.release.outputs.notes }}
    release_url:   ${{ steps.release.outputs.url }}
    fail_on_error: false   # don't fail the deploy if ClickUp is down
```

---

## Inputs

| Input | Required | Default | Description |
|---|---|---|---|
| `clickup_token` | ✅ | — | ClickUp API token (`pk_...`). Store as a **secret**. |
| `workspace_id` | ✅ | — | ClickUp workspace id. Not secret — use a repo **variable**. |
| `channel_id` | ✅ | — | ClickUp Chat channel id to post into. Not secret. |
| `version` | | `${{ github.event.release.tag_name }}` | Release tag/version. |
| `release_name` | | `${{ github.event.release.name }}` | Release title. |
| `release_notes` | | `${{ github.event.release.body }}` | Release notes (markdown). |
| `release_url` | | `${{ github.event.release.html_url }}` | Link back to the release. |
| `repository` | | `${{ github.repository }}` | `owner/repo` label. |
| `message_template` | | see below | Layout; placeholders `{version} {name} {notes} {url} {repo} {date}`. |
| `content_format` | | `text/md` | `text/md` or `text/plain`. |
| `dry_run` | | `false` | Render & log the payload without posting. |
| `fail_on_error` | | `true` | If `false`, a failed post only warns (job stays green). |

Default `message_template`:

```
🚀 *{repo}* released *{version}*

{notes}

🔗 {url}
```

## Outputs

| Output | Description |
|---|---|
| `message_id` | Id of the created ClickUp message (empty on dry-run/failure). |

---

## Getting your ClickUp ids

- **Token** — ClickUp → *Settings → Apps → API Token* (a personal `pk_...` token), or an OAuth access token.
- **Workspace id** — the numeric id in your ClickUp URL: `app.clickup.com/<workspace_id>/...`.
- **Channel id** — open the Chat channel; the id is in the URL, or list channels via
  `GET https://api.clickup.com/api/v3/workspaces/<workspace_id>/chat/channels`.

Add them to your repo:

```bash
gh secret   set CLICKUP_TOKEN        --body 'pk_xxx'
gh variable set CLICKUP_WORKSPACE_ID --body '1234567'
gh variable set CLICKUP_CHANNEL_ID   --body 'abcd-...'
```

## License

MIT — see [LICENSE](LICENSE).
