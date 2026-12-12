# Teams members and tags

## Required before use

- [teams-query-limits-work-iq](teams-query-limits-work-iq.md)

## Paths

| Operation | Tool | Path |
| --- | --- | --- |
| List team or channel members/owners | `fetch` | `/teams/{teamId}/members`, `/teams/{teamId}/channels/{channelId}/members` |
| List team tags | `fetch` | `/teams/{teamId}/tags` |
| Read one tag | `fetch` | `/teams/{teamId}/tags/{tagId}` (only when the list lacks the requested fields) |
| List a tag's members | `fetch` | `/teams/{teamId}/tags/{tagId}/members` |

For a read-only list, resolve the team/channel, then answer from the returned
`displayName` and identity data. Do not add `$top` or select `email`/`userId`.
For tags, read `/teams/{teamId}/tags` with no query string, match the exact full
`displayName` (similar names are different tags), and report each tag's `id`,
`displayName` and `memberCount` from that list.

## Members and mentions

- To change a member's role or remove a member, use the membership `id` from the
  scoped roster you already read; do not look the person up in `/users`.
- To add a team, channel or chat member, resolve their directory user ID through
  the [exact directory-person contract](people-work-iq.md#exact-directory-person-lookup).
- For a tag member or `@mention`, match the person in the scoped roster and use
  their directory `userId`, or resolve it through the exact directory-person
  contract. If identity cannot be resolved, stop; plain-text addressing is an
  alternative only for mentions.
- Membership changes and tag changes use the
  [members actions route](teams-members-actions-work-iq.md).
