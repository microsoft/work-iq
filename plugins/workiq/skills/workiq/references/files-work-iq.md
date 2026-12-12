# Files route index

Read the route and `Required before use` links; others are conditional.
<a id="sharepoint-library-columns"></a>
Library columns use metadata, not semantic evidence alone.
SharePoint URLs/tasks use native routes first. Delegation, Office/Pages and WorkIQ
objects and discover artifacts keep their routes. Graph requires a documented
recipe: explicit Graph contracts, a concrete scoped read after empty native
discovery and one query repair (never path inventories), or explicit-original downloads when the Files CLI cannot run. Denials never
authorize fallback.

## Routes

| Route | Intent | Read |
| --- | --- | --- |
| pages | Create/edit Copilot or Loop Pages | [Pages](pages-work-iq.md) |
| office-artifacts | Create/edit Word, Excel, PowerPoint content | [Office artifacts](office-artifacts-work-iq.md) |
| sharepoint-native | SharePoint discovery/browsing/changes | [guide](sharepoint-work-iq.md) |
| sharepoint-content | SharePoint passages/text/pages/images | [guide](sharepoint-document-text.md) |
| files-read | Exact named files, metadata or folders | [Read](files-read-work-iq.md) |
| files-actions | Rename/move/copy/delete/folder/upload session | [Actions](files-actions-work-iq.md) |
| files-download | Graph bytes | [Download](files-download-work-iq.md) |
| files-cli | WorkIQ file-transfer readiness; workiq://file/{id}, /api/beta/files/{id}, /api/files/{id} | [Files CLI](workiq-files-cli.md) |
| discovered-artifacts | Download a discover `url` or `data.url` artifact | [guide](discovered-artifacts.md) |
| files-content | Other content/verify requested output | [Content](files-content-work-iq.md) |
| sharepoint-metadata | Library columns/aggregates | [Metadata](sharepoint-library-metadata.md) |
| sharepoint-sites | Sites/libraries/folders | [Sites](sharepoint-sites-work-iq.md) |
| sharepoint-search | File discovery/explicit Microsoft Search | [Search](sharepoint-search-work-iq.md) |
| sharepoint-page | Explicit site-page download | [Page](sharepoint-page-work-iq.md) |
