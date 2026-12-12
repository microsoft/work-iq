# SharePoint sites and libraries

## Required before use

- [SharePoint native operations](sharepoint-work-iq.md)

## Find or fetch a site

Reuse an exact site already resolved for this task. For a known site ID or an
explicit site URL, use the supported direct `fetch` route; use the actual
server-relative site path from the URL, not a path guessed from a display name.
For a site name, prefer `fetch` with
`/sites?search=<encoded site name>&$select=id,displayName,webUrl` when supported.
Match the returned display name, keep the exact returned ID and URL, and stop
if the requested site fields are already present. If multiple results match,
disambiguate with returned identity or ask the user to choose.

If direct lookup is unavailable or inconclusive, use `find_site` only with
existing authorized site context and any key the provider requires. Do not fetch
the tenant root just to bootstrap a key or repeat discovery that adds no
evidence. If supported lookup cannot identify the site, ask for its URL.
Explicit denial stops lookup; do not try another route to bypass it.

## Continue from the resolved site

Reuse its ID for a supported entity read. For native library operations, obtain
`siteKey` from the resolved URL only if the next operation requires it. Use
`discover_sharepoint_lists` to identify a requested native library, then
`list_items` with its actual folder and recursion options.
Unknown files use `find_items`; content questions use
[native document text](sharepoint-document-text.md). Columns and aggregates use
[library metadata](sharepoint-library-metadata.md).

## Entity routes for site and group metadata

For a request to find an accessible site without a supplied name:

```json
{"entityUrls":["/sites?search=*&$select=id,displayName,name,webUrl&$top=1"]}
```

Use search=, not $search=. First accessible is not first in the tenant; empty
output does not prove no sites exist. Resolve a supplied Graph site using
`/sites/{host}:/sites/{siteName}` and retain its returned composite id.

For a known group-backed site, escape apostrophes by doubling, then URL-encode
the exact group name once. Do not assume every site has a group:

```json
{"entityUrls":["/groups?$filter=displayName%20eq%20'{odataEscapedAndUrlEncodedSiteName}'&$select=id,displayName&$top=1"]}
```

A bounded page does not prove a unique name. Disambiguate using authoritative
identity; never strip words or choose a similar result. Fetch
`/groups/{groupId}/drive?$select=id,webUrl,sharePointIds` for site metadata.
Return actual displayName and sharePointIds.siteUrl; never reconstruct a missing URL.
For the Documents root, use:

```json
{"entityUrls":["/groups/{groupId}/drive?$expand=root"]}
```

Do not append $select or nested-expand variants. Copy drive id/root.id, then list:

```json
{"entityUrls":["/drives/{driveId}/items/{rootId}/children?$select=id,name,webUrl,file,folder,parentReference&$top=5"]}
```

Keep actual names/webUrl and follow supported continuation or label partial
coverage. Names never replace ids. Explicit denial stops without another
addressing mode/tool/strategy; read [recovery](troubleshooting.md) before retry.
