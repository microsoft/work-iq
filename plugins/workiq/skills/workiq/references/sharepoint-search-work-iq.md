# Structured SharePoint document search

## Required before use

- [SharePoint native operations](sharepoint-work-iq.md)

## Native discovery and content

For SharePoint file discovery use `discover_sharepoint_lists` then `find_items`.
For known-file passage questions use `semantic_search`; for summaries/comparisons
read [native document text](sharepoint-document-text.md). Do not use generic
retrieve or broad Microsoft Search as a substitute.

## Explicit Microsoft Search contract

Only an explicit request for Microsoft Search/Graph search uses this inherited
read-only `/search/query` action via do_action; source, filters and output must
be resolved. It is not a native-failure fallback:

```json
{
  "actionUrl": "/search/query",
  "jsonBody": {
    "requests": [{
      "entityTypes": ["driveItem"],
      "query": {"queryString": "{supportedRequestedSearch}"},
      "from": 0,
      "size": 25,
      "fields": ["id","name","webUrl","parentReference","sharepointIds","file","folder","listItem","lastModifiedDateTime"]
    }]
  }
}
```

Derive queryString from the user's scope using supported search syntax.
For a site's recent documents, combine its exact path, IsDocument=true and
lastModifiedTime>=YYYY-MM-DD only when supported. The size maximum is 500.
This inherited shape is not new live validation or permission for broader sites.

## Identity and completeness

Inspect each nested response for errors. Select actual file driveItems, not
folders. Prefer the requested SharePoint site scope; exclude home pages,
SitePages and .aspx files unless the user explicitly requests a page.
Use [the page route](sharepoint-page-work-iq.md) for an exact site-page download.

Deduplicate by returned driveItem identity or actual webUrl. Report raw-hit and
unique-document counts separately. A capped result is not a complete inventory:
follow a known supported continuation contract or disclose partial coverage.
Do not guess search-page offsets, infer missing fields, or claim no matches
from failed or capped output.

## Raw content

Search never authorizes original-file access. Use native passages/structured
text for content. Only an explicit original-file request permits native
`getDownloadFileDetails` and a verified transfer under the native/binary rules,
or the drive-item `fetch_blob` route in [SharePoint](sharepoint-work-iq.md)
when the Files CLI is unavailable.

Explicit denial stops without another endpoint, agent or strategy. Read
[recovery](troubleshooting.md) before a permitted correction/retry.
