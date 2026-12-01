# DeepSearch

[English](README.md) | 中文

## 项目介绍

DeepSearch 是一款原生 macOS 文献研究应用。你可以按研究主题提问、阅读附有来源的 Markdown 报告，并在本地文献库中回看结果。这个课程项目基于 DeepSeek Harness，应用内置 Node.js 运行时。

点击主题旁的 **＋** 可打开空白对话。草稿、问题和报告保存在本机，点击主题下的旧对话即可继续。在线研究需要 DeepSeek 凭据，也可以按次选择使用已有的 DSH 凭据。

## 示例 · LLM 幻觉

> 请检索「llm幻觉」的代表性论文，说明每篇论文的主要贡献。

内置报告来自一次已完成的在线检索。它覆盖 10 篇论文、27 条引用关系和 3 对共同作者关系，并记录了资料范围、局限和入库回执。[阅读完整 Markdown 报告](apps/deepsearch/mac/samples/llm-hallucination.md)。

在应用中选择 **离线样例 → LLM 幻觉研究报告**。应用会打开 **llm幻觉** 主题，无需联网或模型凭据。

![DeepSearch 中的 LLM 幻觉报告，展示 Markdown 标题和论文表格](apps/deepsearch/media/llm-hallucination-report.png)

## Agent 协作架构

主 Agent 先委派论文筛选，取得规范论文 ID、来源和证据，再并行启动内容总结、主题分析和关系抽取三个子 Agent。汇合后，主 Agent 复核引用方向，并结合文献库写入回执生成报告。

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

[研究技能](.dsh/skills/paper-import/SKILL.md)定义协作流程。[运行入口](apps/deepsearch/run.mjs)向 macOS 界面实时推送进度，并记录已经确认的文献库写入结果。

工作台支持自适应研究检查点、独立审查和人工确认后在同一 Session 继续。[设计、验证与演示](apps/deepsearch/research/GUIDE.md)。

## 功能截图

### 连续追问

拿到论文列表后，在同一对话中问 **「详细讲讲第二篇论文」**，DeepSearch 会按前一份报告里的顺序定位论文。每次追问会附上当前对话最近最多三轮研究的问题和报告片段。重新打开已保存的对话也可以接着问。点击 **＋** 可从空白对话开始。

![连续追问示例：根据上一份报告的顺序，将「第二篇论文」关联到 LLM-Check](apps/deepsearch/media/multi-turn-research.svg)

### 对话命令

在对话输入框输入命令并发送。以下命令在本机运行。

| 命令 | 结果 |
| --- | --- |
| `/clear` | 清空当前对话。其他对话和文献库仍可使用。 |
| `/summary` | 显示当前主题已保存的论文总结。主题未收录论文时，查询全部文献库。 |
| `/stats` | 显示文献库论文总数、当前主题收录数，以及引用和共同作者关系的总数。 |
| `/visualize` | 打开引用图，显示有向引用关系，可勾选显示共同作者关系。主题未收录论文时，打开全部文献库的引用图。 |

![DeepSearch 执行 /stats 命令后，在对话中显示论文和关系数量](apps/deepsearch/media/slash-stats.jpg)

### 文献库

可在当前项目和全部文献之间切换，按标题、作者或 ID 搜索，再打开论文查看来源、总结和资料范围。论文元数据、总结、分析和关系以 Markdown 保存在 `~/Library/Application Support/DeepSearch/library`。

![本地文献库中的 LLM 幻觉综述、来源链接和内容总结](apps/deepsearch/media/paper-library.jpg)

### 引用图

实线箭头由引用方指向被引方。勾选「共同作者」可显示虚线连线。支持拖动节点、平移和缩放。连线附有证据时，可悬停查看。

![包含有向引用和共同作者虚线的引用图](apps/deepsearch/media/citation-graph.jpg)

### 按作者查询

点击**按作者查询**，输入作者全名或部分姓名，再选择一篇论文查看详情。查询使用本地文献库。

![按 Ethan Perez 查询的论文结果和其中一篇论文的详情](apps/deepsearch/media/author-search.jpg)

## 在 macOS 上构建和运行

安装 Xcode 命令行工具、pnpm 和满足 [package.json](package.json) 版本要求的官方独立 Node.js 发行版。保留该发行版附带的 LICENSE。如果 PATH 中的 Node 来自其他发行版，用 `DEEPSEARCH_NODE` 指向独立发行版的可执行文件。

```sh
pnpm install
pnpm run build:deepsearch
```

在 Finder 中打开 `dist/DeepSearch.app`。可打开内置报告离线试用。要发起在线研究，可在 `~/Library/Application Support/DeepSearch/runtime/.env` 中设置 `DEEPSEEK_API_KEY`，或在发送问题前勾选**使用 DSH 密钥**。

-----

<a id="upstream-reference"></a>

## 上游文档 · DeepSeek Harness（DSH）

DeepSeek Harness（`dsh`）是由 [DeepSeek AI](https://deepseek.com) 开发的开源 agent harness（智能体框架）。

它构建于**一切皆插件**的架构之上，由 [Cordis](https://github.com/cordiverse/cordis) 驱动，其设计参见论文 [_A Programming Paradigm for Spatiotemporal Composability_](https://arxiv.org/abs/2608.25512)。

文档：[https://deepseek-harness.github.io/deepseek-harness/](https://deepseek-harness.github.io/deepseek-harness/)

## 开发者预览

DeepSeek Harness 处于 _开发者预览_ 阶段，正在快速迭代。**未来将出现破坏兼容性的变更。**

运行本项目前，请阅读[安全说明](SAFETY.zh.md)。

<a id="run"></a>

## 运行

### 通过 `npm` 运行

安装 `Node.js`，然后运行：

```sh
npx @deepseek-ai/dsh web
```

该命令默认会在 `http://127.0.0.1:3080` 启动 Web UI，本机启动时还会用默认浏览器打开页面。通过 SSH 启动时只打印宿主机 URL，因为本地转发地址由 SSH 客户端或编辑器持有。传入 `--no-open` 可仅运行服务器而不打开浏览器。详见 [Web UI 指南](docs/user/guide/index.zh.md)。

<a id="run-from-source"></a>

### 从源码运行

如需从仓库源码运行：

```sh
git clone https://github.com/deepseek-ai/deepseek-harness.git
cd deepseek-harness
pnpm install
pnpm run build
pnpm dsh web
```

`pnpm run build` 会准备仓库产物。`pnpm dsh web` 会直接使用这些已构建产物，不会重新构建。

## 社区与支持

- 通过 [GitHub Discussions](https://github.com/deepseek-ai/deepseek-harness/discussions) 提交反馈或 bug 报告。
- 为你的插件仓库添加 [`dsh-plugin`](https://github.com/topics/dsh-plugin) 话题，便于被发现。
- 欢迎加入 DeepSeek Harness 企微群！扫描下方二维码填写入群问卷，小助手会定期发送入群邀请。

<table>
  <thead>
    <tr>
      <th align="center">入群问卷</th>
      <th align="center">微信公众号</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <td align="center"><a href="https://trtgsjkv6r.feishu.cn/share/base/form/shrcnIt5twSVdLGD52KJBckGCgg"><img src="https://cdn.deepseek.com/harness/readme/community-wecom-survey.png" alt="DeepSeek Harness 入群问卷二维码" width="180" height="180"></a></td>
      <td align="center"><img src="https://cdn.deepseek.com/harness/readme/community-wechat-official-account.png" alt="DeepSeek Harness 团队微信公众号二维码" width="180" height="180"></td>
    </tr>
  </tbody>
</table>

## 参与贡献

参见 [CONTRIBUTING.md](CONTRIBUTING.zh.md)。

## 开发

请先阅读[开发指南](docs/development.zh.md)与[架构文档](docs/architecture.zh.md)。

`pnpm run dev:web` 会在一个终端里完成构建、启动，并在源码修改时重建 client bundle；`make help` 列出 Web 与 Desktop 对应的 Make target。完整表格见开发指南的「应用命令」一节。

面向 agent：请遵循 [AGENTS.md](AGENTS.md)。

## 引用

```bibtex
@misc{deepseek-harness2026,
  title={DeepSeek Harness: Everything is a Plugin},
  author={DeepSeek-AI},
  year={2026},
  publisher={GitHub},
  howpublished={\url{https://github.com/deepseek-ai/deepseek-harness}},
}
```

## 许可证

[MIT](LICENSE)

第三方依赖及其许可证见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
