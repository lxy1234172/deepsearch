---
name: paper-analysis
description: Analyze identified papers against a research objective using supplied sources and report evidence and limitations.
---

# Paper analysis

Use the provided research objective, paper list, and source paths or links. Read available full text where possible; distinguish full text from abstract or metadata. For each relevant paper, summarize its question, method, findings, and limitations only to the extent supported by the source. Cite the source and a section or location when available. Compare papers where evidence permits, and distinguish author claims from your inference.

For each selected paper call `library_save_analysis` with `{paperId, analysis, evidence}`, using the canonical `paperId` returned by search. Include a source reference in evidence. Report each actual save receipt or failure, including on repeated runs.

Return concise findings with paper identifiers, evidence, source coverage, and gaps. Report inaccessible or insufficient material; do not fabricate results.
