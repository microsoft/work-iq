import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { loadRoute, requiredLinks, scenarioProblems } from '../../../tests/workiq-guidance/loading-contract.mjs';

const skill = new URL('../skills/workiq/', import.meta.url);
const read = file => fs.readFileSync(new URL(file, skill), 'utf8');
const plain = text => text.replace(/[*`]/g, '').replace(/\s+/g, ' ');
const load = (id, options) => loadRoute(fileURLToPath(skill), id, options);
const retrieval = read('references/retrieve-work-iq.md');
const details = read('references/retrieve-details-work-iq.md');
const examples = [...details.matchAll(/```json\s*\n([\s\S]*?)```/g)]
  .map(match => JSON.parse(match[1]));

test('Pages load their own action safeguards without changing Office or site-page routes', () => {
  const scenario = { id: 'pages', owner: () => 'references/pages-work-iq.md',
    required: ['references/files-work-iq.md', 'references/mutation-work-iq.md',
      'references/do-action-work-iq.md'], limit: 20000 };
  assert.deepEqual(scenarioProblems('workiq', scenario, load(scenario.id)), []);
  for (const dependency of ['Mutation safeguards', 'Action contract']) {
    const incomplete = load(scenario.id, {
      read: file => read(file).replace(new RegExp(`^- \\[${dependency}\\].*\\n`, 'm'), ''),
    });
    assert.ok(scenarioProblems('workiq', scenario, incomplete)
      .some(error => error.includes('required owner/prerequisite')));
  }
  for (const id of ['office-artifacts', 'sharepoint-page', 'files-read', 'files-download',
    'files-cli', 'wiqd', 'semantic-context', 'delegation']) {
    assert.ok(!load(id).files.includes('references/pages-work-iq.md'), id);
  }
  assert.ok(!load('pages').files.includes('references/office-artifacts-work-iq.md'));
  assert.ok(!load('pages').files.includes('references/sharepoint-page-work-iq.md'));
  assert.match(read('SKILL.md'), /^\| files \| Files\/Office\/Pages;/m);
});

test('Pages examples use distinct minimal create and edit action bodies', () => {
  const guide = read('references/pages-work-iq.md');
  assert.match(guide, /Use WorkIQ `do_action` on these virtual catalog paths/);
  assert.match(guide, /\| Create a new Page \| `\/pages\/create_page` \| `userRequest` \|/);
  assert.match(guide, /\| Edit an existing Page in place \| `\/pages\/edit_page` \| `userRequest`, `artifactUrl` \|/);
  const requests = [...guide.matchAll(/```json\s*\n([\s\S]*?)```/g)].map(match => JSON.parse(match[1]));
  assert.equal(requests.length, 2);
  assert.equal(requests[0].actionUrl, '/pages/create_page');
  assert.deepEqual(Object.keys(requests[0].jsonBody), ['userRequest']);
  assert.equal(requests[1].actionUrl, '/pages/edit_page');
  assert.deepEqual(Object.keys(requests[1].jsonBody).sort(), ['artifactUrl', 'userRequest']);
  for (const request of requests) {
    assert.equal(typeof request.jsonBody.userRequest, 'string');
    assert.ok(request.jsonBody.userRequest.trim());
    assert.ok(!('appName' in request.jsonBody));
    assert.ok(!('taskDescription' in request.jsonBody));
  }
  assert.equal(requests[1].jsonBody.artifactUrl, '{verbatimExistingPageUrl}');
  assert.match(plain(guide), /never send the placeholder or invent a demonstration URL/);
  assert.match(plain(guide), /do not require a caller-supplied artifact filename/);
});

test('Pages edit identity and success rules distinguish confirmed edits from creation', () => {
  const body = plain(read('references/pages-work-iq.md'));
  const rules = [
    /Preserve the complete URL unchanged, including its encoding and query parameters/,
    /or put the target URL only in userRequest/,
    /If the Page URL is not grounded, obtain it before calling; do not create a replacement Page/,
    /Declined approval or failed target validation stops without retry or another persistence path/,
    /Creation must return a Microsoft 365 Copilot Page \(\.page\) resource_link/,
    /An \.html link or a local\/SharePoint file path is an incorrect result/,
    /A confirmed successful in-place edit may return no new link; report the confirmed update without inventing one/,
    /An unexplained empty\/null result is not confirmed edit success/,
  ];
  for (const rule of rules) assert.match(body, rule);
  assert.doesNotMatch(body.replace('Preserve the complete URL unchanged', 'Normalize the complete URL'), rules[0]);
  assert.doesNotMatch(body.replace('is an incorrect result', 'is a correct result'), rules[5]);
  assert.doesNotMatch(body.replace('is not confirmed edit success', 'is confirmed edit success'), rules[7]);
});

test('Pages recovery allows only its bounded conflict retry, never ambiguous write replay', () => {
  const body = plain(read('references/pages-work-iq.md'));
  const rules = [
    /This feature is a small preview not available to every Microsoft 365 tenant\. Installing this skill does not enable it/,
    /Explicit denial stops without switching tools, persistence paths or providers/,
    /do not retry after a write attempt unless the tool explicitly instructs recovery and retry/,
    /never replay an ambiguous write/,
    /only an explicitly reported concurrent-edit conflict permits recovery/,
    /fetch the latest Page through a supported read, regenerate the edit/,
    /obtain renewed approval if content or scope changes/,
    /retry once with the same verbatim artifactUrl/,
    /If no supported latest-Page read is available, stop/,
    /Do not retry other edit failures or exceed the one conflict retry/,
  ];
  for (const rule of rules) assert.match(body, rule);
  assert.doesNotMatch(body.replace('only an explicitly reported concurrent-edit conflict', 'any error'), rules[4]);
  assert.doesNotMatch(body.replace('retry once with the same verbatim', 'retry repeatedly with a new'), rules[7]);
});

test('Office artifact actions load their own mutation and action prerequisites', () => {
  const scenario = { id: 'office-artifacts', owner: () => 'references/office-artifacts-work-iq.md',
    required: ['references/files-work-iq.md', 'references/mutation-work-iq.md',
      'references/do-action-work-iq.md'], limit: 20500 };
  const route = load(scenario.id);
  assert.deepEqual(scenarioProblems('workiq', scenario, route), []);
  for (const dependency of ['Mutation safeguards', 'Action contract']) {
    const incomplete = load(scenario.id, {
      read: file => read(file).replace(new RegExp(`^- \\[${dependency}\\].*\\n`, 'm'), ''),
    });
    assert.ok(scenarioProblems('workiq', scenario, incomplete)
      .some(error => error.includes('required owner/prerequisite')));
  }
  for (const id of ['files-read', 'files-download', 'files-cli', 'wiqd', 'semantic-context', 'delegation']) {
    assert.ok(!load(id).files.includes('references/office-artifacts-work-iq.md'), id);
  }
  assert.match(read('references/files-work-iq.md'),
    /\| office-artifacts \| Create\/edit Word, Excel, PowerPoint content \|/);
});

test('Office artifact guidance maps creation and in-place editing to distinct action bodies', () => {
  const guide = read('references/office-artifacts-work-iq.md');
  assert.match(guide, /Use WorkIQ `do_action`; do not call the backend directly/);
  assert.match(guide, /\| Create a new artifact \| `\/office-agent-mcp\/generate_artifact` \| `taskDescription`, `appName` \|/);
  assert.match(guide, /\| Edit an existing artifact in place \| `\/office-agent-mcp\/edit_artifact` \| `taskDescription`, `appName`, `artifactUrl` \|/);
  assert.match(guide, /`appName` is exactly `Word`, `Excel` or `PowerPoint`/);
  assert.match(guide, /`userRequest` is optional for both actions/);
  assert.match(plain(guide), /No other request fields are authored/);
  assert.match(guide, /There is no `\/office-agent-mcp\/upload_artifact` action/);
  const requests = [...guide.matchAll(/```json\s*\n([\s\S]*?)```/g)].map(match => JSON.parse(match[1]));
  assert.equal(requests.length, 1);
  const request = requests[0];
  assert.equal(request.actionUrl, '/office-agent-mcp/generate_artifact');
  assert.deepEqual(Object.keys(request.jsonBody).sort(), ['appName', 'taskDescription', 'userRequest']);
  assert.equal(request.jsonBody.appName, 'Word');
  assert.match(request.jsonBody.taskDescription, /\n# Planning agenda\n## Topics\n- Review open questions/);
  assert.doesNotMatch(request.jsonBody.taskDescription, /\{|\[|TODO|TBD/);
});

test('Office artifact preparation preserves final content, edit identity and approval', () => {
  const body = plain(read('references/office-artifacts-work-iq.md'));
  const rules = [
    /Do not send unsupported assertions to the generator as facts/,
    /full Markdown outline/,
    /actual final prose, bullets and numbers/,
    /Do not delegate structure decisions/,
    /complete Markdown outline of the intended changes/,
    /Preserve the requested edit scope and unrelated content/,
    /including first-person self-reviews/,
    /merge valid editing instructions unless replaced, reversed or cancelled/,
    /Copy artifactUrl verbatim; never reconstruct, re-encode, shorten or correct any character/,
    /obtain required approval for the prepared content and effects/,
    /Editing changes the referenced file in place/,
  ];
  for (const rule of rules) assert.match(body, rule);
  assert.doesNotMatch(body.replace('never reconstruct', 'freely reconstruct'), rules[8]);
  assert.doesNotMatch(body.replace('obtain required approval', 'skip required approval'), rules[9]);
  const editRules = [
    /For added or updated sections, include the actual final content under each heading/,
    /For removed sections, do not provide replacement content/,
    /identify the exact heading\/section to delete and clearly mark it as a removal/,
  ];
  for (const rule of editRules) assert.match(body, rule);
  assert.doesNotMatch(body.replace('do not provide replacement content', 'provide replacement content'),
    editRules[1]);
});

test('Office artifact outcomes reject false success, denial bypass and mutation replay', () => {
  const body = plain(read('references/office-artifacts-work-iq.md'));
  const rules = [
    /This feature is a small preview not available to every Microsoft 365 tenant/,
    /Installing this skill does not enable the provider/,
    /Explicit access, policy or privilege denial stops/,
    /Both POST actions are non-idempotent/,
    /do not automatically recreate or re-edit/,
    /A 202 is accepted\/pending, not done/,
    /isMcpError: true independently means failure even on HTTP 200, including when no details are present/,
    /Missing final output is unresolved, not success/,
    /content block with type: "resource_link"/,
    /Return its actual uri and readable name/,
    /including _meta.sensitivityLabel when present/,
    /When provided, preserve errorDetails without claiming creation or editing/,
  ];
  for (const rule of rules) assert.match(body, rule);
  assert.doesNotMatch(body.replace('do not automatically recreate', 'automatically recreate'), rules[4]);
  assert.doesNotMatch(body.replace('independently means failure', 'means success'), rules[6]);
  assert.doesNotMatch(body.replace('including when no details are present', 'only when details are present'),
    rules[6]);
});

test('entrypoint paging uses returned provider continuations and flags capped results', () => {
  const entry = plain(read('SKILL.md'));
  assert.match(entry, /Use supported returned continuations verbatim; report partial coverage/);
  assert.match(entry, /Never invent \$skip or assume capped\/first pages complete/);
});

test('entrypoint delegates strategy selection without forcing grounding or ask', () => {
  const entry = read('SKILL.md');
  assert.match(entry, /grounding retrieve for known\s+indexed M365 content; otherwise select strategy in its reference/);
  assert.doesNotMatch(entry, /with explicit grounding retrieve,\s+then write the answer locally/);
  assert.match(entry, /Use ask only when the user requests Copilot or a named agent's answer/);
  // Teams targets are fetch-first and route retrieve per scenario since preview 3.5.0.
  assert.match(read('references/tasks-contract-work-iq.md'), /source-based\s+strategy selection/);
});

test('source scope selects strategy, including unknown sources without a probe', () => {
  const rules = [
    /\| Known indexed M365 content \| grounding \|/,
    /\| Unknown sources, possible connected\/external sources, mixed scope or explicit broader retrieval \| copilot directly, without a Grounding probe \|/,
    /\| Required GraphConnectors \| copilot \|/,
  ];
  for (const rule of rules) {
    assert.match(retrieval, rule);
    assert.doesNotMatch(retrieval.replace(/\| (grounding|copilot)(?= |\|)/g, '| ask'), rule);
  }
  assert.match(retrieval, /Grounding-only plus a required broader source \| Explain conflict/);
  assert.match(retrieval, /Both strategies return evidence, not an ask answer/);
  assert.match(read('references/retrieve-repair-work-iq.md'),
    /unknown-source first call uses copilot directly, not a Grounding probe/);
});

test('default, source support and error rules agree across retrieval guidance', () => {
  const owners = [retrieval, details, fs.readFileSync(new URL('../README.md', import.meta.url), 'utf8')];
  for (const text of owners) {
    const body = plain(text);
    assert.match(body, /(?:API default(?::| is)|omission defaults to) grounding/i);
    assert.doesNotMatch(body, /(?:default.{0,30}(?:remains|is)|omitted default is) copilot/i);
    assert.match(body, /Dataverse and Power BI are (?:unsupported )?roadmap sources/);
    assert.doesNotMatch(body, /TeamsMessages, Dataverse, GraphConnectors/);
  }
  assert.match(plain(retrieval), /isError true or stoppedReason error is failure, even with hits/);
  assert.match(details, /https:\/\/learn\.microsoft\.com\/en-us\/microsoft-365\/copilot\/extensibility\/work-iq\/mcp\/retrieve/);
});

test('source-based examples use actual retrieve shapes and preserve required capabilities', () => {
  assert.equal(examples.length, 3);
  for (const example of examples) assert.equal(typeof example.query, 'string');
  assert.equal(examples[0].strategy, 'copilot');
  assert.ok(!('capabilities' in examples[0]));
  assert.equal(examples[1].strategy, 'grounding');
  assert.deepEqual(examples[1].capabilities.map(item => item.name),
    ['OneDriveAndSharePoint', 'Email', 'TeamsMessages']);
  assert.equal(examples[2].strategy, 'copilot');
  assert.deepEqual(examples[2].capabilities, [{ name: 'GraphConnectors' }]);
  for (const request of ['What is the project status', 'Compare the two named proposals', 'Who owns the service']) {
    const row = retrieval.split('\n').find(line => line.includes(request));
    assert.match(row, /\| retrieve:/);
    assert.doesNotMatch(row, /retrieve with grounding:|\| ask:/);
  }
});

test('Graph batch boundary, provider grouping and successful siblings are operative', () => {
  const body = plain(read('references/fetch-work-iq.md'));
  const rules = [
    /Batch independent exact reads only within one provider/,
    /For Graph reads, use at most 50 URLs per entityUrls call/,
    /split larger sets into chunks of 50 or fewer/,
    /or a lower connected-contract limit/,
    /Do not assume mixed-provider batching is supported by the connected service/,
    /Do not probe larger batches/,
    /individual result status/,
    /Retain successful results/,
  ];
  for (const rule of rules) assert.match(body, rule);
  assert.doesNotMatch(body.replaceAll('50', '51'), rules[1]);
  assert.doesNotMatch(body.replace('only within', 'across'), rules[0]);
  assert.doesNotMatch(body.replace('Do not assume mixed-provider', 'Assume mixed-provider'), rules[4]);
  assert.doesNotMatch(body, /Mixed-provider batches fall back to the legacy Graph pipeline/);
  assert.doesNotMatch(body.replace('Retain successful', 'Discard successful'), rules.at(-1));
});

test('attachment and delta contracts load only for their selected operations', () => {
  const scenario = { id: 'mail-attachments', owner: () => 'references/mail-attachments-work-iq.md',
    required: ['references/fetch-work-iq.md', 'references/fetch-blob-work-iq.md'], limit: 21000 };
  assert.deepEqual(scenarioProblems('workiq', scenario, load(scenario.id)), []);
  assert.ok(!load('mail-read').files.includes('references/fetch-blob-work-iq.md'));
  assert.match(read('references/mail-read-work-iq.md'),
    /Before selecting or\s+downloading attachments, read \[attachments\]\(mail-attachments-work-iq\.md\)/);
  const missingBinary = load(scenario.id, {
    read: file => read(file).replace('- [Binary handling](fetch-blob-work-iq.md)', ''),
  });
  assert.ok(scenarioProblems('workiq', scenario, missingBinary)
    .some(error => error.includes('required owner/prerequisite')));
  assert.ok(!load('teams-presence').files.includes('references/call-function-work-iq.md'));
  const deltaPrerequisite = /Before channel delta, read \[functions\]\(call-function-work-iq\.md\)/;
  const presence = read('references/teams-presence-work-iq.md');
  assert.match(presence, deltaPrerequisite);
  assert.doesNotMatch(presence.replace('Before channel delta, read', 'After channel delta, optionally read'),
    deltaPrerequisite);
});

test('domain batching links remain conditional prerequisites', () => {
  for (const owner of ['calendar-base', 'files-identity', 'mail-read',
    'teams-query-limits', 'teams-presence']) {
    const file = `${owner}-work-iq.md`;
    assert.match(read(`references/${file}`),
      /[Bb]efore batching[\s\S]{0,140}\(fetch-work-iq\.md#batches-paging-and-host-caps\)/, file);
  }
});

test('native library reads retain provider-specific query and continuation rules', () => {
  const metadata = plain(read('references/sharepoint-library-metadata.md'));
  for (const rule of ['get_list_schema', 'list_items', 'internal names',
    'viewFields', 'rowLimit', 'CAML', 'not OData', 'supported returned continuations',
    'Never invent cursor/id-range paging or fall back to Graph folder traversal']) {
    assert.ok(metadata.includes(rule), rule);
  }
  assert.doesNotMatch(metadata, /Before batching[\s\S]{0,140}\(fetch-work-iq\.md#batches-paging-and-host-caps\)/);
});

test('structured-text batching stays within each site and permits singleton sites', () => {
  const body = plain(read('references/sharepoint-document-text.md'));
  assert.match(body, /two or more structured-text reads sharing the same resolved siteKey \(one top-level siteKey per call\)/);
  assert.match(body, /For multiple sites, make one call per siteKey, batching only that site's files/);
  assert.match(body, /If a site contributes only one file, a single-file call for that siteKey is acceptable/);
  assert.match(body, /Do not mix top-level single-file selectors with files/);
});

test('bounded Inbox recipe requires supported combinations, actual kinds and complete bytes', () => {
  const guide = read('references/mail-attachments-work-iq.md');
  const recipe = JSON.parse(guide.match(/```json\s*\n([\s\S]*?)```/)[1]);
  assert.deepEqual(recipe, { entityUrls: [
    '/me/mailFolders/inbox/messages?$filter=hasAttachments%20eq%20true&$top=10'
    + '&$select=id,subject,receivedDateTime,hasAttachments'
    + '&$expand=attachments($select=id,name,contentType,size,isInline)',
  ] });
  const body = plain(guide);
  for (const rule of [
    'not the newest attachment or a complete inventory',
    'connected contract supports this exact query combination',
    'disclose the limitation without probing variants',
    'Do not add $orderby, $skip or extra filters',
    'In returned order, choose the first message',
    'Skip reference/item attachments',
    'Missing kind or incomplete attachment data is unresolved',
    'do not follow @odata.nextLink, enumerate the mailbox',
    'Compare both path segments character-for-character',
    'Keep trailing = and the literal /$value suffix',
    'actual verified materialized file path',
    'not an ask or retrieve workflow',
    'An error is not an empty page',
  ]) assert.ok(body.includes(rule), rule);
});

test('metadata coverage and whole-table deletion retain their safeguards', () => {
  const metadata = plain(read('references/sharepoint-library-metadata.md'));
  for (const rule of ['specifically rejects a non-indexed filter or sort',
    'A generic 400 is not that diagnostic', 'Explicit denial stops',
    'Put the requested inventory, breakdown and aggregates in the message',
    'state the exact number of omitted rows', 'disclose the undelivered rows',
    'Never present incomplete source coverage as complete']) assert.ok(metadata.includes(rule), rule);
  const actions = plain(read('references/business-applications-actions.md'));
  assert.match(actions, /Delete a table \| delete_entity on the exact discovered table path/);
  assert.match(actions, /only when supported and the user confirmed deletion of the whole table, not a record/);
});

test('Business Applications reads stay independent of mutation and retrieval prerequisites', () => {
  const reads = load('businessapps');
  for (const file of ['references/business-applications-actions.md', 'references/mutation-work-iq.md',
    'references/retrieve-work-iq.md', 'references/ask-work-iq.md']) {
    assert.ok(!reads.files.includes(file), file);
  }
  const scenario = { id: 'businessapps-actions', owner: () => 'references/business-applications-actions.md',
    required: ['references/business-applications.md', 'references/mutation-work-iq.md'], limit: 22000 };
  assert.deepEqual(scenarioProblems('workiq', scenario, load(scenario.id)), []);
  assert.deepEqual(requiredLinks(scenario.owner(), read(scenario.owner())), scenario.required);
  for (const dependency of ['Business discovery', 'Mutation prerequisites']) {
    const missing = load(scenario.id, {
      read: file => read(file).replace(new RegExp(`^- \\[${dependency}\\].*\\n`, 'm'), ''),
    });
    // The discovery owner is also on the route chain; check the explicit dependency as well.
    assert.notDeepEqual(requiredLinks(scenario.owner(), missing.contents[scenario.owner()]), scenario.required);
    if (dependency === 'Mutation prerequisites') {
      assert.ok(scenarioProblems('workiq', scenario, missing)
        .some(error => error.includes('required owner/prerequisite')));
    }
  }
  assert.match(plain(read('references/business-applications.md')),
    /do not rediscover a known target or use retrieve\/ask as an entity-tool preflight/);
});

test('Business Applications scopes successful no-match repair separately from failures', () => {
  const business = plain(read('references/business-applications.md'));
  const rules = [
    /unresolved named Dataverse environment, fetch the environment inventory/,
    /require an exact friendly-name or ID match; clarify ambiguous matches/,
    /If none matches, report no accessible matching environment and stop/,
    /Do not search unscoped, choose a similar\/default environment/,
    /For a successful no-match, do not repeat broad discovery/,
    /exact target Dataverse environment is already resolved and the missing resource is a table/,
    /inspect its supported tables collection for an exact match, following supported paging when needed/,
    /Do not enumerate other environments/,
    /Otherwise report the scoped miss and stop/,
    /An error is not a successful no-match/,
    /timeout warnings also mean incomplete discovery/,
    /never use inventory as recovery from an access or policy denial/,
    /Read \[recovery\]\(troubleshooting.md\) before any permitted retry/,
  ];
  for (const rule of rules) assert.match(business, rule);
  for (const [original, inverted, rule] of [
    ['clarify ambiguous matches', 'choose the first ambiguous match', rules[1]],
    ['Do not enumerate other environments', 'Enumerate other environments', rules[7]],
    ['An error is not a successful no-match', 'An error is a successful no-match', rules[9]],
    ['timeout warnings also mean incomplete discovery', 'timeout warnings mean no matches', rules[10]],
    ['never use inventory as recovery', 'use inventory as recovery', rules[11]],
  ]) {
    assert.ok(business.includes(original), original);
    assert.doesNotMatch(business.replace(original, inverted), rule);
  }
});

test('Business Applications preserves efficient reads and operation-specific input contracts', () => {
  const business = plain(read('references/business-applications.md'));
  const actions = plain(read('references/business-applications-actions.md'));
  const rules = [
    /Prefer the concrete table path over listing all tables/,
    /do not automatically repeat it with get_schema/,
    /Use get_schema for an explicit schema request or a missing operation contract/,
    /List\/read an environment business skill \| fetch \/businessapps\/environments\/\{environmentId\}\/skills or its returned skill path/,
    /A skill path returned by inventory needs no additional search/,
    /Business skills are not Copilot\/A2A agents/,
    /If its inputSchema is not already returned, get_schema on the exact query path with operationType: "action"/,
    /Select needed columns, filter early and bound rows or aggregate server-side/,
    /avoid SELECT and unbounded scans/,
    /query each confirmed environment separately and correlate returned keys locally/,
    /Missing fields, failed reads and empty results differ/,
  ];
  for (const rule of rules) assert.match(business, rule);
  assert.match(read('references/business-applications.md'), /avoid SELECT \* and unbounded scans/);
  assert.doesNotMatch(business.replace('explicit schema request or a missing operation contract',
    'missing operation contract only'), rules[2]);
  assert.doesNotMatch(business.replace('filter early and bound rows or aggregate server-side',
    'scan unbounded rows'), rules[7]);
  for (const rule of [
    /operationType: "action" on the exact operation path unless its inputSchema was already returned/,
    /complete user-supplied path does not establish body keys/,
    /If the user has not approved the effect, remain on discovery and reads/,
    /Do not send a write just to let the server reject it/,
    /require an exact capability match in the requested environment/,
    /do not substitute a similar capability, invent a result, or delegate an open-ended goal as a workaround/,
    /Offer discovered alternatives only as choices, not automatic replacements/,
    /Record-level access is not customization permission/,
    /A saved view, record update or different app artifact is not a substitute for an unavailable schema change/,
    /Report a locked or managed restriction only when the actual diagnostic establishes it/,
  ]) assert.match(actions, rule);
  const loadedActions = plain(Object.values(load('businessapps-actions').contents).join('\n'));
  for (const rule of [
    /Never replay an ambiguous write/,
    /Execute the confirmed action once and inspect nested and operation-specific results/,
    /202 means accepted\/pending/,
    /Explicit denial stops without tool\/path\/strategy\/plugin bypass/,
  ]) assert.match(loadedActions, rule);
});

test('Business Applications keeps mixed evidence and app-specific query boundaries', () => {
  const business = plain(read('references/business-applications.md'));
  const rules = [
    /Retain relevant results from other workloads for mixed requests/,
    /Keep Graph and Business Applications in separate fetch calls/,
    /No matching path does not mean Business Applications is disabled/,
    /Find an unknown resource or a skill for a task \| search_paths/,
    /Query Dataverse data \| do_action on the supported \/businessapps\/environments\/\{environmentId\}\/query path/,
    /Other business workloads use their advertised query operations, not this Dataverse SQL recipe/,
    /For an app-specific request, prefer its advertised operations/,
    /A listed app table does not establish record access/,
    /If record operations are absent, follow the app's returned guidance/,
    /do not substitute environment table access or SQL to bypass that limitation/,
  ];
  for (const rule of rules) assert.match(business, rule);
  assert.doesNotMatch(business.replace('Retain relevant results', 'Discard relevant results'), rules[0]);
  assert.doesNotMatch(business.replace('does not establish record access', 'establishes record access'), rules[7]);
  assert.doesNotMatch(business.replace('do not substitute environment table access', 'substitute environment table access'),
    rules[9]);
  assert.match(read('references/business-applications.md'),
    /Before batching, read \[fetch limits\]\(fetch-work-iq\.md#batches-paging-and-host-caps\)/);
});

test('Business Applications retains app-level custom and table-level operation contracts', () => {
  const business = plain(read('references/business-applications.md'));
  const rules = [
    /App operations come only from get_schema; use only operation names it returns/,
    /They omit \/records\/ and exist at two levels/,
    /Table-level \(built-in record operations\): \.\.\.\/apps\/\{appName\}\/tables\/\{tableName\}\/operations\/\{operationName\}/,
    /view, read, prepare_create, submit_create, prepare_update, submit_update, prepare_delete, or submit_delete/,
    /App-level \(custom operations a maker added to the app, not tied to a table\): \.\.\.\/apps\/\{appName\}\/operations\/\{operationName\}, listed by get_schema on the app path/,
    /Send operation inputs in jsonBody; use the exact operation's inputSchema, requesting it with get_schema when missing/,
    /never construct an app operation from an environment record path/,
  ];
  for (const rule of rules) {
    assert.match(business, rule);
    assert.doesNotMatch(business.replace(rule, ''), rule);
  }
  assert.doesNotMatch(business.replace('They omit /records/', 'They include /records/'), rules[1]);
  assert.doesNotMatch(business.replace('.../apps/{appName}/operations/{operationName}',
    '.../apps/{appName}/tables/{tableName}/operations/{operationName}'), rules[4]);
});

test('shared action and recovery guidance keep Business Applications discovery read-only', () => {
  for (const file of ['do-action-work-iq.md', 'troubleshooting.md']) {
    const body = plain(read(`references/${file}`));
    const rule = /Business Applications discovery uses search_paths, not do_action/;
    assert.match(body, rule);
    assert.doesNotMatch(body.replace('search_paths, not do_action', 'do_action, not search_paths'), rule);
    assert.doesNotMatch(body, /Business Applications discovery do not require mutation/);
  }
});

test('unrelated workload routes do not load Business Applications guidance', () => {
  for (const route of ['semantic-context', 'retrieval-follow-up', 'delegation',
    'mail-read', 'mail-actions', 'calendar-read', 'calendar-actions', 'teams-read',
    'teams-actions', 'files-download', 'files-actions', 'planner-read', 'planner-actions']) {
    assert.ok(!load(route).files.some(file => file.includes('business-applications')), route);
  }
});
