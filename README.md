# DeepSearch

English | [中文](README.zh.md)

## Project overview

DeepSearch is a native macOS app for literature research. Ask a question in a topic, read a sourced Markdown report, and use the local paper library to revisit results. This course project runs on DeepSeek Harness and bundles its Node.js runtime.

Click **＋** next to a topic to open a blank conversation. Drafts, questions, and reports are saved on your Mac. Select an earlier conversation under the topic to resume it. Live research uses a DeepSeek credential. You can opt in to use an existing DSH credential for a request.

## Example · LLM hallucinations

> Find representative papers on LLM hallucinations and explain each paper’s main contribution.

The bundled report comes from a completed online search. It covers 10 papers, 27 citation links, and three shared-author pairs, with source coverage, limitations, and library receipts. [Read the complete Markdown report](apps/deepsearch/mac/samples/llm-hallucination.md).

In the app, choose **离线样例 → LLM 幻觉研究报告** (Offline samples → LLM hallucination research report). This opens the **llm幻觉** topic without a network connection or model credentials.

![DeepSearch showing the LLM hallucination report with Markdown headings and a paper table](apps/deepsearch/media/llm-hallucination-report.png)

## Agent collaboration

The main agent delegates paper selection first and receives canonical paper IDs, sources, and evidence. It then starts the summary, analysis, and relations agents in parallel. After those agents return, the main agent checks citation direction and synthesizes the report using the library receipts.

```mermaid
flowchart TB
    UI["macOS · 研究工作台 / Research workspace"] --> MAIN["DSH deepsearch · 主 Agent / Lead agent"]
    MAIN --> SEARCH["paper-search · 检索 / Search"]
    SEARCH --> IDS["论文 ID 与来源 / Paper IDs and sources"]
    IDS --> SUMMARY["paper-summary · 内容总结 / Summary"]
    IDS --> ANALYSIS["paper-analysis · 主题贡献 / Contribution"]
    IDS --> RELATIONS["paper-relations · 引用与共同作者 / Relations"]
    SUMMARY --> REPORT["主 Agent · 复核与汇总 / Review and synthesis"]
    ANALYSIS --> REPORT
    RELATIONS --> REPORT
    SEARCH -.-> LIB["本地文献库 / Local library"]
    SUMMARY -.-> LIB
    ANALYSIS -.-> LIB
    RELATIONS -.-> LIB
    LIB -->|回执 / Receipts| REPORT
    REPORT -->|Markdown| UI
```

The [research skill](.dsh/skills/paper-import/SKILL.md) defines the workflow. The [runner](apps/deepsearch/run.mjs) streams progress back to macOS and records confirmed library writes.

The workbench supports adaptive research checkpoints, a separate review agent, and same-session continuation after a user decision. [Design, verification, and demo in Chinese](apps/deepsearch/research/GUIDE.md).

## Feature gallery

### Follow-up research

After receiving a paper list, ask **“Explain the second paper in more detail”** in the same conversation. DeepSearch uses the paper order in the previous report to resolve the reference. Each follow-up includes the questions and report excerpts from up to three recent research turns in the selected conversation. You can reopen a saved conversation and pick up where you left off. Click **＋** to start with an empty conversation history.

![An example follow-up that refers to LLM-Check as the second paper in the previous report](apps/deepsearch/media/multi-turn-research.svg)

### Slash commands

Type a command in the conversation composer and send it. These commands run locally.

| Command | Result |
| --- | --- |
| `/clear` | Clears the selected conversation. Other conversations and the paper library stay available. |
| `/summary` | Shows saved paper summaries for the current topic. If the topic has no papers, it searches the full library. |
| `/stats` | Reports the library’s paper total, the current topic’s paper count, and the totals for citations and shared-author links. |
| `/visualize` | Opens the citation graph with directed citations and optional shared-author links. If the topic has no papers, it opens the full library graph. |

![DeepSearch displaying the paper and relationship counts returned by the /stats command](apps/deepsearch/media/slash-stats.jpg)

### Paper library

Switch between the current topic and the full library. Search by title, author, or ID, then select a paper to read its source, summary, and source coverage. The library stores paper metadata, summaries, analyses, and relations in Markdown under `~/Library/Application Support/DeepSearch/library`.

![Local paper library with a selected LLM hallucination survey, source link, and summary](apps/deepsearch/media/paper-library.jpg)

### Citation graph

Solid arrows point from the citing paper to the cited paper. Turn on shared authors to display dashed links. Drag nodes and pan or zoom to explore the network. Hover over a link to read its evidence when available.

![Citation graph with directed citations and dashed shared-author links](apps/deepsearch/media/citation-graph.jpg)

### Search by author

Choose **按作者查询** (Search by author), enter an author’s name or part of it, and select a result to open its details. The lookup uses the local paper library.

![Author search results for Ethan Perez and details of a matching paper](apps/deepsearch/media/author-search.jpg)

## Build and run on macOS

Install Xcode command-line tools, pnpm, and the official standalone Node.js distribution listed in [package.json](package.json). Keep Node's LICENSE in the distribution and set `DEEPSEARCH_NODE` to its executable if that distribution differs from the Node on PATH.

```sh
pnpm install
pnpm run build:deepsearch
```

Open `dist/DeepSearch.app` in Finder. Open the bundled report to try the app offline. To start live research, set `DEEPSEEK_API_KEY` in `~/Library/Application Support/DeepSearch/runtime/.env` or opt in with **使用 DSH 密钥** (Use DSH key) before sending a question.

-----

<a id="upstream-reference"></a>

## Upstream documentation · DeepSeek Harness (DSH)

DeepSeek Harness (`dsh`) is an open-source agent harness developed by [DeepSeek AI](https://deepseek.com).

It is built on an **everything-is-a-plugin** architecture and powered by [Cordis](https://github.com/cordiverse/cordis), whose design is described in [_A Programming Paradigm for Spatiotemporal Composability_](https://arxiv.org/abs/2608.25512).

Documentation: [https://deepseek-harness.github.io/deepseek-harness/](https://deepseek-harness.github.io/deepseek-harness/)

## Developer preview

DeepSeek Harness is in _developer preview_ and iterating rapidly. **THERE WILL BE COMPATIBILITY-BREAKING CHANGES.**

Review the [safety notice](SAFETY.md) before running the project.

## Run

### Run from `npm`

Install `Node.js`, then run:

```sh
npx @deepseek-ai/dsh web
```

The command starts the Web UI at `http://127.0.0.1:3080` by default and opens it in the default browser for a local launch. An SSH launch only prints the host URL because the SSH client or editor owns the local forwarded address. Pass `--no-open` to run the server without opening a browser. See [Web UI guide](docs/user/guide/index.md).

### Run from source

To run from a repository checkout:

```sh
git clone https://github.com/deepseek-ai/deepseek-harness.git
cd deepseek-harness
pnpm install
pnpm run build
pnpm dsh web
```

`pnpm run build` prepares the repository artifacts. `pnpm dsh web` uses those built artifacts without rebuilding.

## Community and support

- Submit feedback or bug reports through [GitHub Discussions](https://github.com/deepseek-ai/deepseek-harness/discussions).
- Add the [`dsh-plugin`](https://github.com/topics/dsh-plugin) topic to your plugin repository for discoverability.
- Join <a href="https://discord.gg/4MrtZUhpxg">DeepSeek Harness Discord community</a>.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## Development

Start with the [development guide](docs/development.md) and [architecture documentation](docs/architecture.md).

`pnpm run dev:web` builds, serves, and rebuilds client bundles on source edits in one terminal, and `make help` lists the matching Make targets for Web and Desktop; the guide's application commands section owns the full table.

For agents, follow [AGENTS.md](AGENTS.md).

## Citation

```bibtex
@misc{deepseek-harness2026,
  title={DeepSeek Harness: Everything is a Plugin},
  author={DeepSeek-AI},
  year={2026},
  publisher={GitHub},
  howpublished={\url{https://github.com/deepseek-ai/deepseek-harness}},
}
```

## License

[MIT](LICENSE)

Third-party dependencies and their licenses are disclosed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
