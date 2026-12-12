# Work IQ Files CLI

Use the CLI for WorkIQ file objects at `/api/beta/files/{id}` or `/api/files/{id}` or `workiq://file/{id}`. When you see this in the response, use its `fileId` as `--file-id` and follow its `direction` and `expiresAt`.

The transfer contract is `GET contentUrl` for download, `PUT contentUrl` for upload, and `GET statusUrl` for progress. These URLs require WorkIQ authentication; they are not anonymous presigned links. Use the CLI below to handle authentication and transfer.

When response conversion is disabled, the provider's original response is preserved. Existing drive `/content` and mail `/attachments/{id}/$value` downloads stay on [fetch_blob](fetch-blob-work-iq.md), without CLI setup or EULA acceptance. The readiness check below is only for WorkIQ file-transfer upload/download provider paths, including SharePoint, not native Graph downloads. Route by object, not the `/content` suffix. Use entity tools for structured metadata queries; do not convert Graph IDs into WorkIQ file IDs.

## Install

Requires Node.js 20+. First check `workiq-files --help` for WorkIQ upload/download
provider paths (including SharePoint), even before a WorkIQ file reference is returned.
If the CLI is missing, first ask for explicit user approval to install global software.
A transfer request is not installation approval. On approval, try the install
below if Node/npm are available; then verify `workiq-files --help` succeeds.
If installation is declined, stop and report; do not invoke transfer paths or
use another transfer method. Do not reinstall a working CLI.
Only if the CLI still cannot run after these steps (no Node/npm, or an approved
installation fails/is blocked for tooling reasons), read the
[download](download-file-work-iq.md) or [upload](upload-file-work-iq.md) backup.
Before switching, tell the user about its separate sign-in and OS refresh-token cache.
A launched command's nonzero exit is not proof of unavailability.
Never use the fallback after an installation refusal, EULA/consent refusal,
authentication/access/service-policy denial, script trust/execution-policy block,
transfer failure or uncertain upload. Stop and report those failures instead.
Once selected, follow that backup guide instead of the CLI commands below.
Readiness does not authorize EULA acceptance, sign-in or a transfer.
Metadata-only queries, drive `/content` and mail-attachment downloads need no CLI setup.
Before preparing provider paths, establish either a working CLI or an available,
trusted PowerShell fallback; preparation is not a completed transfer.

```powershell
npm install --global @microsoft/workiq-files
workiq-files --help
```

## PowerShell backup prerequisites

The fallback requires PowerShell 7.2+ and the bundled `scripts` directory beside
this skill's `SKILL.md`, including `workiq-file-common.ps1`. Resolve that installed
skill location; never assume CWD or a repository-root `scripts` directory.
Use only Authenticode-signed scripts. Unsigned scripts are not a
production-ready fallback.

On Windows, verify all three files with `Get-AuthenticodeSignature`: each must
have `Status` `Valid`, a timestamp, and a Microsoft Corporation signer. On other
hosts, establish trusted signed-release provenance and honor host trust policy.
If the signed bundle or its trust cannot be verified, stop and report the
prerequisite. Never change execution policy, strip signatures or bypass trust.
Check these prerequisites before preparing any upload/download provider path.
Fallback does not accept a CLI EULA, grant consent, or authorize sign-in or bytes.
Do not use it to bypass the CLI's terms or any explicit refusal.

## Routes

| Route | Intent | Read |
| --- | --- | --- |
| file-download-fallback | CLI unavailable; approved WorkIQ download | [Download](download-file-work-iq.md) |
| file-upload-fallback | CLI unavailable; approved WorkIQ upload | [Upload](upload-file-work-iq.md) |

## Review and accept the EULA

Show the terms:

```powershell
$eula = workiq-files eula show | ConvertFrom-Json
$eula.terms
```

Obtain **explicit user permission** before running the following separate command. It accepts immediately without a confirmation prompt. Installation or a transfer request is not consent; never automate acceptance, including after an error.

```powershell
workiq-files accept-eula
```

Authentication, status, and transfers require an accepted EULA. Do not repeat acceptance when the current terms are already accepted.

## Sign in and transfer

```powershell
workiq-files auth login
```

Use the intended account. Confirm the exact remote target and local path before uploading or overwriting files. Replace the placeholder with the returned WorkIQ file ID:

```powershell
workiq-files status --file-id "<workiq-file-id>"
workiq-files download --file-id "<workiq-file-id>" --out ".\downloads\report.pdf"
workiq-files upload --file-id "<workiq-file-id>" --in ".\report.pdf"
```

Alternatively, replace `--file-id ID` with `--reference ".\workiq-reference.json"` for a protected file containing the canonical WorkIQ reference. Paths are relative to CWD; see `workiq-files --help` for other options.

After a confirmed upload, resolve the provider drive/item IDs from the returned
result or [file metadata](files-read-work-iq.md). Do not reuse an upload reference for download
or confuse its WorkIQ file ID with a provider item ID. With the resolved identity,
request a new download reference through a discovered supported path, then use its
download direction and WorkIQ file ID. Verify the downloaded bytes against the original
when validating a round trip.

## Safety

Never expose tokens, signed URLs, reference secrets, or account-cache contents. Stop on authentication, consent, access, or policy denial; do not switch tools, accounts, or endpoints to bypass it. Verify the downloaded file exists and report uploads complete only from confirmed results; session creation is not a completed transfer. Do not blindly replay an ambiguous upload or execute downloaded content.
