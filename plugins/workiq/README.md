# Work IQ Plugin

Version **3.7.3**. See the [changelog](./CHANGELOG.md) for version history.

Agent-host-neutral WorkIQ tools for compatible AI agents. Use native SharePoint
passages/structured text for supported SharePoint tasks. Find other workplace
evidence with `retrieve` and explicit source-based strategy, then write locally.
Use `ask` only for a requested Copilot or named-agent answer, and entity tools for
specific Microsoft 365, Business Applications and connected-system operations.

If `workiq` and `workiq-preview` are both installed, prefer **workiq-preview
only if its installed version is higher than workiq's** for overlapping requests. Compare numeric
`MAJOR.MINOR.PATCH` versions; prefer stable on ties, older preview or unknown
versions. Use the selected plugin's skill and configured tools; unavailable
retrieval does not trigger automatic `ask` or plugin fallback.
Standalone stable also uses retrieve-first routing.
Current `retrieve.query` and `search_paths.query` are single nonblank strings,
not arrays. The skill verifies exact sources and read/write intent before acting.
Teams guidance covers exact directory/member identity, topic/marker/URL reads
and known action contracts, plus extended routes for activity, message and chat
management, members and tags, settings and work location, meetings and channel
content, while preserving source restrictions, confirmation and
non-replay recovery.

## Capabilities

Each capability depends on the connected WorkIQ catalog, tenant configuration
and the user's permissions. Installing this plugin does not enable a provider,
grant access or prove availability. Discover the actual tool, path and schema
before use, and disclose any unavailable capability.

### SharePoint

Supported SharePoint tasks, including requests that supply only a URL, use the
`/sharepoint/` functions and actions before retrieve, Microsoft Search, Graph
reads or unrequested original-file access. See
[native operation and scope selection](./skills/workiq/references/sharepoint-work-iq.md),
[semantic passages and structured text](./skills/workiq/references/sharepoint-document-text.md)
and [library columns and CAML](./skills/workiq/references/sharepoint-library-metadata.md).

- Structured-text reads batch files by resolved site. A site with one file can
  use a single-file call.
- Paging uses supported returned continuations verbatim and discloses partial
  coverage.
- Path discovery uses a bare prefix or plain English, repairs an empty result
  once and lists every returned path as its own row.
- After empty native discovery, a documented Graph drive or list recipe can
  serve a concrete scoped read, never a path inventory.
- An explicitly requested original file can use drive-item `fetch_blob` when
  the Files CLI cannot run. Downloads keep the requested library and delivery mode.
- Explicit delegation and explicit original-file requests keep their routes.
  Explicit denial or declined installation stops the workflow.

### Copilot Connectors

Read the [Connector route](./skills/workiq/references/connectors-work-iq.md)
before connected-system calls. Semantic evidence, even inside one named system,
uses `retrieve` with `strategy: "copilot"`; `grounding` does not return Connector
content. Work items/tickets with no system named retrieve across connected
sources without a guessed capability filter. Named exact records, field-filtered
full lists, counts and writes use `search_paths`, `get_schema`, then
`call_function` reads or explicitly confirmed `do_action` writes.

An empty successful Connector search permits one rephrase, then one disclosed
targeted direct search in a named or clearly implied system. It never authorizes
a broad sweep, source expansion, error/timeout fallback or denial bypass.
Source links must be returned, not guessed; writes use IDs from structured reads.
Sign-in challenges are not denials, but only explicit pre-execution challenges
permit one retry after user sign-in; uncertain writes are never replayed.
Connector availability depends on configured connections and permissions.

### Teams

Messages in a named team, channel or chat are found with `fetch` lookups only.
The [message-target route](./skills/workiq/references/teams-message-target-work-iq.md)
calls one grounded `TeamsMessages` retrieve only when the container is not named
and acts on the hit's structured IDs. The
[scoped retrieval route](./skills/workiq/references/teams-retrieve-work-iq.md)
searches one named container for a topic. Summaries and catch-up read messages
directly.

Teams recipes cover unread chats, reactions, pins and threads; quote replies,
message removal and chat creation or rename; members and tags; apps and tabs;
presence; shared-channel access; team and channel settings, archiving, work
hours and work location; meetings, transcripts and AI insights; and channel
files and attachments. Filtered chat and channel lookup, message paging and date
queries, expanded thread replies and batched meeting-artifact reads keep exact
identity and completeness checks. Chat IDs are never guessed, and no fixed page
cap is assumed. Read-only and read-state tasks find an existing 1:1 chat and
never create one.

Writes call documented paths without `get_schema` on concrete IDs and report
2xx results without read-backs. For Teams writes, an exact explicit instruction
is approval once its target resolves uniquely. `submit_feedback` is called only
on request. Access-denial stops, mutation approval and non-replay rules apply.

### Mail, calendar and Business Applications

- [Mail reads](./skills/workiq/references/mail-read-work-iq.md#date-bounded-and-unread-acquisition)
  follow Microsoft Graph `$filter` and `$orderby` ordering rules.
  [Troubleshooting](./skills/workiq/references/troubleshooting.md#recovery-table)
  allows one bounded correction after an `InefficientFilter` error.
- The [reminder route](./skills/workiq/references/calendar-reminders-work-iq.md)
  reports every matching reminder or an evidenced scoped zero-match result, with
  coverage limits separate from known results. Failed reads and incomplete
  relevant pages are never reported as empty.
- [Business Applications](./skills/workiq/references/business-applications.md)
  covers discovery, scoped reads and operation contracts, including app-level
  custom operations.

### Office artifacts and Copilot Pages

The [Office artifact route](./skills/workiq/references/office-artifacts-work-iq.md)
creates and edits Word, Excel and PowerPoint artifacts through
`/office-agent-mcp/generate_artifact` and `/office-agent-mcp/edit_artifact` with
WorkIQ `do_action`. It preserves complete-content Markdown outlines, exact app
names, verbatim edit URLs, approval, non-replay and MCP result and sensitivity
handling.

The [Copilot Pages route](./skills/workiq/references/pages-work-iq.md)
creates and edits Pages through `/pages/create_page` and `/pages/edit_page`.
Pages use the user's non-empty `userRequest`, plus the exact existing Page URL
for edits. Creation requires a `.page` resource link; confirmed in-place edits
may return no new link. Only an explicit concurrent-edit conflict permits one
edit retry after reading the latest Page and regenerating the edit. SharePoint
site-page downloads stay on their own route.

These providers are not available in every tenant. Installing this plugin does
not enable them.

### WorkIQ files and discovered artifacts

WorkIQ file objects and `file-transfer` client actions use the
[Files CLI guide](./skills/workiq/references/workiq-files-cli.md).
The skill checks that `workiq-files` is available before invoking WorkIQ
file-transfer upload/download provider paths, including SharePoint. It installs
the CLI only if missing and with explicit user approval for global software;
declining stops without invoking transfer paths or using another transfer method.
Metadata-only requests and native Graph drive-content/mail-attachment downloads
need no CLI setup. Installation, EULA acceptance, sign-in and transfer consent
remain separate. File resolution uses documented WorkIQ paths rather than
inferred Graph filename aliases. Upload-to-download handoffs resolve provider
identity before requesting a new download reference.

[Discovered artifacts](./skills/workiq/references/discovered-artifacts.md)
from a discover `url` or `data.url` download with the Files CLI first.

When the Files CLI command or runtime cannot run in the agent, the skill can use
bundled PowerShell upload, download and discovered-artifact scripts as a backup.
Denials, failed transfers and uncertain uploads never trigger the backup. The
scripts use package-local paths, advertised provider projections and stop after
an authentication rejection. They require PowerShell 7.2 or later; Windows
PowerShell 5.1 is not supported. If a suitable `pwsh` runtime is absent, the
skill reports the unmet prerequisite and does not install it. The scripts run
under your normal PowerShell execution policy; the skill never bypasses it.

### Guidance highlights

- [Batch mechanics](./skills/workiq/references/fetch-work-iq.md#batches-paging-and-host-caps):
  Graph's 50-URL ceiling, lower advertised limits, provider-homogeneous batches
  and per-result handling. Do not assume mixed-provider batching is supported by
  the connected service; keep Graph and Business Applications reads separate.
- [Mail attachments](./skills/workiq/references/mail-attachments-work-iq.md):
  actual attachment identity and the bounded first Inbox file download. Other
  folder/date/chronological requests keep their supported acquisition contracts.
  Use the Inbox recipe only when the connected contract supports the exact combination.
- [Teams presence and sync](./skills/workiq/references/teams-presence-work-iq.md):
  load the function contract before delta, without loading it for every presence read.
- [Library metadata](./skills/workiq/references/sharepoint-library-metadata.md):
  requested inline tables/aggregates, disclosed output limits and diagnostic-specific
  local filtering/sorting. Unsupported continuation fallbacks remain excluded.
- [Business operations](./skills/workiq/references/business-applications-actions.md):
  table deletion needs a supported discovered path and confirmation of whole-table scope.
- [Retrieval](./skills/workiq/references/retrieve-work-iq.md):
  source-based strategy selection, status, proposal comparison and ownership
  examples use retrieve plus local synthesis, not implicit ask delegation.
- [Content reader](./skills/workiq/references/files-content-work-iq.md):
  separates available parsing and visual evidence from bytes and from requested
  artifact completion. Unsupported capabilities remain explicit limitations.
- Empty-result recovery preserves the request's constraints. Exact version, type
  and source checks, relationship and year preservation, current-plan approval
  and effective-recipient checks apply before acting.
- Default mark-unread behavior is separate from an explicit timestamp boundary.
  Unread state does not depend on message-list order, and the explicit-cutoff
  lookup uses the exact selected message.

## Progressive guidance loading

Before summarizing status from retrieved evidence, structured reads or delegated
answers, load the shared [status safeguards](./skills/workiq/references/status-work-iq.md).
Preserve material qualifiers, milestone boundaries, unconfirmed approvals and
substantive source dates.

`SKILL.md` keeps routing and universal safety rules. Read the selected domain
index, then only the operation leaf and its `Required before use` links before
the relevant call. Mutation prerequisites load before writes; recovery loads
before retry or reconciliation. Before any same-objective retrieval follow-up,
load the evidence-repair route, including after successful but insufficient or
capped evidence. Such gaps do not themselves authorize broader retrieval.

Leaves are package-local and never require the preview package. Reuse only
available verbatim guidance; reread on uncertainty and stop if required text is
unavailable. This is not a host-enforced loader, unloading mechanism or proof of
model behavior.

## General rules and examples

Use entity tools when the user identifies a specific item or a bounded/filtered
listing: "list my unread emails from Alex this week" is a mail read.
"What did Alex say about the release?" needs retrieved evidence and local
synthesis. "Ask Copilot to summarize the release" explicitly requests its answer.
A name or date alone does not identify the data source. Multi-domain tasks follow
each operation's instructions, not one generic recipe.

Examples retain details that cannot safely be inferred: API paths, casing,
wrappers, typed IDs, query restrictions, etags and effect distinctions.
Variable subjects, recipients, task titles and durations are request-derived
placeholders, not defaults. Keep contrastive examples that teach a different
concept, such as DST boundary offsets or escaping before URL encoding.

Shared rules may be consolidated only when required before the relevant call,
through `Required before use` links or an explicit condition-specific before-use
instruction. Conditional requirements apply to their step, not to every route.
Action-wrapper leaves are retained because they attach
mutation prerequisites to write routes; known recipes still need no redundant
discovery.

### Scoped reads and truthful output

- [People](./skills/workiq/references/people-work-iq.md#directory-relationships-and-hierarchy-scope):
  resolve the requested subject, relationship and hierarchy depth; an empty
  subtree is not the manager's team, and a partial population is not a full total.
- [Output](./skills/workiq/SKILL.md#read-results-and-queries):
  retain readable names and actual source links; never invent links or expose
  credential-bearing URLs as citations.
- [Selection](./skills/workiq/references/mutation-work-iq.md#selection-and-disclosure):
  show relevant minimum identifying details, not unrelated private records;
  the shared [read/disclosure rules](./skills/workiq/SKILL.md#read-results-and-queries)
  also apply to authorised own-private-data reads.
- [Content](./skills/workiq/references/fetch-blob-work-iq.md#content-versus-pointers):
  delivered bytes may be a pointer/stub rather than the requested body. A missing
  content reader is a capability limitation, not permission to guess endpoints.
- [Queries](./skills/workiq/SKILL.md#read-results-and-queries):
  establish combination support. [Named-event lookup](./skills/workiq/references/calendar-read-work-iq.md#named-event-lookup)
  uses a bounded view and local matching unless another supported contract applies.

Shared output/query safeguards are always loaded. Known recipes need no discovery;
continuation/cap handling and URL comparison load the corresponding fetch
mechanics before use.

### Business Applications and SharePoint

- [Business Applications](./skills/workiq/references/business-applications.md)
  uses read-only `search_paths` discovery and direct `fetch` for known paths and
  inventories, preserving exact environment scope and incomplete-result limits.
  Use `get_schema` for explicit schema requests or missing operation contracts.
  Bounded SQL applies to Dataverse, not every business workload. App-specific
  requests honor advertised record access and both table-level and app-level
  operations. The
  [action leaf](./skills/workiq/references/business-applications-actions.md)
  requires mutation prerequisites; missing named capabilities do not authorize
  substitutes or delegated goals, and read access does not establish
  write/customization privilege.
- [SharePoint sites](./skills/workiq/references/sharepoint-sites-work-iq.md)
  resolves supplied sites and group-backed libraries using returned IDs.
  [Structured search](./skills/workiq/references/sharepoint-search-work-iq.md)
  is for explicitly requested listings/searches, not a replacement for ordinary
  workplace retrieval. The [page leaf](./skills/workiq/references/sharepoint-page-work-iq.md)
  handles explicitly named site-page downloads with driveItem identity.
- [Library metadata](./skills/workiq/references/sharepoint-library-metadata.md)
  reads actual columns and checks the requested population and count coverage.
  Mixed column/content requests use structured fields plus local synthesis,
  not implicit ask delegation. Explicit denial remains terminal on every route.

## Host bindings

Copilot, Claude and Codex manifests point to `./skills/`; the bundled MCP
configuration names `workiq`. Use each host's supported loader/connector
and resolve exact advertised tool names from its connected catalog. Do not infer
tool prefixes, rewrite server-identity policy to fit a harness, or silently bind
another plugin's tools. Matching manifests are not proof of actual host loading.

## Installation

Use the selected host's plugin/skill loader and MCP connection mechanism. This
package includes `.github/plugin/plugin.json`, `.claude-plugin/plugin.json`, and
`.codex-plugin/plugin.json`; see [installation by host](../../PLUGINS.md#installation-by-host).
The shared skill policy is the same across hosts. Connecting MCP tools alone
does not automatically load the bundled instructions.

### Via GitHub Copilot CLI Plugin Marketplace

Run from the repository root:

```bash
copilot plugin install ./plugins/workiq
```

Restart your Copilot CLI session after installation to load the skill.
Alternatively, register the `microsoft/work-iq` marketplace, then install:

```bash
/plugin marketplace add microsoft/work-iq
/plugin install workiq@work-iq
```

### Windows session-local loading

If the host rejects a local path with `Invalid plugin spec`, use Copilot CLI's
supported `--plugin-dir` option from the repository root in PowerShell:

```powershell
$plugin = (Resolve-Path .\plugins\workiq).Path
copilot --plugin-dir $plugin
```

This is session-local loading, not persistent installation. After every change,
exit and start a fresh session with the same option so it reads the updated
files. Do not copy the plugin into another installed package or change MCP
configuration to work around authentication. Sign in to `workiq` when
the host requests enterprise OAuth; Git login is separate.

### Bundled hosted MCP configuration

The bundled `.mcp.json` uses the configuration below. Apply it through your host's
supported remote-MCP connector; configuration wrappers and OAuth fields are
host-specific and should not be copied blindly between clients.

```json
{
  "mcpServers": {
    "workiq": {
      "type": "http",
      "url": "https://workiq.svc.cloud.microsoft/mcp",
      "oauthClientId": "ba081686-5d24-4bc6-a0d6-d034ecffed87",
      "oauthPublicClient": true,
      "auth": {
        "redirectPort": 12798
      }
    }
  }
}
```

The plugin connects to the hosted WorkIQ MCP prod endpoint. It does **not** launch a local MCP server for tool calls.

## Updating

The MCP tool surface is served by the hosted WorkIQ endpoint above, so updating a local package is not required for MCP tool calls.
To update skill policy, reinstall/reload the plugin using the selected host's
mechanism and start a fresh session where required. Record loading and behavioral
validation per host; a Copilot CLI check does not validate other agents.

## Usage

The plugin exposes the WorkIQ MCP tool surface — read **and** write — from `https://workiq.svc.cloud.microsoft/mcp`.

### Gather work context (`retrieve`, preview)

Use `retrieve` first for workplace questions, summaries, comparisons, and implementation context the calling agent will answer itself. It returns hits and grounding `markdown` with citations and source metadata. Question wording or a request to summarize does not imply delegation.

| Strategy | When to use |
|----------|-------------|
| `grounding` (API default) | The answer is known to be in indexed M365 content, such as SharePoint, OneDrive, Teams or Outlook. |
| `copilot` | The source is unknown, connected enterprise sources might be needed, or broader retrieval is explicitly requested. Start here directly within the authorized source scope, without a Grounding probe. |

Send `strategy` explicitly, even though omission defaults to `grounding`.
Both strategies return evidence, not an `ask` answer: `copilot` strategy is still
caller-owned retrieval, not delegation. `GraphConnectors` requires `copilot`;
never silently drop a required source or broaden an explicit Grounding-only scope.
Dataverse and Power BI are roadmap sources, not currently supported retrieval
sources, even if a Dataverse capability appears in the schema. Disclose that
limitation rather than claiming support.

Follow the [published retrieval contract](https://learn.microsoft.com/en-us/microsoft-365/copilot/extensibility/work-iq/mcp/retrieve)
and discover the connected tool's current schema for argument shapes.

**Availability is tenant-dependent.** Discover the actual tool and schema; installing this plugin does not enable preview retrieval. If absent or unable to select a required strategy, disclose the limitation. No automatic `ask` fallback: the user must select delegated answering as an alternative. Exact entity operations remain on entity tools. Never bypass an access/policy denial.

Synthesize sufficient evidence locally. Empty results, caps, errors, and timeouts do not automatically justify broader retrieval. At most one targeted broader escalation per objective is allowed for a concrete missing source within the user's scope; no repeated strategy switching or final `ask` resynthesis.

```
"Gather work context and design decisions to ground my Project X implementation"
"Find Project X evidence across our connected enterprise sources"
"Gather Project X rollout context from indexed SharePoint, email, and Teams content"
```

See the [retrieve reference](./skills/workiq/references/retrieve-work-iq.md) for parameters, capability filters, citations, and bounded recovery.

### Intentional agent delegation (`ask`, `list_agents`)

Use `ask` when the user explicitly requests Copilot's or a specific agent's answer. Default Copilot needs no retrieval or discovery preflight. For a named agent, reuse its known ID or discover it with `list_agents`; resolve ambiguity without silently substituting Copilot. Attribute the answer and reuse the returned `conversationId` only for an appropriate continuation with the same agent.

```
"Ask Microsoft 365 Copilot what is blocking Project Aurora"
"Ask the release-readiness agent whether Aurora is ready to ship"
"Ask that same agent which of those blockers is most urgent"
```

### Structured reads (`fetch`, `search_paths`, `get_schema`, `fetch_blob`)

```
"List my unread emails from Sarah this week"
"What meetings do I have Monday?"
"Show me the channels in the DevX team"
"List files in my OneDrive 'Specs' folder"
"Who are Rob's direct reports?"
```

### Writes (`create_entity`, `update_entity`, `delete_entity`, `do_action`)

> ⚠️ Mutations require specific confirmation, including persisted drafts and read-state changes. A read-only action such as free/busy is not a mutation merely because it uses `do_action`. The skill preserves the intended action, executes once, and reports completed, accepted/pending, blocked, awaiting confirmation, or unknown outcomes from actual evidence.

```
"Send the draft email to the engineering distribution list"
"Create a calendar event Friday at 3pm with the design team"
"Accept the 2pm meeting from Rob"
"Decline the Monday standup — I'll catch up on the recording"
"Mark Sarah's last three emails as read"
"Reply to the deadline thread with 'on track for Friday'"
"Move the design review thread to the Archive folder"
```

`fetch_blob` downloads binary content up to 4 MB and returns it base64-encoded with metadata.

File objects at `workiq://file/{id}`, `/api/beta/files/{id}` or `/api/files/{id}`, and WorkIQ `file-transfer` client actions use the skill's [Files CLI reference](./skills/workiq/references/workiq-files-cli.md). The CLI requires Node.js 20+; installing the plugin does not install it or accept its terms. EULA acceptance requires explicit user permission.

> ⚠️ `upload_blob` is not released. Creating an upload session is supported separately from sending bytes: “session created; no bytes uploaded” is not “file replaced.”

### Building or publishing an M365 Copilot agent or plugin

WorkIQ handles Microsoft 365 **data**, not the agent/plugin development
lifecycle. Requests such as "create a declarative agent", "validate my agent",
or "publish my M365 plugin" are handed off to **Work IQ Dev Tools (WIQD)**.

> **Preview:** WIQD is experimental, not production-ready, and not officially
> supported. Expect breaking changes.

The skill checks loaded skills and installed plugins first. If WIQD is missing,
it asks for explicit confirmation before installing from `awesome-copilot`:

```bash
copilot plugin install wiqd@awesome-copilot
```

`awesome-copilot` (`github/awesome-copilot`) is included by default in Copilot CLI.
If it is not registered, the skill asks for approval before adding it with
`copilot plugin marketplace add github/awesome-copilot`.

Restart your Copilot CLI session after installation, then re-send your original
request so the `wiqd` skill can guide setup and the lifecycle.
See the [handoff reference](./skills/workiq/references/wiqd.md).
Other hosts use their supported plugin managers; Copilot CLI installation
does not install WIQD into another host.

## Skills

The skill opens with a compact dispatcher. Read the applicable canonical contract:
[files](./skills/workiq/references/files-work-iq.md),
[calendar](./skills/workiq/references/calendar-work-iq.md),
[mail](./skills/workiq/references/mail-work-iq.md),
[Teams](./skills/workiq/references/teams-work-iq.md), or
[agents](./skills/workiq/references/agents-work-iq.md).
The [targeted workflows guide](./skills/workiq/references/workflows-work-iq.md) dispatches
setup, people, and cross-domain sequencing; it is not a universal preflight.
[Troubleshooting](./skills/workiq/references/troubleshooting.md)
owns operation-aware recovery.

| Skill | Description |
|-------|-------------|
| [**workiq**](./skills/workiq/SKILL.md) | Retrieve-first context with source-based strategy selection; intentional agent delegation; exact reads/writes and Graph downloads on entity tools; WorkIQ files API transfers via Files CLI |

## Platform Support

Supported on `win_x64`, `win_arm64`, `linux_x64`, `linux_arm64`, `osx_x64`, and `osx_arm64`.

## License

See the root [LICENSE](../../LICENSE) file.
