---
name: paper-search
description: Find and identify papers from a research query or user-provided local samples and report traceable sources.
---

# Paper search

Read the supplied local paths and extract available title, authors, year, DOI, URL, abstract, and references. Match each candidate against the query and explain inclusion; exclude unrelated distractors. For an offline sample, use only the supplied local files and do not supplement with network results. For an online query, use available public search or metadata tools when accessible. Follow relevant source links to verify identifiers and distinguish different versions; do not invent metadata. Deduplicate by DOI or another reliable identifier, falling back to title and authors with uncertainty marked.

For source selection, read [source guide](source-guide.md).

For each selected paper call `library_save_paper` with `{id?: string, title, authors: string[], year?: string, source, aliases?: string[]}`. Use a verified DOI, arXiv, ACL, or OpenAlex identifier for `id` when available; prefer the `acl:N19-1423` format for ACL identifiers. Omit `id` when the metadata has no recognized stable identifier; the library returns a stable title/author fallback. Never invent IDs such as P1 or use arbitrary BibTeX keys. Pass all other visible, verified identifiers from the source consistently in `aliases`; do not use titles as aliases. Set `source` to the traceable source URL or local path. Return the canonical ID from each tool response to the coordinator, along with the actual save receipt or failure. On repeat runs call the tool again and report its result; do not infer success.

Report each paper's available metadata, source URL or local path, and evidence sufficient for analysis and relation extraction. State query scope, inaccessible sources, missing fields, and any truncation.
