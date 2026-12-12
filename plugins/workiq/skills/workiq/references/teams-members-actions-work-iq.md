# Teams membership and tag changes

## Required before use

- [teams-write-contract-work-iq](teams-write-contract-work-iq.md)

## Paths

Resolve the team with `/me/joinedTeams?$select=id,displayName`, never `$top`,
even batched (400). Then resolve the channel.
Role changes/removals use the roster's membership `id`
(no `/users` lookup); adds need a directory ID.
Member reads omit `$top` and `email`/`userId` in `$select`. For tag adds, get
`userId` from `/teams/{teamId}/members` (no query string).
Check the tag's members for that `userId` before adding; reuse an already-read
roster and report existing membership instead of adding again.
Read tags without queries. After confirmation:

| Operation | Tool | Path and body |
| --- | --- | --- |
| Add people to a team | `do_action` | `/teams/{teamId}/members/add`, `{"values":[member bodies]}` |
| Add a channel member or owner | `create_entity` | `/teams/{teamId}/channels/{channelId}/members`, member body |
| Add a person to a group chat | `create_entity` | `/chats/{chatId}/members`, member body with `"roles":["owner"]`; find the chat by topic first. A 201 (even with no body) confirms the add; do not read the roster back |
| Change a team or channel member's role | `update_entity` | `/teams/{teamId}/members/{membershipId}` or `/teams/{teamId}/channels/{channelId}/members/{membershipId}` with `{"@odata.type":"#microsoft.graph.aadUserConversationMember","roles":["owner"]}` (`[]` for a regular member) |
| Remove a team member | `delete_entity` | `/teams/{teamId}/members/{membershipId}` |
| Create a tag | `create_entity` | `/teams/{teamId}/tags`, `{"displayName":"{tagName}","members":[{"userId":"{directoryUserId}"}]}` |
| Rename a tag | `update_entity` | `/teams/{teamId}/tags/{tagId}`, `{"displayName":"{tagName}"}` |
| Add a person to a tag | `create_entity` | `/teams/{teamId}/tags/{tagId}/members`, `{"userId":"{directoryUserId}"}` |
| Remove a person from a tag | `delete_entity` | `/teams/{teamId}/tags/{tagId}/members/{tagMemberId}` |
| Delete a tag | `delete_entity` | `/teams/{teamId}/tags/{tagId}` |

Tag-member payloads use directory user IDs only; omit `displayName`, `roles`,
`user@odata.bind` from them.

Match the full tag `displayName`.

After success, read back (no query string):
`/teams/{teamId}/tags/{tagId}/members` after a tag-member add or removal,
`/teams/{teamId}/tags/{tagId}` after a rename, or `/teams/{teamId}/tags` after deletion.
Report the change and remaining members/tags.
