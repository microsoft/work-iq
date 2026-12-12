# File content

## Required before use

- [files-identity-work-iq](files-identity-work-iq.md)
- [fetch-blob-work-iq](fetch-blob-work-iq.md)

## Download content

SharePoint originals require an explicit byte/original request and
[native transfer preparation](sharepoint-work-iq.md) first, or its drive-item
`fetch_blob` route when the Files CLI is unavailable; SharePoint content
questions use [native document text](sharepoint-document-text.md), never downloads.
The Graph recipe below remains for other sources or an explicit Graph contract.

Resolve an exact file under the [identity contract](files-identity-work-iq.md), then use
[fetch_blob](fetch-blob-work-iq.md) on its content path. A metadata read or
returned download URL is not downloaded bytes. Preserve supported OneDrive,
explicit Graph downloads and file-attachment selection via [Mail](mail-work-iq.md).
Before interpreting content, read [readers](files-content-work-iq.md).
