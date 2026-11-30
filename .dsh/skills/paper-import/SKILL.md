---
name: paper-import
description: Coordinate paper search, content summaries, research analysis, and author and citation relations for a research query or supplied files.
---

# Paper research coordination

Use the standard agent and subagent tools available in this session. Ask for a local sample path or a research query if neither is supplied. Read supplied files using available tools and use the library tools for persistence. Preserve source paths and identifiers, and report unreadable inputs.

When the task includes a past transcript for a follow-up, resolve paper references using the report order and answer the current question. Use the identified papers and their sources directly for focused questions. Delegate only the research needed for the current question, passing the relevant paper identifiers and evidence. Use the full workflow below when the user asks for a fresh literature search or import.

## Full research workflow

Spawn a fresh agent named `paper-search` with a self-contained task. Explicitly request loading the `paper-search` skill, provide the query and any local paths, and ask for the canonical IDs, sources, evidence, and write receipts for the selected papers. Wait for its results before starting dependent work.

Once papers are selected, spawn `paper-summary`, `paper-analysis`, and `paper-relations` concurrently. Each task must explicitly request its namesake skill and include the user's objective, source restrictions, search results, and canonical paper IDs. Ask `paper-summary` to save a source-grounded content summary per paper, `paper-analysis` to save findings relevant to the research question, and `paper-relations` to save supported edges. Wait for all three reports before synthesizing results, and identify failed or incomplete work. For a demo, record each actual child report and its status. If delegation or required access is unavailable, identify the missing stage in the report.

Check each citation direction against the child report and its original reference excerpt. Represent citations as `citing_id cites cited_id`; display arrows only as `引用方 → 被引方`, using stable paper IDs at both endpoints.

Return a self-contained research report with a paper list, a content summary and its source coverage for each paper, contributions relevant to the research question, shared-author and citation relations, and unresolved gaps. Cite source links or local paths. If a completion notice arrives after an earlier response, provide the complete final results again. Use actual library receipts to report new records, reused records, and write failures.
