# Teams route index

Load only the selected route and its `Required before use` links. Recipes never
relax source restrictions, confirmation or denial stops.
No `$top` on Teams reads except chats and message lists (400).

## Routes

| Route | Intent | Read |
| --- | --- | --- |
| teams-message-target | Unlocated message by content | [Target](teams-message-target-work-iq.md) |
| teams-retrieve | Topic search in a named chat/channel/team | [Scoped](teams-retrieve-work-iq.md) |
| teams-read | Read/summarize a named chat/channel (fetch, no ask), markers, URLs, API/schema | [Read](teams-read-work-iq.md) |
| teams-actions | Send, post, channel-thread reply, edit, mention or react | [Actions](teams-actions-work-iq.md) |
| teams-state | Hide/delete a chat from my list, mark read or unread | [State](teams-state-work-iq.md) |
| teams-presence | Read presence or explicit sync | [Presence](teams-presence-work-iq.md) |
| teams-presence-set | Set, reset or add a status message | [Set presence](teams-presence-actions-work-iq.md) |
| teams-extended | Quote/manage chats; unread, mentions, reactions, pins, threads; members, tags, settings, work location, meetings, apps, chat/channel files | [Extended](teams-extended-work-iq.md) |
