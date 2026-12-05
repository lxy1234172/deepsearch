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

## Research checkpoints

When `research_checkpoint` is available, use it as part of this workflow. Call it by itself and act on the returned action before making dependent calls. Provide concrete options for human decisions. Include the question, proposal, recommended option and rationale. Use flags for scope ambiguity, key assumptions, unconfirmed experimental resources, major direction changes, insufficient evidence, source conflicts and inaccessible PDFs. Use `assessment` to report decision kind, concrete impact, reversibility, coverage, and consequences. At scope, adequate coverage can come from a well-specified user request. Compare candidate benefits, risks, and supporting current evidence IDs. Describe the specific work at this checkpoint, including the effect of being wrong. Never ask the user in ordinary assistant text when the checkpoint can present a decision.

1. Submit `scope` before delegating or assuming a research direction. Use `focused` only for a named paper or narrow follow-up, `metadata` for bibliographic tasks, and `experiment` for experiment design.
2. After initial search or verification, submit `evidence` before dependent analysis. Supply stable paper IDs with source URLs or absolute local paths and a concrete source excerpt or finding. Widen search, compare experimental conditions, or try an alternate full-text source when instructed. Routine metadata and focused tasks only need relevant work.
3. After analysis, submit `synthesis` with the concrete claims intended for the report, citations, and caveats. An independent child reviews the supplied material. After a `REPLAN`, revise the plan and resubmit the relevant checkpoints. After a `GATHER_EVIDENCE`, collect evidence and resubmit. Write the final answer only after `synthesis` returns `CONTINUE`. Use the reviewed claims and limitations in that answer.
4. `REQUEST_HUMAN` and `STOP` end this DSH turn. On a later resume, treat the saved user answer as a task decision. Retain prior tool results and verified sources. Use `send_message` to give new work to an existing specialist and `wait_agent` to wait for results. After rejection or modification, submit `revision.number` with the saved checkpoint number and `revision.summary` with the concrete change. A research request calls for additional verified material before resubmission. For a critical decision, retain the user-selected option and recheck current evidence and audit stance before execution. Clarify or supply missing conditions through the related checkpoint before reporting. Never turn a user preference or an unverified user assertion into a library fact.
