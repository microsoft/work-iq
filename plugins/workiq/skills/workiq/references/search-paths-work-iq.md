# search_paths

Discover entity paths and supported operations when the route is unknown or the
user explicitly requests path discovery. Only recipes documented in these references skip discovery,
including their Graph-shaped URLs. A familiar Graph URL alone is not a documented recipe.
This tool does not discover MCP tool names; use the connected catalog.

## Live argument contract

The connected catalog inspected for this guidance exposes required `query`
(string): either a natural-language resource/action description or a bare path
prefix (for example `/sharepoint/`). Never combine a path prefix with words or
operation names (for example `/sharepoint/ get_site_key lists`); such queries
return no results.
Older catalogs may expose a regex `filter` instead. Inspect the actual advertised
schema and send only its accepted fields; do not translate examples into guessed
arguments or try both interfaces after rejection.

There is no basis for inventing `backend`, `source`, or `provider` selectors.
Nor does path discovery imply that the entire catalog is Graph-only: retain
exact returned resource families and their domain contracts.

## Workflow

1. Make one focused discovery call that names the user's domain and the
   families they need (for example "Teams chat and channel messages", not
   "messages", which also matches mail). For a path inventory question, that one
   call is the whole discovery step: answer from its result and any saved capped
   output, and mark any requested family it did not return as unconfirmed. Never
   add paths the results did not return. If the call returns no paths, retry
   once with the bare prefix (for example `/sharepoint/`) or a plain-English
   description, then answer. Treat an empty result as a query problem, not proof
   that the capability is missing.
2. Inspect [get_schema](get-schema-work-iq.md) on the selected returned path when
   the operation's body or query shape is unfamiliar.
3. If the user also requested execution, resolve identities, prepare the action,
   obtain required confirmation for mutations, and execute once. Discovery alone
   is not execution, but discovering a path never grants authorization.

Use [recovery](troubleshooting.md) for failures. Explicit denial stops; no route,
agent, or tool substitution. An empty result means no matching path was confirmed
in that search, not that the entire service lacks the capability.

When asked to list, discover or show available paths or endpoints, count the
returned paths (N) and output a table with exactly N rows: one row per returned
path, showing its exact path and its supported operations. Every returned path
must appear as its own row, even when there are many. Do not group paths into
families or categories, show only examples, use "etc." or "and more", or
summarize any path in prose instead of a row. State "N paths returned" above
the table. Inspect an available saved capped result
before claiming coverage; if the response is truncated, qualify completeness.
Do not invent paths absent from the result.

## Examples for the `query` catalog

```json
{"query":"recent email messages and supported reply actions"}
```

```json
{"query":"/me/people"}
```

```json
{"query":"Planner plans and tasks"}
```

```json
{"query":"Teams chat and channel messages"}
```

## Copilot Connectors

Connector operations always need discovery; they have no documented known paths.
Search for the task-relevant system and operation, such as "search Salesforce
opportunities" or "ServiceNow incident update". Select the returned path whose
description and operations match, then always inspect [get_schema](get-schema-work-iq.md):
`fetch` for `call_function` reads or `action` for `do_action` writes.
Discovery does not replace semantic retrieval. Read [Connectors](connectors-work-iq.md)
before Connector calls; do not sweep unknown systems to guess a source.
