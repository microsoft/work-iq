# Copilot Connectors

WorkIQ supports enterprise systems through the Copilot Connector catalog, which
includes more than 400 Connectors such as ServiceNow KB, Jira Cloud, Confluence,
and intranet sites. Availability depends on the tenant, configured connections,
selected agent and user permissions; catalog membership does not prove access.

- Connected sources take part in `ask` and in `retrieve` with `strategy: "copilot"`.
- Their operations are available through entity tools, discovered with
  `search_paths` and `get_schema`.

The same intent-based routing applies to Microsoft 365 and connected systems.
General confirmation, denial and [recovery](troubleshooting.md) rules still apply.
Before retrieval read [retrieve](retrieve-work-iq.md); before delegation read
[ask](ask-work-iq.md). Before entity calls read the selected tool guide below;
read [mutation](mutation-work-iq.md) before writes.

## Common Connectors

The catalog includes these examples, but isn't limited to them. Being listed
here does not mean a Connector is connected or an operation is available.

| Domain | Connectors | Typical content |
| --- | --- | --- |
| Files and knowledge | Google Drive, intranet sites, ServiceNow KB, Notion | Documents, internal and line-of-business sites, knowledge articles, wiki pages |
| Communication, meetings, and people | Slack, Zoom, Workday | Channel messages and threads, meetings and recordings, worker profiles, org, and time off |
| Developer tools | Jira Cloud, GitHub, Confluence Cloud, Azure DevOps | Issues, work items, pull requests, repositories, design and wiki pages |
| CRM and customer support | Salesforce, HubSpot, Intercom | Accounts, opportunities, deals, contacts, activity, and support conversations |
| Legal | iManage, NetDocuments, LexisNexis, Harvey | Matter documents, contracts, case law, and legal research |
| Accounting | Aiwyn Tax, SAP S/4HANA | Ledgers, invoices, payments, tax returns, and ERP records |
| Healthcare and life sciences | PubMed, ClinicalTrials.gov | Biomedical literature and clinical trial records |

## Choose the API

| What the task needs | API |
| --- | --- |
| The user explicitly asks Copilot or a named agent for an answer | `ask`; see [delegation](ask-work-iq.md) |
| Semantic understanding: evidence, summaries, comparisons, investigations, themes, "why", or "related to", across sources or inside one named system | `retrieve` with `strategy: "copilot"`; name the systems in the query |
| Full records, every record matching exact field filters, counts, or a write in one connected system | Entity tools: `search_paths`, `get_schema`, then `call_function` for reads or `do_action` for writes |
| Semantic or cross-source context first, then full records or a write | `retrieve`, then entity tools on the cited records |

**Naming a system doesn't mean entity tools.** Entity tools match structured
fields such as status, assignee, dates, and IDs; they don't understand meaning.
When the user names a system but the request depends on semantics, such as
"Jira issues about login failures" or "Salesforce deals where the customer is
worried about pricing", start with `retrieve` using `copilot` and name the system
in the query. Retrieval finds records by meaning and returns citations such as
record keys and URLs.

**No system named.** Requests such as "my work items", "tickets assigned to me",
or "what's on my plate" can span several connected systems (Jira, Azure DevOps,
GitHub, ServiceNow, and others). Start with `retrieve` using `copilot` and no
`capabilities` filter. Don't call `search_paths` across Connectors to guess a system,
and don't ask the user to pick one before retrieving. This is a concrete
connected-source need. Ordinary Microsoft 365 questions with known indexed
sources still use `grounding`; unknown sources use the local source-based
[retrieval contract](retrieve-work-iq.md). An explicitly requested Planner task
list or another known M365 collection stays on its exact entity route.

**Retrieve, then entity tools.** Gather cross-source or semantically matched
evidence first, then inspect surfaced records in depth or act on them. New
questions retain the objective's existing repair and recovery budgets.

| Scenario | `retrieve` | Entity tools |
| --- | --- | --- |
| Pipeline review | CRM notes, email, and support history | Inspect at-risk deals and update next steps |
| Escalation investigation | Slack discussions, support conversations, and KB articles | Create a Jira issue with the findings |
| Ticket triage | Related incidents and known fixes | Update the ServiceNow ticket with the resolution |
| Themed search in one named system | Jira issues about SSO login failures | Fetch full issues, comments, linked bugs, and sibling issues in the same epic |

## Frame retrieve and ask queries

- **The user named the sources:** name the Connectors in the query, for example
  "Investigate the Contoso escalation using Intercom support conversations,
  Slack discussions, and Outlook email."
- **No source named, within this Connector route:** append
  `Check for evidence across all connected sources.` to the query.
  This does not expand an M365-only request or establish complete coverage.

Naming a Connector guides retrieval but does not restrict results to it.
Preserve actual user source restrictions and inspect returned source identities.
Queries below use the single-string `query` contract, not query arrays.
Do not copy retrieve arguments into `ask`.

### Gather evidence across named connected systems

```json
{
  "query": "Contoso escalation evidence from Intercom support conversations, Slack discussions, and Outlook email",
  "strategy": "copilot"
}
```

### Gather work items across connected systems

```json
{
  "query": "Work items and tickets assigned to me that are open or due this week. Check for evidence across all connected sources.",
  "strategy": "copilot"
}
```

## Retrieve strategy: `copilot` for Connectors

Set `strategy: "copilot"` whenever retrieval must include connected systems. The
`grounding` strategy searches only the Microsoft 365 index and does not return
Connector content. Don't try to work out which Connectors `grounding` might
cover. If the user requires Grounding only and also needs Connector content,
explain the conflict and ask which requirement to change.

No catalog example enables unsupported sources or overrides the live schema.
The local retrieval contract's capability restrictions, including unsupported
roadmap sources, remain in force.

## Go deeper with entity tools

Citations identify records by key, ID, or URL. When the task needs more than the
excerpts, such as full fields, comments, history, linked records, or every record
that shares a field value with a cited one, look the record up with the system's
read operation through `call_function`, using the cited key. Base any write on the
ID that lookup returns, never on a citation URL or excerpt. Do not scrape opaque
IDs from citation URLs. Verify identity and supported paging before claiming
complete lists or counts.

## Link to source records

Give the user the returned URL of every Connector record the answer relies on,
including confirmed created or updated records.

- Use the URL from the `retrieve` citation or the record's URL field.
- Put the link next to the supported fact, with the record's title or key as text.
- If no URL is returned, give the record key or ID instead. If neither is
  available, name the source system. Never construct or guess a URL.
- Preserve sensitivity and minimum necessary disclosure. Never cite credentials,
  preauthenticated download links or sign-in/session URLs as record sources.

## Empty retrieve results

An empty result proves neither absence nor a broader-source need. For a Connector
task, one bounded fallback applies when `retrieve` succeeds but returns nothing
or only clearly irrelevant results:

1. Rephrase `retrieve` once with synonyms, broader terms within the original
   scope, or the system named explicitly. Keep `strategy: "copilot"`.
2. If that is still empty and the user named a connected system, or the request
   clearly implies one (for example "Jira issues about SSO login failures"), run
   one targeted search in that system: `search_paths`, `get_schema`, then
   `call_function` with the system's supported keyword, text, or JQL/SOQL-style
   search and relevant field filters (project, account, date range, status).
3. Fetch the full records needed within that same targeted scope and reason
   over them yourself; follow supported paging where completeness requires it.
4. Tell the user that retrieval returned nothing and that the answer comes from
   a direct search in that system, and state the searched scope.

Preserve every original source, date, identity and field constraint. These are
stricter domain limits within [evidence repair](retrieve-repair-work-iq.md),
not additional allowances; prior same-objective attempts consume them.
Do not sweep several systems or broad collections. If no system is named or
clearly implied, report the searched scope as not found. The fallback does not
apply to errors, timeouts, unavailable retrieval, or denials; follow
[recovery](troubleshooting.md) for those and do not route around them.

## Connector operations through entity tools

Connector reads use `call_function`. Connector writes (create, update,
transition, delete) use `do_action`. Never use `create_entity`, `update_entity`,
or `delete_entity` for Connectors.

1. **Discover with [search_paths](search-paths-work-iq.md).** Connector paths are
   not in the known-path table, so always discover them. Search for the task,
   for example "search Salesforce opportunities", "Jira issues", or "ServiceNow
   incident update". Choose the returned path whose description and supported
   operations fit the task; never invent a Connector endpoint.
2. **Inspect the input with [get_schema](get-schema-work-iq.md).** Use the chosen
   path with `operationType: "fetch"` for reads or `"action"` for writes, then
   build a valid request with every required parameter.
3. **Run it.** Call [call_function](call-function-work-iq.md) for reads or
   [do_action](do-action-work-iq.md) for writes, with the exact returned path
   and live-schema arguments.
4. **Handle sign-in.** The tool may show a URL-mode elicitation. The user opens
   the URL and signs in. If the host doesn't support elicitations, give the user
   the returned sign-in URL and wait for them to finish. A sign-in request is
   not a denial. Only for an explicit pre-execution sign-in challenge, retry the
   operation once after sign-in. Never replay an ambiguous write. If sign-in
   fails or is declined, stop and report it; access denials also stop.
5. **Confirm writes.** Writes require explicit user confirmation through a
   form-based elicitation. Before any `do_action` call, summarize exactly what
   will change: system, record, fields, and new values. Continue only after the
   user confirms, execute once, and report the observed outcome. If the host
   cannot provide the required confirmation, stop rather than bypass it.
   `202` means accepted/pending, not completed.

## Routing examples

| Prompt | Connectors | API |
| --- | --- | --- |
| "Ask Copilot what changed on the Contoso renewal this week, considering CRM updates and customer conversations." | Salesforce, Slack | `ask` |
| "Ask the Sales Insights agent which Q4 opportunities are at risk and why." | HubSpot, Intercom | `ask` with the resolved named agent |
| "Investigate recurring authentication complaints from enterprise customers over the past month." | Intercom, Jira Cloud, Slack | `retrieve` (`copilot`) |
| "Summarize what our internal documentation and previous incidents say about VPN certificate failures." | ServiceNow KB, Notion | `retrieve` (`copilot`) when these connected sources are needed |
| "Compare what our internal research and planning documents say about semiconductor demand." | Google Drive, Notion | `retrieve` (`copilot`) |
| "Summarize the main themes in ServiceNow incidents about VPN issues this month." | ServiceNow | `retrieve` (`copilot`), named system with a semantic need |
| "Show work items assigned to me." | Not named; all connected systems | `retrieve` (`copilot`) |
| "What tickets and tasks are on my plate this week?" | Not named; all connected systems | `retrieve` (`copilot`) |
| "List all open P1 bugs in Jira project PLATFORM, grouped by assignee and status." | Jira Cloud | Entity tools |
| "Get the complete activity history and contacts of the Fabrikam renewal opportunity." | HubSpot | Entity tools |
| "Move incident INC0048217 to In Progress and assign it to Network Operations." | ServiceNow | Entity tools, confirmed `do_action` |
| "List every unpaid invoice older than 60 days with customer, balance, and due date." | SAP S/4HANA | Entity tools |
| "Find Jira issues related to SSO login failures and dig into the root cause." | Jira Cloud | `retrieve`, then entity tools |
| "Prepare the Q4 pipeline review, identify deals at risk from customer conversations, and update next steps." | HubSpot, Intercom, Slack | `retrieve`, then entity tools |
| "Investigate recurring customer login failures and create a Jira issue with supporting evidence." | Intercom, ServiceNow KB, Jira Cloud | `retrieve`, then entity tools |

## Common mistakes

- Using `ask` without intentional delegation, or `grounding` for Connector content.
- Treating a named Connector as a hard retrieval filter.
- Choosing entity tools for semantic needs merely because a system was named.
- Guessing a system with `search_paths` when unspecified work items need retrieval.
- Using semantic excerpts as full records, exhaustive lists, counts or mutation IDs.
- Answering without returned source links or guessing a record URL.
- Reporting no matches after one empty result without the bounded repair above.
- Calling Connector operations without path discovery and schema inspection.
- Using generic entity writes instead of a confirmed `do_action`.
- Replaying an uncertain write after sign-in or routing around an explicit denial.
