# Requested SharePoint originals without the Files CLI

## Required before use

- [SharePoint native operations](sharepoint-work-iq.md)
- [Binary handling](fetch-blob-work-iq.md)

## Resolve and download

Use only for an explicit original-file request when the Files CLI is unavailable,
never after declined installation or an access/policy denial. Named site-page
files use [their exact list-item route](sharepoint-page-work-iq.md) instead.
Use `fetch` for each lookup below.

For each `$filter` lookup, escape every apostrophe in the site, folder or file
name by doubling it for the OData string literal, then URL-encode the escaped
value once. For example, `O'Brien #1` becomes `O''Brien #1`, then
`O%27%27Brien%20%231`. Keep the original name for exact result matching.
For `search=`, URL-encode the original site name once without OData escaping.

1. For a supplied URL, reuse its exact site ID or use supported direct
   [site lookup](sharepoint-sites-work-iq.md). Otherwise `fetch`
   `/sites?search=<url-encoded site name>`; require `displayName` equals the
   requested name exactly. If more than one site matches exactly, do not guess:
   disambiguate by URL/ID. Then `fetch` `/sites/{siteId}/drives`.
   Only if no site's `displayName` matches exactly in a name-based lookup, `fetch`
   `/groups?$filter=displayName%20eq%20'{odataEscapedAndUrlEncodedSiteName}'`;
   require one exact match (otherwise disambiguate by returned `id`), then
   `fetch` `/groups/{groupId}/drive`; never settle for a partial-name match.
2. For an explicitly named library, use only the drive whose returned `name`
   matches it exactly. For a link, match the library path to returned `webUrl`,
   not an assumed display name; name and URL must agree. A group drive qualifies
   only when its returned `name`/`webUrl` proves it is that library.
   With no library supplied, check "Documents", then each other drive of the resolved site;
   ask if several contain the file. Missing from the requested library means
   report the gap; never switch to another library or a group's default drive.
3. `fetch` `/drives/{driveId}/root` for the root item id.
   For a folder-qualified name/URL, resolve each supplied folder segment before
   looking up the filename using `/drives/{driveId}/items/{folderId}/children`.
   Match exact `name`, `folder` facet and returned `webUrl`; follow `@odata.nextLink`
   or disclose partial coverage. Select the filename only in that folder;
   never accept a same-name root file or search outside that folder.
   For an unqualified filename, `fetch`
   `/drives/{driveId}/items/root/children?$filter=name%20eq%20'{odataEscapedAndUrlEncodedFileName}'`
   with its extension. `root` is the supported root-item alias;
   `/drives/{driveId}/root/children` is unsupported. If the alias is rejected,
   use the returned root ID. If the filter is empty, page root children and
   child folders through the same children recipe; disambiguate exact matches.
   Before bytes, require `file`, exact name/supplied URL and matching
   `parentReference.id`/`parentReference.driveId` for the resolved folder/drive.
4. Call `fetch_blob` `/drives/{driveId}/items/{itemId}/content`.
5. Deliver the content, not just a success claim, in the user's requested mode.
   For saved originals, materialize complete `base64Content` under
   [binary handling](fetch-blob-work-iq.md#safely-materialize-bytes), verify the
   written file and report path/name/size. Disclose incomplete or unsavable bytes;
   saved tool output or base64 is not a saved original.
   Return inline base64 only when explicitly requested.

Do not use keyword search (`search(q=...)`, `/sharepoint/find_items`,
`/search/query`) for an exact filename. Never use `/me/drive` for SharePoint files.
Inspect inner/per-result failures even under outer success. On 401/403 or policy
denial stop: no Graph, retrieve, ask, alternate endpoint or download workaround.
Report missing/ambiguous/unsupported/truncated/throttled results and honor retry bounds.
