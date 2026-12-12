# Teams meetings, transcripts and AI insights

## Required before use

- [calendar-base-work-iq](calendar-base-work-iq.md)

## Paths

| Operation | Tool | Path |
| --- | --- | --- |
| Teams meetings in a window | `fetch` | `/me/calendarView?startDateTime=...&endDateTime=...&$select=subject,start,end,location,isOnlineMeeting,onlineMeeting,organizer`; a zone named in the request sets the window ("today in UTC" is UTC midnight through the next UTC midnight, not the mailbox day) |
| A meeting by title | `fetch` | `/me/events?$filter=startswith(subject,%27{odataEscapedAndUrlEncodedTitle}%27)&$select=subject,start,end,organizer,onlineMeeting` (or a bounded calendarView); the join link is `onlineMeeting.joinUrl`; never `$search` (501) |
| Online meeting from a join URL | `fetch` | `/me/onlineMeetings?$filter=JoinWebUrl%20eq%20%27{urlEncodedJoinUrl}%27` (read `subject`, `startDateTime`, `endDateTime` and `participants.organizer`); name the organizer via `/users/{organizer.identity.user.id}?$select=displayName` |
| Meeting chat | `fetch` | By topic `/me/chats?$filter=topic%20eq%20%27{odataEscapedAndUrlEncodedTitle}%27` (chatType `meeting`; never `$search`) or the online meeting's `chatInfo.threadId`, then `/chats/{chatId}/messages` |
| List transcripts | `fetch` | `/me/onlineMeetings/{meetingId}/transcripts` |
| List recordings | `fetch` | `/me/onlineMeetings/{meetingId}/recordings` |
| Download a transcript | `fetch_blob` | `/me/onlineMeetings/{meetingId}/transcripts/{transcriptId}/content` with `format: "text/vtt"` |
| AI insights | `fetch` | `/copilot/users/{userId}/onlineMeetings/{meetingId}/aiInsights` |

Preserve the requested date range and time zone. List `isOnlineMeeting`
events with their `onlineMeeting.joinUrl`; other events are excluded. Do not
filter on `isOnlineMeeting`; select it and filter locally.

Schedule through [calendar actions](calendar-actions-work-iq.md) with
`"isOnlineMeeting":true,"onlineMeetingProvider":"teamsForBusiness"`, attendees and
`start`/`end` in the user's time zone. Report the returned `onlineMeeting.joinUrl`.

## Resolving a meeting

Use the title/window routes above (no `get_schema`). For time-based requests,
select one occurrence with `$select=id,subject,start,end,onlineMeeting` before
reading `body`, `attendees` or `organizer`. If a Teams event has
`onlineMeeting: null`, read `/me/events/{id}` once (or the by-title route) with
`$select=subject,onlineMeeting`.

## Recordings, transcripts and AI insights

1. Resolve one calendar occurrence.
2. Resolve the online meeting from its `onlineMeeting.joinUrl`.
3. Batch requested transcripts, recordings and AI insights within one provider;
   resolve the signed-in ID earlier for AI insights. Inspect each result.
   If transcripts were requested, select the transcript. If using
   `getAllTranscripts(...)`, call it without `$select` and select locally.
4. Before the transcript `fetch_blob` call, read
   [binary download](fetch-blob-work-iq.md); then download it as `text/vtt`.

JoinWebUrl lookups use returned IDs (no `$select` assumption). Attendee status
does not guarantee artifact access. No `retrieve`, `ask`, `get_schema` or artifact/
meeting-chat calls before resolving one occurrence and online-meeting ID.
Chat IDs are not meeting IDs. Missing identity stops without other identifiers. On
`GraphAccessToTranscriptsDisabled`, name the transcript policy and stop. If a
meeting has no transcript or recap, say so rather than inferring its outcome.
Attendance reports are organizer-only (403); never list invitees as attendees.
