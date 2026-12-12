# SharePoint library metadata

## Required before use

- [SharePoint native operations](sharepoint-work-iq.md)

## SharePoint library columns

For explicitly requested library columns or filtering/counting/grouping/sorting
by them, use native `/sharepoint/get_list_schema` and `/sharepoint/list_items`,
not retrieved document text, Graph list-item recipes or downloaded files.
A document author/owner mention is not the library's Owner column.

1. Reuse the site ID and URL from [site lookup](sharepoint-sites-work-iq.md).
   If the selected native operation requires `siteKey`, obtain it from that
   exact URL with `get_site_key` and preserve the returned opaque key.
2. Resolve the exact library with `discover_sharepoint_lists`; keep its `listId`,
   URL and item count. A drive id is not a list id.
3. Read the native schema:

```json
{
  "functionUrl": "/sharepoint/get_list_schema",
  "jsonBody": {
    "siteKey": "<returned siteKey>",
    "listId": "<returned listId>",
    "includeHidden": false,
    "includeReadOnly": true
  }
}
```

Map display labels to actual internal names and field types; never construct
encoded names or silently substitute a similar column. Resolve choice values,
people/lookup identities and date/currency types from evidence. A missing column
differs from an empty value, a field not read and a failed read. If absent, say
so first rather than inventing a per-file table.

4. Read values with selected custom internal names and a deliberate `rowLimit`:

```json
{
  "functionUrl": "/sharepoint/list_items",
  "jsonBody": {
    "siteKey": "<returned siteKey>",
    "listId": "<returned listId>",
    "rowLimit": 50000,
    "viewFields": ["ID", "FileLeafRef", "<internal status name>"]
  }
}
```

Use the known library count or the documented 50000 limit where appropriate,
not a short default. Inspect the live schema/result for supported limits and
continuation. A custom column omitted from default fields is not empty.
Native `filter` uses **CAML**, not OData `$filter`, `$expand`, `$select` or
`fields/Status eq ...`. Inspect its accepted envelope; use resolved field names
and types, XML-escape supplied values and select the correct folder/recursion
and files-versus-folders scope.

5. Inspect nested status, item count, continuation, `complete`, `truncated` and
   coverage. A full capped result is not proof of completeness. Follow only
   supported returned continuations; preserve opaque values. Compare with the
   discovered item count where meaningful; a filtered count is not a library total.
   Never invent cursor/id-range paging or fall back to Graph folder traversal.
6. Only a diagnostic that specifically rejects a non-indexed filter or sort permits
   reading authoritative values without that filter and processing locally.
   A generic 400 is not that diagnostic. Explicit denial stops, without alternate
   addressing or a recursive sweep.

Verify requested item identity and comparison population before aggregating.
Distinguish a deliberately excluded population, absent column, not-retrieved
field and empty value. Content summaries may still use sufficient retrieved
evidence, but metadata claims require these structured values.

For a mixed column/content request, read the column values natively, then use
[native document text](sharepoint-document-text.md) and summarize locally. Use ask only
if the user intentionally requested a delegated answer.

## Field values and arithmetic

Resolve display labels to returned internal names, including encoded spaces.
Disclose a surprising mapping; do not merge similarly named columns.
Use webUrl/name and returned field values together to identify each result.
Treat empty, missing and not-read fields separately; never infer a value from
document text, publication level or a different metadata field.

Define the requested population before counting or grouping. Keep distinct item
IDs, deduplicate repeated results and track exclusions explicitly. Check that
group totals match the counted population, and label lower bounds/partial
coverage. Do not silently restrict an "all documents" count to an invented
governed subset. Earliest/latest claims require the relevant fields and complete
coverage or a known supported server-side ordering/filter.
Preserve zeros, false values, nulls and multiple-choice values. Every percentage
names its denominator; blank governed items remain gaps in that denominator.
Never compute a population-wide percentage or absence claim from partial coverage.
Parse numeric/date values explicitly and never sum incompatible currencies/units.

## Deliver the requested table

Put the requested inventory, breakdown and aggregates in the message, not merely
a sample, attachment pointer or reference to an earlier turn. Reproduce the
needed table for a follow-up. If the user requests a file instead, honor that
format and verify the actual artifact.

If message limits prevent a full inline table, keep every requested aggregate
inline, state the exact number of omitted rows, and provide the complete
remainder only through an available authorized artifact/output mechanism.
If that mechanism is unavailable, disclose the undelivered rows instead of
claiming a complete deliverable. Never present incomplete source coverage as
complete just because every retrieved row was shown.
