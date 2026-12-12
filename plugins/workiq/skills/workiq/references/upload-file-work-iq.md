# Script-based SharePoint and OneDrive uploads

Only when Files CLI cannot run, never after denial/transfer failure.
The [uploader](../scripts/upload-file.ps1) accepts approved
`/sharepoint/getUploadFileDetails` WorkIQ tickets, not native Graph sessions.
[upload_blob](upload-blob-work-iq.md) stays unreleased.
Requires PowerShell 7.2+ and trusted signing. Preparation is not an upload.

## Required before use

- [CLI-first selection and signed-script prerequisites](workiq-files-cli.md)
- [File identity](files-identity-work-iq.md)
- [Mutation safeguards](mutation-work-iq.md)

## Resolve, confirm, and prepare

Locate this installed skill's bundled `scripts` directory and
`workiq-file-common.ps1`; verify signed-script prerequisites.
Missing prerequisites stop preparation. Never assume a checkout, download arbitrary
scripts or prepare without an approved executable transfer step.

1. Resolve destination drive/library/folder, local regular file, positive byte
   count, safe basename and MIME type per identity guidance.
   No bytes in conversation; zero-byte uploads are unsupported.
2. Before preparation/bytes, confirm source, destination, filename and conflict
   behavior. Default: **replace**. Supply approved `conflictBehavior`;
   prefer `fail`; authorize `replace`/`rename`.
3. Discover the connected `/sharepoint/getUploadFileDetails` operation and exact
   request schema. Invoke its advertised action through `do_action`, or its
   advertised function through `call_function` only with catalog/schema-supported
   structured parameters. Do not guess its projection or send bodies to Graph
   GET functions. Supply schema-supported fields for the confirmed drive,
   folder, name, actual byte count, MIME type and conflict behavior; never bytes.
4. Inspect `_meta["com.microsoft.workiq/clientAction"]` in the successful body:
   require `contractVersion: "1.0"`,
   `kind: "file-transfer"`, `direction: "upload"`, `transferMode: "upload-session"`,
   `requiresFollowUp: true`, `nextActor: "client"`, and matching WorkIQ `fileId`,
   `contentUrl`/`statusUrl`. The script validates positive size/chunk constraints,
   range support and sequential mode. Require `constraints.expectedSize`,
   `file.size` and the locked local file length to agree.
5. Save the **exact JSON provider response body**, not a wrapper/encoded string,
   through supported private result-saving. Inspect saved truncated results.
   Never execute metadata or echo/publish/commit tickets or this file.
   Retain only for reconciliation; remove after completion/resolved failure.

Missing WorkIQ `contentUrl`/`statusUrl` means incompatible provider/host
configuration: stop. Never invent tickets, enable flights, follow native
`uploadUrl` or substitute Graph/SharePoint credentials.

## Upload with the bundled script

Use the **same tenant, user, OAuth application, and WorkIQ environment** as
preparation, sharing the downloader's public-client authentication/cache.
Never extract other tools' tokens or interchange applications' tokens.

MCP and script tokens need `api://workiq.svc.cloud.microsoft/WorkIQ.Act`,
including supplied tokens. Read, `.default` and legacy Ask do not replace Act.
Missing consent requires normal authorized consent, never alternate credentials.

`$skillRoot`: trusted installed skill; `$transferPath`: private response JSON;
`$inPath`: approved source.

```powershell
& "$skillRoot\scripts\upload-file.ps1" `
    -TransferFile $transferPath `
    -InFile $inPath
```

The script accepts only the public WorkIQ origin. Relative URLs use that
origin; absolute URLs must match it. Content/status URLs must identify the same
opaque ticket and API version: `/api/beta/files/...` or returned `/api/v1/files/...`,
without rewriting.

Pass `-TargetPartition $targetPartition` only when preparation explicitly used
that routing header; MCP headers are not inherited. It applies to status and
every PUT. Omit for normal routing; never change partitions after denial.

Adjacent `.cmd`/`.sh` wrappers forward these parameters.
Authentication: `-AccessToken`, `WORKIQ_ACCESS_TOKEN`, secure refresh cache,
then PKCE/device code. Never put tokens in history. `-DeviceCode` selects headless
login; `-NonInteractive` forbids prompts; never combine. Rejected refresh/exchange
stops, without alternate sign-in. Use only `-Logout` to clear the shared cache.

## Completion, uncertainty, and denial

Before authentication, open the source read-only, excluding writes; check size.
Initial **GET `statusUrl`**, never GET `contentUrl`, must confirm zero progress in
`prepared`/`active` without a recovery reason. Never resume prior invocations or
partial/completed tickets.

PUTs use WorkIQ `contentUrl`, `Content-Length` and
`Content-Range: bytes start-end/total`. Non-final chunks honor prepared size,
alignment and exclusive maxima (also below 60 MiB); only the last may be shorter.
No redirects, content encoding or credentials forwarded to native storage.

Intermediate HTTP 202 must confirm `state: "active"` and the exact next range.
Final HTTP 200 must confirm `state: "completed"`, exact bytes and empty
`nextExpectedRanges`. Only then emit completed `path`/`bytesUploaded` JSON:
a service receipt, not independent remote checksum/identity.

No PUT is retried. Transport/timeout/HTTP/progress/final-response failure means
incomplete/unknown, even if storage received bytes. `202`, EOF, 404 or matching
remote size is not completion. Inspect only the original WorkIQ **status URL**
with supported same-caller authentication, or report unresolved.
Never rerun the script, prepare a replacement ticket, use native upload URLs or
resend uncertain bytes. Resume needs separate range/source reconciliation, not implemented here.

On authentication/consent/access/policy denial, stop under
[central recovery](troubleshooting.md), without identity/endpoint/tool bypass.
Ticket 404 can mean expiry, wrong caller/direction, missing ticket or disabled
transfer; it proves no cause and permits no replay.
