# Teams typed targets

Exact messages/listings/mutations use entity tools; `ask` is explicit delegation.
A lookup never authorizes posting or creation. Confirm target, recipients,
content and effect before mutation; an exact, explicit instruction is that
approval once its target resolves uniquely (do not ask again). Documented Teams paths/bodies are known
contracts: call them directly, without `search_paths` or `get_schema` first.
Never `get_schema` a path with concrete IDs. After a 200/201/204 write, report
it without a read-back unless the route requires one.

## Chats, channels and typed identities

Chats are flat; channels have threaded `/messages/{messageId}/replies`. Never
swap chat and channel IDs or invent chat `/replies`; quoted chat replies use
[replyWithQuote](teams-message-actions-work-iq.md).

Directory, membership, container and tenant IDs differ. Never use a semantic
citation as mutation identity, infer tenants from domains or decode member IDs.
Missing identity blocks the action.

## Finding exact targets

Message by content in an unnamed chat/channel: use
[teams-message-target](teams-message-target-work-iq.md); named ones use below.

Filtered `/me/chats` lookups can return `@odata.nextLink` even when complete:
stop when `@odata.count` equals the matches returned; otherwise follow it
verbatim (never re-encode it).

### Channel

1. Fetch exactly `/me/joinedTeams?$select=id,displayName`, never with `$top`,
   even in a batched `fetch`; match the exact team.
2. Fetch `/teams/{teamId}/channels?$filter=displayName%20eq%20%27{odataEscapedAndUrlEncodedChannelName}%27&$select=id,displayName`
   and confirm the exact channel.

Unknown team: batch that channel filter per joined team and disambiguate
team/channel pairs; missing pages mean partial coverage. Never select a similar
name.

### Person: authorized 1:1 create-or-return

Create-or-return reuses or creates the pair's oneOnOne chat; approval must cover
creation. Never use it to read/find messages, change read state or hide a chat,
or silently add creation to an edit/reaction.
For full-name requests, fetch candidate chats directly without directory preflight:

```text
/me/chats?$filter=chatType%20eq%20%27oneOnOne%27%20and%20members/any(o:o/displayName%20eq%20%27{odataEscapedAndUrlEncodedFullName}%27)&$expand=members&$top=50
```

Confirm the counterpart from expanded members' `displayName` and `userId`;
disambiguate duplicate names before selecting a chat. For an email/UPN request,
use the exact directory-person contract below and match the returned `userId`.
Never construct chat IDs from user IDs. Follow needed `@odata.nextLink`.
If all pages are read without a match, report no existing 1:1 chat; if a page
fails or the limit is hit first, report the error or limit and the pages searched
as partial. Never create a chat.

`members/any` filters work only on `displayName`; never filter members on
`userId` or `email`. Member reads never select `userId`, `email` or `tenantId`
and never add `$top`.

For authorized send/create only:

1. Batch `/me?$select=id` with the counterpart per the
   [exact directory-person contract](people-work-iq.md#exact-directory-person-lookup):
   one exact email/UPN or full-name match; no fuzzy `/me/people`.
2. `create_entity` `/chats` with the two directory IDs below. Require a nonempty
   chat ID and `chatType == "oneOnOne"`.

```json
{"chatType":"oneOnOne","members":[{"@odata.type":"#microsoft.graph.aadUserConversationMember","roles":["owner"],"user@odata.bind":"https://graph.microsoft.com/v1.0/users('{signedInUserId}')"},{"@odata.type":"#microsoft.graph.aadUserConversationMember","roles":["owner"],"user@odata.bind":"https://graph.microsoft.com/v1.0/users('{counterpartUserId}')"}]}
```

### Group chat topic and signed-in member

Batch `/me?$select=id` with
`/me/chats?$filter=topic%20eq%20%27{odataEscapedAndUrlEncodedExactTopic}%27&$expand=members&$top=50`.
Match topic (case preserved) and participants; disambiguate duplicates.
For an explicitly partial or forgotten name, use
`contains(topic,%27{odataEscapedAndUrlEncodedFragment}%27)` inside `$filter`,
then resolve a candidate before acting. Find chats only with `$filter`, never
`$search`.

For "chats I share with X", use
`/me/chats?$filter=members/any(o:o/displayName%20eq%20%27{odataEscapedAndUrlEncodedFullName}%27)&$expand=members&$top=50`.
Confirm X's directory `userId`; read `/members` when expanded members lack
identity or full membership. Never invent `$skip` or cursors.

For hide/read/unread, use the signed-in member's `userId` and `tenantId` (never
its membership `id`) for `teamworkUserIdentity`. If the signed-in ID is not
already known, read `/me?$select=id`; if the member is missing, fetch
`/chats/{chatId}/members` (no query string). Missing mapping/tenant blocks the
action.

### Message, marker and supplied URLs

After exact resolution, fetch
`/chats/{chatId}/messages?$select=id,createdDateTime,from,body` or
`/teams/{teamId}/channels/{channelId}/messages?$select=id,createdDateTime,from,body`.
Match complete text/markers locally before editing/reacting; use the returned ID.
To react, remove a reaction or report reactions, read the messages with no
`$select` so `reactions` is returned, and act on the matched message without
reading it again first. Ordering never replaces exact matching. Page for
requested completeness or disclose partial coverage.

For supplied message URLs, batch the exact
`/teams/{teamId}/channels/{channelId}/messages/{messageId}` or
`/chats/{chatId}/messages/{messageId}` paths; no guessed IDs or broader history.
Report unresolved targets under [recovery](troubleshooting.md).