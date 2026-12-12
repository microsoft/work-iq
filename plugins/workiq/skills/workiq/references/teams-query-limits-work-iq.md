# Teams query limits and read discipline

## Required before use

- [teams-targets-work-iq](teams-targets-work-iq.md)

## Query limits

These resource-specific rules override generic query guidance.

| Path | Supported approach | Do not send |
| --- | --- | --- |
| `/me/joinedTeams` | `$select` only (`$select=id,displayName`, plus fields such as `description` when needed); never `$top`, even when batched | `$top` |
| `/teams/{teamId}/channels` | `$select=id,displayName`; exact `displayName eq` filter (add `membershipType` when needed) | `$top` |
| `/teams/{teamId}/incomingChannels` | The base collection | `$select` |
| `/teams/{teamId}/members`, `/teams/{teamId}/channels/{channelId}/members` | Base `conversationMember` fields; for owners only, `$filter=roles/any(r:r eq 'owner')` | `$top`; `email`, `userId` or `tenantId` in `$select` |
| `/chats/{chatId}/members` | The unfiltered collection | Any query string |
| `/teams/{teamId}/tags`, `/teams/{teamId}/tags/{tagId}/members` | The base collection | Any query string |
| `/me/chats` | `$expand=members`; topic/type/member-name filters in [targets](teams-targets-work-iq.md); `$top` up to 50 | `$search` (find chats by topic with `$filter`); `$orderby=lastUpdatedDateTime`; `$skip`; nested projection; member filters on `userId`/`email` |
| `/chats/{chatId}/messages` | `$top` up to 50; descending `createdDateTime` or `lastModifiedDateTime`; date filters below; for the latest N messages, read a full page and select locally | `createdDateTime gt`; ascending order; `$search`; `$top` equal to the requested count |
| `/teams/{teamId}/channels/{channelId}/messages` | `$top` up to 50; `$expand=replies`; filter locally | `$filter`; `$orderby`; `$search`; invented cursors; `replyToId` in `$select`; nested reply projection |
| `/me/calendarView` for Teams meetings | Select `isOnlineMeeting` and filter locally | `$filter=isOnlineMeeting eq true` |
| Any message read that needs `attachments`, `reactions`, `mentions` or `importance` | Omit `$select` entirely | Those fields in `$select` |
| `/chats/{chatId}/pinnedMessages` | `$expand=message` only (pinned lists are small; read them whole) | `$top`; `$select`, including nested `$select` in the expansion |
| `/chats/{chatId}/tabs`, `/teams/{teamId}/channels/{channelId}/tabs` | `$expand=teamsApp` | `$top` |
| `/chats/{chatId}/installedApps`, `/teams/{teamId}/installedApps` | `$expand=teamsAppDefinition` | `$top` |
| `/users/{id}/teamwork/installedApps` | `$expand=teamsApp` | `$expand=teamsAppDefinition`; `$top` |
| `/users/{id}/teamwork/associatedTeams` | The base collection | Any query string |
| `/teamwork` | The bare resource | Any query string |
| `/me/presence`, `/users/{id-or-UPN}/presence` | The bare presence resource | Any query string |
| `/me/settings/workHoursAndLocations/recurrences` | The collection (`daysOfWeek` is inside `recurrence.pattern`) | `$select` |
| `getAllTranscripts(...)` | No projection; select the transcript locally | `$select` |

Chat date filters require descending `$orderby` on the same property:
`lastModifiedDateTime` supports `gt` and `lt`; `createdDateTime` supports `lt` only.
For example:

```text
/chats/{chatId}/messages?$filter=lastModifiedDateTime%20gt%20{encodedTimestamp}&$orderby=lastModifiedDateTime%20desc&$top=50
```

Page sizes may be smaller than `$top`; preserve returned next-link queries.
Rejected options never authorize probing or source changes.

For latest N, use `$orderby=createdDateTime%20desc&$top=50`; keep `messageType`
`message` and apply any sender filter. Page until N matches or exhaustion;
disclose partial coverage if capped.

## Read discipline

- Keep resolved IDs; no same-name container substitution.
- Reuse requested fields already returned; no per-item enrichment.
- Before batching, read [batch mechanics](fetch-work-iq.md#batches-paging-and-host-caps).
  Retain successful entries even when one URL fails; do not re-fetch them.
- Request rich fields only for selected items.
- Follow pages for requested completeness/identity/order; otherwise disclose
  partial coverage. Never rewrite rejected cursors.
