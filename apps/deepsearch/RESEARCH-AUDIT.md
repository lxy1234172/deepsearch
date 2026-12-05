# DeepSearch 项目审查

审查基线为课程仓库 `main`，DSH 根包版本为 `0.2.3-alpha.2`。本地与已获取的 `origin/main` 同步，工作树初始干净。

| 层 | 基线实现与完成度 |
| --- | --- |
| 启动与插件 | `apps/cli` 通过 Cordis 按 profile 和 overlay 加载服务。`deepsearch` 叠加 `dsh-base` 和 `dsh-headless`，`paper.patch.yml` 配置研究角色提示、项目 Skills、子 Agent 深度和文献库工具。 |
| LeadAgent | README 中的 Lead 对应 DSH 根 Agent。任务理解、计划拆解、委派和报告由 `paper-import` 指导模型执行。课程目录未定义独立 LeadAgent 类、研究状态机或强制检查点。 |
| 专业 Agent | `paper-search`、`paper-summary`、`paper-analysis`、`paper-relations` 是同一 DSH 运行时中按名字和 Skill 指导的子 Agent。Skill 要求先搜索，再并行汇总、分析和关系抽取。通用 workflow/PTC 存在，课程路径按 Skill 委派，完成通知回到根 Agent。 |
| 审查 | 在 `paper-import` 中是 Lead 的引用方向复核。上游有可选的跨 Harness 子 Agent provider 及实验性的工具审批 auto-review，DeepSearch overlay 未挂载它们。当前 refs 未找到已接入的跨 Harness 论文审查或长时研究 Skill。 |
| 工具与文献 | `library/plugin.mjs` 使用注册表和工具参数校验，按角色限制写入。Markdown 文献库按规范 ID 和别名归并，IPC 回执用于统计真实写入。报告与对话 JSON 独立保存。 |
| 状态与日志 | DSH 持久化 JSONL Session，包含工具调用、结果、步骤和子 Agent 事件。Headless 可以用 `--session-id` 恢复同一根 Session。应用桥接此前每轮启动一次进程，普通追问只传最近三轮报告片段。 |
| UI 和人机交互 | 原生 AppKit 工作台支持主题、对话、流式文本、阶段提示、停止、文献库和引用图。阶段提示通过子 Agent 名称推断。上游 Web/SDK 有结构化问答能力，课程 headless 桥接没有答复通路，停止后也没有研究检查点可恢复。 |
| 反馈 | 上游有通用产品反馈和设置。课程对话、library 事实与报告之间没有结构化研究反馈、相似任务匹配或复用效果记录。 |

`README.md` 与 `README.zh.md` 描述课程产品及上游使用方式。`AGENTS.md`、`docs/architecture.md`、`docs/testing.md` 和 `docs/development.md` 规定插件扩展、Session 持久化和构建测试约定。部署通过 `pnpm run build:deepsearch` 构建 macOS AppKit/WebKit 应用并打包 DSH。CI 主要覆盖上游 monorepo。

已有两处容易混淆的职责。Lead 和关系子 Agent 都检查引用方向，关系子 Agent 负责提取证据，Lead 负责输出前复核。DSH Session 与课程对话都保留文本，前者可恢复执行，后者服务于工作台显示和轻量追问。本次保留两者的职责。

基线先运行 `node --test apps/deepsearch/library/store.test.mjs apps/deepsearch/mac/tests/research-context.test.mjs`。原 runner 追问测试通过，文献库测试在加载阶段报告 `@deepseek-ai/dsh-atomic-write` 缺失。初始环境没有 Node、pnpm 或工作区依赖，随后按仓库版本安装工具。构建依赖就绪后，从原始提交解包重跑文献库、追问和 Markdown 查看器测试，10 项通过。另运行 DSH headless、子 Agent 工具和结构化问答的现有 12 个测试文件，333 项通过。Linux 无法运行原生 AppKit/WebKit 构建和签名。

## 最小集成方案

在论文 overlay 中注册根 Agent 检查点工具，向同一 Lead 返回可解释策略，并通过现有子 Agent 服务取得本地独立结构化审查。使用现有 `concludeTurn()` 和 `--session-id` 在人工检查点之间切换 turn。现有文献库继续保存文献事实，研究状态、确认卡、人工答复和经验效果存放在应用侧持久化文件。Mac 工作台使用现有 JSONL bridge 流式展示进度并提交答复。集成保持 DSH Agent loop、通用工具机制和四个论文角色。
