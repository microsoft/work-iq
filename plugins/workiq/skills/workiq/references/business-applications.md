# Business Applications discovery and reads

Use `/businessapps/` for CRM, ERP and Power Apps records, environments and
operations. These are not Graph application registrations or this plugin's
Markdown skills. Do not substitute another MCP server or invent an API URL.

## Discover the application and paths

Reuse known exact paths for the requested resource and environment;
do not rediscover a known target or use retrieve/ask as an entity-tool preflight.

For an unresolved named Dataverse environment, fetch the environment inventory and
require an exact friendly-name or ID match; clarify ambiguous matches. If none
matches, report no accessible matching environment and stop. Do not search
unscoped, choose a similar/default environment, or infer tenant-wide absence.

For discovery, describe the requested business task and known scope in one focused
read-only `search_paths` call. Follow [path discovery](search-paths-work-iq.md)
and send only fields accepted by the connected tool schema.

Use returned `/businessapps/` paths for Business Applications entity operations.
Retain relevant results from other workloads for mixed requests; they do not
identify a Business Applications resource. No matching path does not mean
Business Applications is disabled.
For a successful no-match, do not repeat broad discovery: if the exact target
Dataverse environment is already resolved and the missing resource is a table,
inspect its supported tables collection for an exact match, following supported
paging when needed. Do not enumerate other environments.
Otherwise report the scoped miss and stop. An error is not a successful no-match;
timeout warnings also mean incomplete discovery. Read
[recovery](troubleshooting.md) before any permitted retry; never use inventory
as recovery from an access or policy denial.

For unknown identifiers, use discovery or inventory results; never guess an
environment, app, table, record, skill, API or operation name. Preserve casing and
opaque IDs. Inspect the returned definition/schema when needed to distinguish
reads from operations that change data.

## Choose the read

Use these inherited shapes only for the confirmed resource and supported contract:

| Request | Tool and path |
| --- | --- |
| Find an unknown resource or a skill for a task | search_paths with the business task and known scope |
| List Dataverse environments or resolve a named environment | fetch `/businessapps/environments/` |
| Inspect a table and its columns | fetch `/businessapps/environments/{environmentId}/tables/{tableName}` |
| Read a record | fetch `/businessapps/environments/{environmentId}/tables/{tableName}/records/{recordId}` |
| Inspect an app | fetch `/businessapps/environments/{environmentId}/apps/{appName}` |
| List/read an environment business skill | fetch `/businessapps/environments/{environmentId}/skills` or its returned skill path |
| Query Dataverse data | do_action on the supported `/businessapps/environments/{environmentId}/query` path, with schema-defined `{"querytext":"{supportedReadQuery}"}` |

Prefer the concrete table path over listing all tables. A table fetch supplies
metadata for read planning; do not automatically repeat it with get_schema.
Use get_schema for an explicit schema request or a missing operation contract,
not as an automatic second metadata read. A skill path returned by inventory
needs no additional search.
Business skills are not Copilot/A2A agents.

Before batching, read [fetch limits](fetch-work-iq.md#batches-paging-and-host-caps).
Batch independent exact reads with `entityUrls` within the same provider and
connected limits. Keep Graph and Business Applications in separate fetch calls.

Dataverse SQL queries use do_action, not call_function. Establish that the
query is read-only and supported; do not generate a write query under a read
request. If its inputSchema is not already returned, get_schema on the exact
query path with `operationType: "action"` before composing the body. Preserve
schema-defined `querytext`. Other business workloads use their advertised query
operations, not this Dataverse SQL recipe.
Select needed columns, filter early and bound rows or aggregate server-side;
avoid SELECT * and unbounded scans. Use the supported query dialect and
relationships, not guessed joins or field names. For cross-environment work,
query each confirmed environment separately and correlate returned keys locally;
do not assume cross-environment SQL joins.

For an app-specific request, prefer its advertised operations. A listed app table
does not establish record access. If record operations are absent, follow the
app's returned guidance; do not substitute environment table access or SQL to
bypass that limitation.

App operations come only from `get_schema`; use only operation names it returns.
They **omit `/records/`** and exist at two levels:

- **Table-level** (built-in record operations):
  `.../apps/{appName}/tables/{tableName}/operations/{operationName}`, such as
  `view`, `read`, `prepare_create`, `submit_create`, `prepare_update`,
  `submit_update`, `prepare_delete`, or `submit_delete`.
- **App-level** (custom operations a maker added to the app, not tied to a
  table): `.../apps/{appName}/operations/{operationName}`, listed by `get_schema`
  on the app path.

Send operation inputs in `jsonBody`; use the exact operation's inputSchema,
requesting it with get_schema when missing.

If the schema exposes a read-only `view` or `read` action, use its supported
arguments; never construct an app operation from an environment record path.

## Results and stopping

Report only returned records and fields, with their actual names and safe source
links where available. Follow supported paging for requested completeness or
disclose partial results. Missing fields, failed reads and empty results differ.
Business entity paths and schemas come from tool results, not a delegated answer.

Explicit access, privilege or policy denial stops the workflow. Do not switch
tables, views, app operations, agents or endpoints to work around it.
Read [recovery](troubleshooting.md) before any permitted retry.

## Routes

| Route | Intent | Read |
| --- | --- | --- |
| businessapps-actions | Create, update, delete or invoke a business operation | [Actions](business-applications-actions.md) |
