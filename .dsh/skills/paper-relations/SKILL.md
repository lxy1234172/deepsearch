---
name: paper-relations
description: Extract evidence-backed coauthor and citation relations among identified papers and authors.
---

# Paper relations

Use the supplied paper list and source paths or links. Extract authorship from reliable metadata or the paper itself, and citations from reference lists or accessible public metadata. Identify each paper by DOI or other stable identifier where available. Record a `paperA — shared_author(name) — paperB` relation only when both distinct papers list the same identified author, with evidence for both authorships; record directed citations from citing paper to cited paper only when a source supports the link. Disambiguate names where evidence allows and mark uncertain matches.

Represent every citation as `citing_id cites cited_id`; when displaying an arrow use only `引用方 → 被引方`, with stable paper IDs at both endpoints. Include the original reference excerpt supporting each citation so the coordinator can check its direction.

Call `library_find_papers` to compare the confirmed current selection with relevant earlier stored papers when available; its paginated result contains `papers`, `total`, and optional `nextOffset`. Follow pages as needed. Do not infer citations from shared authors. Use canonical library IDs for both endpoints, never invented IDs or arbitrary BibTeX keys. Call `library_save_relations` with `{relations: [{kind: "shared_author" | "cites", from, to, author?, evidence}]}` for supported edges only. Include source references and, for citations, the original reference excerpt in evidence. For citations `from` is the citing paper and `to` is the cited paper. Call it with an empty `relations` list if no edges are supported. Report the actual receipt or failure, including on repeated runs.

Return concise shared-author and citation edge lists, each with its supporting paper and source location or URL. State scope, missing reference lists, inaccessible sources, and uncertain identities. An absent edge is not evidence that no relation exists.
