# Changelog

Notable changes to the Work IQ plugin, newest first. Versions use numeric
`MAJOR.MINOR.PATCH` numbers.

## 3.7.3 - 2026-12-11

- The bundled PowerShell file-transfer backup scripts send requests only to the
  public WorkIQ service.

## 3.7.1 - 2026-12-10

Changes since 3.0.0:

- **SharePoint:** SharePoint tasks, including requests that contain only a URL,
  use native SharePoint actions for discovery, semantic passages, structured
  text, library metadata, browsing and authorized changes. Original files are
  downloaded only when you ask for them.
- **Copilot connectors:** questions about connected systems use Copilot
  retrieval. Exact records, field filters, counts and writes use the
  connector's discovered operations, and writes require your confirmation.
- **Teams:** messages in a named team, channel or chat are read directly.
  Search is used only when the conversation is not named or for a topic inside
  one named conversation.
- **Office documents and Copilot Pages:** create or edit Word documents, Excel
  workbooks, PowerPoint presentations and Copilot (Loop) Pages after you
  approve the change. This feature is a small preview not available to every
  Microsoft 365 tenant.
- **File transfers:** uploads and downloads check that the WorkIQ Files CLI is
  ready, and install it only with your approval. When the CLI cannot run, a
  bundled PowerShell 7.2+ backup can transfer files and download discovered
  artifacts. Refusals, denials and failed or uncertain transfers stop without
  using another method.
- **Mail:** filtered and sorted mail reads follow Microsoft Graph ordering
  rules, with one bounded correction for `InefficientFilter` errors.
- **Business Applications:** corrected discovery, scoped reads and operation
  contracts. App-level custom operations are kept.
- **Files:** file names are resolved through documented WorkIQ paths rather
  than guessed Microsoft Graph aliases.

## 3.0.0 - 2026-11-06

- **Breaking:** for workplace questions, the plugin finds evidence with
  `retrieve`, chooses sources for each request and writes the answer itself.
  `ask` is used only when you request an answer from Copilot or a named agent.
- Guidance loads progressively: only the instructions needed for the current
  task are read.
- Expanded Teams support: unread chats, reactions, pins, threads, members and
  tags, team and channel settings, meetings, transcripts, tabs, apps and
  channel files.
- WorkIQ file objects and file transfers use the WorkIQ Files CLI.
- Requests to build, validate or publish Microsoft 365 Copilot agents and
  plugins are handed off to the separate Work IQ Dev Tools (WIQD) plugin.
- Status summaries keep material qualifiers and source dates. Reminder results
  list every match and never report failed or incomplete reads as empty.
- Adds Claude listing metadata and OpenAI submission packaging.

## 2.0.2 - 2026-08-17

- Improved routing guidance for choosing between tools.

## 2.0.1 - 2026-08-04

- Added guidance for downloading file content with `fetch_blob`.

## 2.0.0 - 2026-06-16

- Uses the hosted WorkIQ MCP server instead of a local server.
- Adds the full read and write tool surface (fetch, create, update, delete,
  actions, functions, schema discovery and file content) alongside `ask`.

## 1.0.0

- Initial release with the `ask` tool through a local MCP server.
