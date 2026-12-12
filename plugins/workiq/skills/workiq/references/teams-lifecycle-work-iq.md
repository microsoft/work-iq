# Teams details, settings and work hours

## Required before use

- [teams-query-limits-work-iq](teams-query-limits-work-iq.md)

## Teams and channels

| Operation | Tool | Path |
| --- | --- | --- |
| Description, visibility, archived state | `fetch` | `/teams/{teamId}?$select=id,displayName,description,visibility,isArchived` |
| What members may do (channels, apps, tabs, messages) | `fetch` | `/teams/{teamId}?$select=memberSettings,messagingSettings` (both groups in one fetch) |
| Every channel with membership type | `fetch` | `/teams/{teamId}/allChannels?$select=id,displayName,membershipType` |
| Organization-wide Teams settings | `fetch` | `/teamwork` (no query string), at most once; never guess a region |

Answer settings questions from the returned booleans
(`memberSettings.allowCreateUpdateChannels`, `allowCreatePrivateChannels`,
`allowDeleteChannels`; `messagingSettings.allowUserEditMessages`,
`allowUserDeleteMessages`). When a channel email address is requested, report the
returned `email`; an empty value means no address is provisioned.

## Inventory across teams

- **Channels and owners across my teams:** fetch
  `/me/joinedTeams?$select=id,displayName` once (never `$top`), then batch each team's
  `/teams/{teamId}/allChannels` (plus
  `/teams/{teamId}/installedApps?$expand=teamsAppDefinition` when apps are asked
  for) in one `fetch`. Standard channels inherit team owners: read
  `/teams/{teamId}/members?$filter=roles/any(r:r eq 'owner')` once per team, and
  read channel members only for private or shared channels. Report a team that
  returns 403 or another 4xx as inaccessible and continue.
- **Every team I can reach, including through shared channels:** batch
  `/me?$select=id` with `/me/joinedTeams?$select=id,displayName` (never `$top`)
  in one `fetch`, then read `/users/{userId}/teamwork/associatedTeams` (no query
  string; the `/me/teamwork/...` form is denied). Teams in `associatedTeams` but
  not `joinedTeams` are shared-channel-only
  access. If `associatedTeams` is denied,
  report that denial, answer from `joinedTeams` and say shared-channel-only teams
  could not be checked.

## Work hours and location

For working hours and location, batch `/me/mailboxSettings` (its `workingHours`
gives days, start/end and time zone) with `/me/settings/workHoursAndLocations`
in one `fetch`; add `/me/settings/workHoursAndLocations/recurrences` only when
per-day locations are needed. Recurrences hold one weekly entry per workday with
`start`/`end` in the user's time zone and `workLocationType` (`unspecified` means
no default location). Report an empty object or missing field as "not returned"
or "unspecified", never as "not configured".
Changes use the [lifecycle actions route](teams-lifecycle-actions-work-iq.md).
