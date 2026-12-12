# Teams: find one message when its location is unknown

## Required before use

- [retrieval policy](retrieve-work-iq.md)
- [mutation](mutation-work-iq.md)

## When to use

Use only when the user identifies one existing message by its content but names
neither its team/channel nor its chat. When the team and channel, or the chat
(topic or person), is named, use `fetch` only via
[typed targets](teams-targets-work-iq.md): `/me/joinedTeams` (never `$top`) ->
channel filter -> `.../messages`, or the `/me/chats` lookup ->
`/chats/{chatId}/messages`; match the text locally. Never call `retrieve` for a
named container.

1. Call `retrieve` once with `strategy: "grounding"`,
   `capabilities: [{"name": "TeamsMessages"}]` and a `query` of 4-10 distinctive
   plain content words: no IDs, codes or team/channel names; for a 1:1 chat add
   the other person's full name. Do not set `urls`.
2. Accept a hit only when its snippet contains the content words (and the
   sender, when named). Its
   structured `teamId`, `channelId`, `chatId`, `messageId`, `replyToId` and
   `entityUrl` are authoritative for this route, not citation URLs to scrape.
   Act on them directly; do not re-resolve the team, channel or chat. Writes
   still need confirmation under [mutation](mutation-work-iq.md).
3. No accepted hit: retry once with different content words, then say it was
   not found and ask for the chat or channel. Never act on a near match.
   Several qualifying hits: list them and ask; never pick one.
4. For the exact body, mentions, attachments, reactions or a chat removal's
   sender, `fetch` `entityUrl` once. A 404 on the hit's IDs means a stale
   index: use the normal lookup once.

Build paths from the hit's IDs per [actions](teams-actions-work-iq.md) and
[message actions](teams-message-actions-work-iq.md): channel replies post to
`.../messages/{replyToId or messageId}/replies`; chat quotes use
`replyWithQuote`; chat removal uses the `/users/{senderUserId}/...` softDelete
path, where `senderUserId` is the fetched `from.user.id`. For "mine", compare `from.user.id` with `/me?$select=id`. No read-back
after a successful write. Never read through `do_action` agent tools such as
`.../tools/ListChats`.