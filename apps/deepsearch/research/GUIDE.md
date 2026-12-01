# DeepSearch 自适应研究与人工确认

本模块接在课程项目的 `deepsearch` profile 上。范围制定、专业 Agent 委派、资料写入和报告仍由原来的 DSH 根 Agent 及论文 Skills 负责。仓库基线、已有能力和集成取舍见 [项目审查](../RESEARCH-AUDIT.md) 和 [协作层独立审查](COLLABORATION-REVIEW.md)。

## 自主权分配

自主权级别描述当前动作由谁决定，`action` 描述下一步做什么。同一任务可以先以 L1 补证，再以 L2 或 L3 处理证据仍无法解决的选择。每个检查点记下决定依据和当前级别。

| 级别 | 执行与授权 |
| --- | --- |
| L0 自主执行 | 低影响、可以回退、当前所需证据充分，且没有需通知的局限。继续常规工作。 |
| L1 自主执行并通知 | 自动补证、返工、说明局限或执行可回退的已授权决定。桥接向现有工作台发状态通知，研究记录保留原因。无法安全继续时以 L1 通知停止。 |
| L2 提案并等待确认 | 影响明显且回退需要返工、高影响但可回退、补救后仍有分歧，或有待确认的可选取舍。用户可以批准推荐项、选其他候选、修改或要求补证。 |
| L3 由人工做关键决定 | 范围、重大方向、资源或关键假设由人决定。不可逆决定及高影响且回退成本大的决定也进入 L3。面板要求明确选择操作和候选。仅要求补证会保留关键选择的待决状态。 |

控制器依次验证独立审查的严重阻塞、恢复预算、人工反馈及当前证据，再对有权推进的方案分配级别。Lead 报告影响、回退、覆盖和具体后果。控制器从规范化来源计算独立来源数，使用独立审查输出的支持、有保留或反对立场。反对意见可以触发返工，仍有争议时进入人工确认。证据覆盖不足优先补证，关键目标或实验条件必须由人补充。审查发现未修复的重大问题时，仍需重规划。该规则使用结构化观察和可追踪的政策条件。

## 决策与独立审查

Lead 调用 `research_checkpoint` 提交范围、证据和综合三个阶段的结构化事实。每次提交包含目标类型、问题、建议、风险标记、当前证据、候选方案和推荐理由。`assessment` 包含 `kind`、`impact`、`reversibility`、`coverage` 和后果说明 `consequence`。候选项可提供 `benefit`、`risk`、`evidenceIds`。证据 ID 必须出现在本次检查点。控制器根据已确认阶段限制委派及最终报告提交。进度来自 DSH 子 Agent 调用和成功结束事件。审查由一个新的 DSH Spawn 子 Agent 在单独 Session 中执行，使用同一已配置模型。其输入为原始问题、当前证据和拟报告主张，通过 `structured_output` 返回严重程度、独立立场和具体发现。审查子 Agent 只允许提交结构化结果。审查 Session ID 会写入检查点以便关联原生 DSH 日志。

| 动作 | 触发条件与执行 |
| --- | --- |
| `CONTINUE` | 当前阶段条件满足。常规检索、元数据或有明确来源的窄范围追问可自主执行。 |
| `GATHER_EVIDENCE` | 独立证据不足或互相冲突，或首次无法读全文。按问题给出扩展索引、变量核对或查找替代全文的策略。 |
| `REPLAN` | 独立审查发现可修正问题、审查结果不可用，或 Lead 重提用户已拒绝的方案。保存已有证据并调整计划。 |
| `REQUEST_HUMAN` | 范围歧义、重大方向变化、资源未确认或关键假设待决定时直接询问。有限补证后仍有缺口或冲突时升级。用户明确保存的历史偏好只影响类似任务的可选取舍。 |
| `STOP` | 独立审查判断本任务无法可靠继续、重规划预算耗尽或总自动恢复预算耗尽。保留阶段结果与理由。 |

证据门槛按稳定 ID 和等价来源排重。窄范围问题至少一份独立来源，其他类型至少两份。来源覆盖和冲突由结构化观察与独立审查判断。PDF 替代来源尝试一次后，允许明确标注摘要覆盖。冲突自动补证一次，证据不足最多两次，审查重规划最多两次。系统不用模型自报概率驱动决策。

## 暂停和恢复

确认卡与检查点原子写入应用侧 SQLite。工具使用 DSH 的 `concludeTurn()` 结束当前 turn，并收尾仍在运行的子 Agent。桥接程序等待 DSH 刷盘并报告暂停。用户提交后，桥接程序用 `--session-id` 开启同一根 Session 的下一 turn，Lead 从原有工具结果和子 Agent 通知继续。在恢复期间，桥接对同一任务执行串行写入。旧卡和重复答复会被拒绝。故障后可查询任务状态，对拥有可用 Session 的未完成任务重试，应用会继续使用已保存的反馈。拒绝与修改须记录理由。检查点通过前，修改或拒绝后的 Lead 使用 `revision.number` 关联答复，并用 `revision.summary` 说明实际调整。重复提交被拒方案、未应用修改或使用错误候选都会触发返工。进一步调研需要新增独立来源，或明确记录在既有来源上的覆盖改进。

接受只授权用户所选的候选。审批重新核对原问题、方案和候选内容、风险、当前证据、审查严重程度、独立立场和问题类别。实质变化需要再确认。用户主动停止属于终止。

每个研究任务同时保留原生 DSH Session 与应用研究日志。桥接仅在综合检查点通过、该工具结果已确认且随后生成报告时接受最终报告。普通的新问题仍沿用原工作台的最近报告片段，新任务会有独立的 Session 和研究 ID。

## 反馈与经验

SQLite 保存任务问题、主题、检查点原始建议和证据、审查及理由、用户选择与说明，以及后续检查是否通过。记录位于 `DEEPSEARCH_DATA_DIR/research/research.sqlite`。文献事实继续存放在原文献库，用户反馈按项目决定和显式偏好保存在研究日志。后续提示只接收固定的修正策略或当前任务自己的已保存回复。

候选经验来自最近 100 个已结算任务。只有完成的任务能提供可复用正例。系统要求主题和查询至少两个共有词且 Jaccard 相似度不低于 0.45，再检查目标类型、决策类别、阶段、影响和可逆性。最多取六条历史任务。偏好必须有已解决的答复与后续通过检查点。相似任务中的净咨询偏好至少两票时，可选取舍交给人工确认。净自主偏好至少两票时，仅在可回退、有充分当前证据且没有异议的可选取舍中允许自主并通知。

修复经验要求可观察的改进，例如新增独立证据、来源覆盖更新，或改写方案并通过独立审查。只改标记或继续执行不会产生修复经验。证据、冲突与全文检索经验可在同一决策类别的范围阶段提前提供。若后续同类检查点记录到复发，对应来源的策略会从检索结果中剔除。系统记录接受、授权、后续通过、复发和未能判定等效果，历史资料只用于协作策略。

## JSONL 接口

工作台继续向 `node apps/deepsearch/run.mjs` 的 stdin 提交单个 JSON 对象。正常输出逐行发送。所有本地接口均面向同一数据目录。

| 请求 `mode` | 输入 | 输出 |
| --- | --- | --- |
| `search` | `query`，可选 `topic`、`history`、UUID 格式 `taskId`、`useDshCredential` | `research` 快照、`status` 和 `text`，随后为 `paused`、`stopped`、`final`、`final_incomplete` 或 `error`。 |
| `research-status` | `taskId` | `research-status`，包含当前阶段、阻塞编号、完成任务、决策记录、经验效果和是否可重试。 |
| `research-respond` | `taskId` 和 `response` | 继续原 Session，输出与 `search` 同类事件。 |
| `research-retry` | `taskId` | 对未完成且有 Session 的任务重试。 |
| `research-history` | `taskId` | 依顺序读取检查点、答复和任务结果事件。 |

`response.number` 必须是当前待确认编号。`action` 取 `accept`、`reject`、`modify` 或 `research`。接受需传候选项 ID `option`，修改需传 `text`。新确认卡的拒绝与修改还需提供 `reason`。可选 `preference` 取 `consult` 或 `autonomous`。

`research_checkpoint` 的 `action` 保留已有值。新增 `autonomy`，包含 `level`、决策类别、影响、可逆性、独立来源数、覆盖、审查分歧、具体后果及应用的偏好。`research`、`research-status` 和 `research-history` 随检查点传递这些字段。L1 另外发出已有格式的 `status` 通知。后续检查点用 `feedbackResolution` 关联已应用的人工回复，结束事件列出仍未落实的回复编号。旧 SQLite 内容继续可读，缺少新字段的记录显示原有判断，未经后续检查点验证的旧偏好不参与投票。

## 构建、运行和演示

使用 Xcode 命令行工具、仓库规定的 pnpm，以及带 `LICENSE` 的官方独立 Node.js 发行版。让 `PATH` 中的 `node` 指向该发行版，或用 `DEEPSEARCH_NODE` 指定打包用的可执行文件。运行无密钥集成测试时也使用官方 Node，确保 macOS 可以加载所需的原生依赖。

```sh
pnpm install --frozen-lockfile
pnpm run build:deepsearch
open dist/DeepSearch.app
```

`build:deepsearch` 在 Git 工作区沿用正常的提交标识。在没有 `.git` 的源码包中，未指定 `DSH_CLIENT_COMMIT_HASH` 时用 `0000000` 表示无提交信息。可以显式传入 7 到 40 位十六进制的归档标识。

在「离线样例」中选择「LLM 幻觉研究报告」可无密钥检查报告、表格和来源链接。若要隔离验收数据，用 `open -n -a "$PWD/dist/DeepSearch.app" --env "DEEPSEARCH_DATA_DIR=/absolute/path/to/acceptance-data"` 启动，重开时复用同一路径。在线研究读取应用数据目录下 `runtime/.env` 的 DeepSeek 配置，也可以勾选「使用 DSH 密钥」。

1. 在新对话提交明确范围的书目整理，例如只查公开预印本的标题、作者和 DOI。通过「研究记录」确认每个阶段及最终审查。
2. 提交涉及未确定决策的问题，例如「帮我决定做医学文本还是通用文本的幻觉研究，实验数据和预算还没确定」。打开「待确认」，检查证据、候选方案及推荐理由。
3. 选择拒绝并说明原因，或选择修改并填入范围与资源。提交后继续原任务，打开「研究记录」对比前后建议。
4. 可另开终端查询 `research-status` 与 `research-history`，用快照的 Session ID 对照 DSH 日志。

跨平台运行无密钥的策略、桥接和集成测试。策略评测不要求构建 DSH。集成测试用真实 profile 和真实工具，LLM 切换为本地确定性适配器。 从无 `.git` 的源码包运行时，将下方构建命令替换为 `DSH_CLIENT_COMMIT_HASH=0000000 pnpm run build:artifacts`。

```sh
node --test apps/deepsearch/mac/tests/build.test.mjs apps/deepsearch/research/tests/autonomy.test.mjs
node apps/deepsearch/research/evaluate.mjs
pnpm run build:artifacts
node --test apps/deepsearch/research/tests/profile.test.mjs
```

三组对照的分母和结果见 [评测记录](EVALUATION.md)，打包和原生界面结果见 [macOS 实机验收](EVALUATION.md#macos-实机验收)。

## 待补充的验收

独立审查目前使用隔离的本地子 Agent。课程成员可在提供目标 Harness、授权和结构化输出适配后，通过已有 DSH subagent provider 接线。

用真实 DeepSeek 检索时，抽核 DOI 或 arXiv 链接、题名与资料覆盖。在「研究记录」对照人工修改前后的范围，检查最终报告落实修改并附有独立审查意见。

## 文件索引

| 改动 | 文件 |
| --- | --- |
| 新增控制器、经验匹配、持久化和 Cordis 插件 | [autonomy.mjs](autonomy.mjs)、[experience.mjs](experience.mjs)、[store.mjs](store.mjs)、[plugin.mjs](plugin.mjs) |
| 新增原生确认与历史面板 | [ResearchDecision.swift](../mac/ResearchDecision.swift) |
| 新增评测、配置和测试 | [evaluate.mjs](evaluate.mjs)、[autonomy.test.mjs](tests/autonomy.test.mjs)、[profile.test.mjs](tests/profile.test.mjs)、[fixtures.mjs](tests/fixtures.mjs)、[mock-model.mjs](tests/mock-model.mjs)、[mock-model.patch.yml](tests/mock-model.patch.yml) |
| 修改研究入口、组装和 Lead 指令 | [run.mjs](../run.mjs)、[paper.patch.yml](../paper.patch.yml)、[paper-import Skill](../../../.dsh/skills/paper-import/SKILL.md) |
| 修改工作台、会话、打包和兼容测试 | [DeepSearch.swift](../mac/DeepSearch.swift)、[ResearchWorkspace.swift](../mac/ResearchWorkspace.swift)、[ResearchTopics.swift](../mac/ResearchTopics.swift)、[MarkdownTranscript.swift](../mac/MarkdownTranscript.swift)、[LibrarySupport.swift](../mac/LibrarySupport.swift)、[build.sh](../mac/build.sh)、[build.test.mjs](../mac/tests/build.test.mjs)、[research-context.test.mjs](../mac/tests/research-context.test.mjs) |
| 新增交付文档并更新首页入口 | [审查](../RESEARCH-AUDIT.md)、[协作审查](COLLABORATION-REVIEW.md)、本指南、[评测](EVALUATION.md)、[README](../../../README.md)、[README 中文版](../../../README.zh.md)、[配对记录](../../../README.i18n.yaml) |
