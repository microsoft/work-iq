# Business Applications actions

## Required before use

- [Business discovery](business-applications.md)
- [Mutation prerequisites](mutation-work-iq.md)

## Prepare and confirm

Resolve the exact environment, target and operation before acting; reuse known
paths instead of repeating discovery. A successful
record read does not establish customization or write privilege. Inspect the
matching create/update/action schema for an unfamiliar body; it describes that
operation's inputs, not another resource's fields.
For app operations, Custom APIs and in-app MCP tools, use get_schema with
`operationType: "action"` on the exact operation path unless its inputSchema was
already returned. Even a complete user-supplied path does not establish body keys.

If the user has not approved the effect, remain on discovery and reads. Do not
send a write just to let the server reject it. Prepare the exact target, changes
and consequences, then obtain required confirmation.

## Choose the operation

Use only paths and payload fields confirmed by discovery and the live schema:

| Effect | Tool and inherited shape |
| --- | --- |
| Create a table | create_entity on the returned tables collection; schema-defined tableName, columns and optional displayName/description |
| Create a record | create_entity on `.../tables/{tableName}/records`, with `{"item":{...}}` when the schema confirms that wrapper |
| Update/delete a record | update_entity/delete_entity on the exact returned record path |
| Delete a table | delete_entity on the exact discovered table path, only when supported and the user confirmed deletion of the whole table, not a record |
| Create/update/delete a business skill | Matching entity tool on the discovered skills collection or concrete skill path |
| App operation | do_action on the exact returned app-scoped operation; use prepare_* then submit_* only when exposed |
| Custom API or in-app MCP operation | do_action on the discovered concrete API/tool path with schema-defined inputs |

## Named capabilities and customization

For a requested named skill, operation or Custom API, require an exact capability
match in the requested environment. Fetch its returned definition when needed.
If absent from the searched scope, say so and stop; do not substitute a similar
capability, invent a result, or delegate an open-ended goal as a workaround.
Offer discovered alternatives only as choices, not automatic replacements.

For customization, confirm the requested table/schema change and the supported
operation. Record-level access is not customization permission. A saved view,
record update or different app artifact is not a substitute for an unavailable
schema change. Report a locked or managed restriction only when the actual
diagnostic establishes it; do not infer it from a generic error.

## Completion and failure

Execute the approved operation once. Report the actual final, pending, partial
or unknown result; draft creation is not sending.

Missing privilege, access or policy denial is terminal. Do not write a different
record, table, view, skill or app artifact as a workaround. Never replay an
ambiguous write or claim completion from discovery or preparation.
