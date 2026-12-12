# Targeted workflow index

Read only the selected route and its `Required before use` links before
the relevant call. These recipes cannot relax source restrictions, confirmation
or denial stops. Links elsewhere are conditional help, not mandatory bulk loads.


## Routes

| Route | Intent | Read |
| --- | --- | --- |
| setup | Account, catalog or setup | [setup-work-iq.md](setup-work-iq.md) |
| people | Directory, contacts or profile | [people-work-iq.md](people-work-iq.md) |
| cross-domain | Exact multi-domain sequence | [cross-domain-work-iq.md](cross-domain-work-iq.md) |
| connectors | Connected-system evidence, full records or confirmed writes | [Connectors](connectors-work-iq.md) |

## Tool mechanics

Read the relevant tool guide for an unfamiliar contract or an explicit mechanics
request, rather than loading every guide:

| Tool | Guide |
| --- | --- |
| fetch | [Entity reads](fetch-work-iq.md) |
| call_function | [Functions and delta](call-function-work-iq.md) |
| fetch_blob | [Binary content](fetch-blob-work-iq.md) |
| search_paths | [Path discovery](search-paths-work-iq.md) |
| get_schema | [Operation schemas](get-schema-work-iq.md) |
| do_action | [Actions](do-action-work-iq.md) |
| create_entity | [Create](create-entity-work-iq.md) |
| update_entity | [Update](update-entity-work-iq.md) |
| delete_entity | [Delete](delete-entity-work-iq.md) |

Known recipes do not require redundant discovery. This index does not replace
the domain leaf, required write confirmation, source limits or denial stops.

Connector semantics use `copilot` retrieval, even inside one named system.
Full records, field-filtered lists, counts and writes use `search_paths`,
`get_schema`, then `call_function` reads or confirmed `do_action` writes.
Connector operations have no known paths; the discovery exception above never
skips their path and schema prerequisites.
