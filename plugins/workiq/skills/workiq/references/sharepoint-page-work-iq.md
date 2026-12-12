# Exact SharePoint site-page download

## Required before use

- [SharePoint native operations](sharepoint-work-iq.md)
- [Binary handling](fetch-blob-work-iq.md)

## Resolve and download

Use only when the user explicitly asks to download a named site-page file.
Do not select .aspx pages for ordinary document search or summaries.

Resolve the site with `get_site_key`, the actual page library with
`discover_sharepoint_lists`, and the exact filename with `find_items`.
Disambiguate and check coverage before claiming a match or absence.
Before `getDownloadFileDetails`, read [Files CLI](workiq-files-cli.md) and
complete its readiness check; declined installation stops before the provider call.
Inspect the transfer schema and use the exact returned site/library/drive
and file identities its schema requires. Preserve opaque values; a list-item
id is not a drive-item id.

Follow the actual transfer instructions. Preparation, a URL or WorkIQ transfer
object is not downloaded bytes; WorkIQ transfer objects use their Files CLI
route with its separate authentication/EULA rules. Do not guess root children,
switch to Microsoft Search or silently substitute Graph downloads.

If the Files CLI is unavailable, use this exact Graph lookup instead, never
after declined installation or an access/policy denial; do not call
`getDownloadFileDetails`. Resolve the Graph site ID through
[site identity](sharepoint-sites-work-iq.md), not by treating `siteKey` as an ID.
Use `fetch` for each lookup:

1. Resolve the named page library:
   `/sites/{siteId}/lists?$filter=displayName%20eq%20'{odataEscapedAndUrlEncodedLibraryName}'&$select=id,displayName,webUrl,list&$top=10`.
   Escape apostrophes by doubling, then URL-encode once; require an exact
   `displayName`/`webUrl` match and complete coverage or disambiguation.
2. Read `/sites/{siteId}/lists/{listId}/items?$select=id,webUrl&$expand=fields($select=FileLeafRef,Title)&$top=50`.
   Match exact `FileLeafRef` and the page URL's library/folder; follow supported
   paging and resolve ambiguity before selecting the returned list-item ID.
3. Fetch `/sites/{siteId}/lists/{listId}/items/{itemId}/driveItem?$select=id,name,webUrl,parentReference,file,size`.
   Check its exact filename, URL and `file` facet. Copy
   `parentReference.driveId` and `driveItem.id` verbatim into `fetch_blob`
   `/drives/{driveId}/items/{driveItemId}/content`, not the list-item ID.

Report verified bytes/local path, not proof that a pointer-backed page body was
read. Explicit denial stops; use recovery only for supported corrections.
