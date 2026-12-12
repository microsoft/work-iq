# Teams scoped retrieval

## Required before use

- [retrieval policy](retrieve-work-iq.md)
- [typed targets](teams-targets-work-iq.md)

## When to use

Use only to search a named team, channel or chat for a topic its recent messages
do not answer ("search only X for Y"). Summaries, catch-up, decisions or "what
was discussed in X" read X's messages directly (teams-activity), never
`retrieve` or `ask`. Listings, filters, membership, read state and actions stay
on their routes; one message described by content uses
[teams-message-target](teams-message-target-work-iq.md) without scope.

## Resolve, then scope

1. Resolve the container once with the [typed targets](teams-targets-work-iq.md)
   recipe and keep its returned `webUrl` (add `webUrl` to the channel `$select`;
   `/me/chats` returns it). The team lookup omits it: for a team, fetch
   `/teams/{teamId}` once for its `webUrl`. No returned URL: say so; never widen.
2. Call `retrieve` once with `strategy: "grounding"` and
   `capabilities: [{"name":"TeamsMessages","urls":[{"url":"<returned webUrl>"}]}]`;
   put the topic in `query`. Use only a returned `webUrl`; never build or edit
   Teams links. Scope a message link only when the user supplies it. A scope
   narrows retrieval; it never grants access.

## Results

- Answer from the scoped hits; exclude any hit outside the container. Do not
  read the container's messages after hits answer the question.
- Empty success means not found in that container: say so. Only when asked for
  the closest content, make at most one more scoped query. Never widen to other
  containers or read the whole container instead.
- isError or stoppedReason error is failure: disclose it with request IDs.
