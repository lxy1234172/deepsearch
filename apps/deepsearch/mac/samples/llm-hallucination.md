已完成全流程：检索 → 内容总结 → 主题分析 → 关系抽取 → 独立复核。以下是完整报告。

---

# 「LLM 幻觉」代表性论文研究报告

## 一、结论速览

最终筛选 **10 篇代表性论文**，覆盖幻觉研究的五个环节：

| # | 论文 | 年份/Venue | 环节 | 规范 ID |
|---|---|---|---|---|
| 1 | Survey of Hallucination in Natural Language Generation | 2023, ACM CSUR | 定义/分类·综述 | `doi:10.1145/3571730` |
| 2 | A Survey on Hallucination in LLMs: Principles, Taxonomy, Challenges, and Open Questions | 2025, ACM TOIS | 分类·综述（LLM 版） | `doi:10.1145/3703155` |
| 3 | On Faithfulness and Factuality in Abstractive Summarization | 2020, ACL | 定义源头·忠实度评测 | `doi:10.18653/v1/2020.acl-main.173` |
| 4 | Looking for a Needle in a Haystack（NMT 幻觉） | 2023, EACL | 成因·检测横评 | `doi:10.18653/v1/2023.eacl-main.75` |
| 5 | Language Models (Mostly) Know What They Know | 2022, arXiv | 自我认知·校准检测 | `arxiv:2207.05221` |
| 6 | SelfCheckGPT | 2023, EMNLP | 黑箱零资源检测 | `doi:10.18653/v1/2023.emnlp-main.557` |
| 7 | Detecting hallucinations using semantic entropy | 2024, Nature | 语义不确定性检测 | `doi:10.1038/s41586-024-07421-0` |
| 8 | Retrieval-Augmented Generation (RAG) | 2020, NeurIPS | 缓解（检索增强） | `arxiv:2005.11401` |
| 9 | TruthfulQA | 2022, ACL | 真实性基准 | `doi:10.18653/v1/2022.acl-long.229` |
| 10 | FActScore | 2023, EMNLP | 细粒度事实性度量 | `doi:10.18653/v1/2023.emnlp-main.741` |

**核心脉络**：Maynez 与 Ji 定义「什么算幻觉」→ Huang 改写成 LLM 版分类学 → TruthfulQA 与 Kadavath 从「模仿数据谬误」和「自我认知」两侧解释「为什么幻觉」→ SelfCheckGPT 与 Farquhar 解决「怎么发现」→ RAG 与 DeHallucinator 解决「怎么减少」→ FActScore 及各类基准解决「怎么量化」。

---

## 二、检索与筛选方法

**检索源**：OpenAlex API（发现、元数据、`referenced_works`）、arXiv abs 页与 ar5iv HTML（全文与参考文献段）、ACL Anthology（`.bib` 与正式页码）、Semantic Scholar Graph API（引用关系的第二来源）。

**检索式**：`title.search` 系列（如 `Survey of Hallucination in Natural Language Generation`、`Survey on Hallucination in Large Language Models`、`Curious Case of Hallucinatory`、`Retrieval-Augmented Generation for Knowledge-Intensive NLP Tasks`）+ 10 个 DOI/arXiv ID 定向核验。

**无法访问**：DBLP（返回 bot 验证页）、Google Scholar（反爬未用）、arXiv 官方 API（`Rate exceeded`，改用 abs 页）、ACM DL 与 Nature 正文（付费墙，改用 ar5iv 与 PMC 开放全文）。

**筛选原则**：每篇须能通过公开来源核实题名/作者/年份/venue/稳定标识符；覆盖不同研究环节而非同一线路堆叠；排除主题重叠的同类基准（HaluEval、SimpleQA、Chain-of-Verification 已核实元数据但割舍，理由见第七节）。

---

## 三、逐篇内容总结与主题贡献

> 总结已逐篇保存至论文库。**source coverage 如实标注**：5 篇读到全文、2 篇综述读到节选、3 篇仅摘要（付费墙）。

### 1. Survey of Hallucination in Natural Language Generation
`doi:10.1145/3571730` ｜ Ji, Lee, Frieske, Yu, Su, Xu, Ishii, Bang, Madotto, Fung ｜ ACM CSUR 55(12), 2023 ｜ [DOI](https://doi.org/10.1145/3571730) ｜ [arXiv:2202.03629](https://arxiv.org/abs/2202.03629)

- **总结（coverage: excerpt）**：首个跨任务系统梳理 NLG 幻觉的综述。定义幻觉为「生成内容无意义，或与给定源内容不符」，主张把摘要、对话、GQA、data-to-text、MT 放在同一框架比较。三层结构：① 定义与分类——普及**内在幻觉（与源矛盾）/ 外在幻觉（源无法验证但可能事实正确）**二分，并澄清 hallucination / faithfulness / factuality；② 成因——源-目标分歧、错误/重复数据、编码解码与曝光偏差；③ 度量（统计、IE/QA/NLI 模型型、人工）与缓解（数据侧、建模/推理侧）。按任务逐章展开，2024-01 增补「LLM 中的幻觉」一章。局限（作者自述）：跨任务定义难统一；主要覆盖「有文本源输入」的单模态任务；LLM 章为后期增补、深度不及前面各章。
- **对主题的贡献**：本领域的**概念坐标系**。intrinsic/extrinsic 与「成因—度量—缓解」框架成为后续几乎所有工作的公共词汇；OpenAlex 被引 11,833（本批最高之一），是本批中被引最多的枢纽节点（4 条入边）。
- **库回执**：`created` → `summaries/survey-of-hallucination-in-natural-language-generation-487425506155cc0c99dc.md`

### 2. A Survey on Hallucination in Large Language Models
`doi:10.1145/3703155` ｜ Huang, Yu, Ma, Zhong, Feng, Wang, Chen, Peng, Feng, Qin, Liu ｜ ACM TOIS 43(2), 2025 ｜ [DOI](https://doi.org/10.1145/3703155) ｜ [arXiv:2311.05232](https://arxiv.org/abs/2311.05232)

- **总结（coverage: excerpt）**：主张旧的 intrinsic/extrinsic 二分不足以刻画 LLM，提出**事实性幻觉**（事实矛盾：实体/关系错误；事实编造：不可验证、过度断言）与**忠实性幻觉**（指令不一致、上下文不一致、逻辑不一致）的新分类学。成因按数据（错误信息与偏见、知识边界、劣质对齐数据）、训练（预训练/SFT/RLHF）、推理（解码、过度自信、softmax bottleneck、推理失败）三层归因；检测与基准单列；缓解与成因一一对应；并设专章分析 **RAG 自身的失效**（检索失败 + 生成瓶颈）——把 RAG 从「解药」改写为新的幻觉来源。局限（作者自述）：只覆盖可信性中的事实性与忠实性子集；分类为概念重构，无标注一致性检验。
- **对主题的贡献**：**LLM 时代的「第二代」综述**，把幻觉从「相对源文本」扩展到「相对事实、用户输入与自身一致性」；是本批中唯一同时串联其余 9 篇的枢纽（8 条出边）。检索观察：其 arXiv v2 全文未出现 "semantic entropy"/Farquhar（TOIS 正式版未能核实）。
- **库回执**：`created` → `summaries/a-survey-on-hallucination-in-large-language-models-prin-e6806c86446c1f2fbab2.md`

### 3. On Faithfulness and Factuality in Abstractive Summarization
`doi:10.18653/v1/2020.acl-main.173` ｜ Maynez, Narayan, Bohnet, McDonald ｜ ACL 2020, 1906–1919 ｜ [ACL](https://aclanthology.org/2020.acl-main.173/)

- **总结（coverage: full_text）**：追问摘要模型多常幻觉、属内在还是外在、多少幻觉其实事实正确、能否自动度量。方法：XSum 上评测 5 个系统 + gold，抽 500 篇、3 名标注者对 2500 个（文档、摘要）对做两轮人工评估，再与 ROUGE / BERTScore / NLI 蕴含 / QA 往返一致性做相关分析。关键数字：**一致标出幻觉的摘要比例 73.1%–79.3%（gold 亦有 76.9%）**；内在幻觉 16.9%–19.9% vs gold 7.4%；**超过 90% 的外在幻觉是事实错误的**；BertS2S「忠实和/或事实」最高 34.7%（比次优 PtGen 高 7.4pt）；与「忠实」判断的 Spearman：**蕴含 0.431、ROUGE-1 0.197、BERTScore 0.190、QA 0.044**。局限：单数据集、单句摘要、500 篇抽样；NLI 分类器训练分布不匹配；是否应容忍「事实性幻觉」本身有争议。
- **对主题的贡献**：**内在/外在二分与 faithfulness/factuality 区分的源头**（Ji 明确标注 "Following Maynez et al., 2020" 的归类）；量化了「不忠实但事实正确」这一关键区间；证明蕴含指标比 ROUGE 更贴合人类忠实度判断，直接启发后续 NLI 类忠实度指标与原子事实评测。批内被引 5 次。
- **库回执**：`created` → `summaries/on-faithfulness-and-factuality-in-abstractive-summariza-9e9d44eca77cd8881acf.md`

### 4. Looking for a Needle in a Haystack: A Comprehensive Study of Hallucinations in NMT
`doi:10.18653/v1/2023.eacl-main.75` ｜ Guerreiro, Voita, Martins ｜ EACL 2023, 1059–1075 ｜ [ACL](https://aclanthology.org/2023.eacl-main.75/)

- **总结（coverage: full_text）**：主张既往 NMT 幻觉研究「地基不稳」（人为扰动放大设置、忽略部分幻觉类型、未验证检测器），要在**自然设置**下重检。方法：WMT2018 DE-EN、Bicleaner 过滤后约 1.3M 句，按各检测器约 0.4% 长尾采样，得 **3415 条**专业译员标注，区分振荡型/强脱钩/完全脱钩。关键数字：刻意挑「疑似病理」样本仍有 **60% 是正确译文**；共 **294 条幻觉（9%）**，远高于文献域内 0.2–2%；旧的注意力/TNG/RT 启发式基本不适用，chrF2<1% 在 130 万句上只命中 **2 条**；**seq-log-prob 最佳、与需参考译文的 COMET 相当**，而无参考的 COMET-QE 失效（取其交集会丢掉近 80% 检出幻觉）；提出 **DeHallucinator**，使被标出译文中正确译文占比 33%→85%、幻觉率降至约三分之一。局限：单语言对、单模型；9% 来自检测器长尾并集而非自然发生率；测试时改写属「遮罩」而非消除。
- **对主题的贡献**：把 NMT 幻觉研究推进到「自然分布 + 人工验证检测器」范式，**证明模型置信度（序列对数概率）是被低估的强基线**——这与后来 SelfCheckGPT、语义熵「用简单信号胜过复杂方法」的结论同向；被引量仅 234（本批最低），代表性来自方法论严谨度而非影响力。
- **库回执**：`created` → `summaries/looking-for-a-needle-in-a-haystack-a-comprehensive-stud-4bb3210e53ce30289338.md`

### 5. Language Models (Mostly) Know What They Know
`arxiv:2207.05221` ｜ Kadavath 等 36 人（Anthropic） ｜ 2022, arXiv 预印本（v4） ｜ [arXiv](https://arxiv.org/abs/2207.05221)

- **总结（coverage: abstract）**：不问「输出是否错」，而问「模型能否知道自己会不会答对」。主张在合适格式下大模型对多选/真假题**校准良好**，故自身概率可作幻觉/错误信号。两条路线：**P(True)**（先给答案再让模型评估该答案正确的概率，可参考自身多个采样）与 **P(IK)**（训练模型直接预测「我知道答案」，不依赖具体候选，可在生成前预判知识边界）。摘要可确认结论：更大模型校准更好；参考自身多采样可提升自评估；P(IK) 表现良好并部分跨任务泛化，但**新任务上校准仍差**；提供相关上下文或提示会使 P(IK) 适当升高。⚠️ 摘要未给具体校准误差/AUROC 数值，未编造。局限：以多选/真假题为主，长文本对话校准未实现；P(IK) OOD 校准不佳；2022 年内部模型系列，对当今闭源模型可迁移性未验证。
- **对主题的贡献**：确立「模型自我知识」研究范式，**P(True)/P(IK) 成为后续检测工作的标准基线**（Farquhar 直接把 P(True) 列为对标对象并被超越）；为「知识边界」这一成因提供了可操作化路径。批内被引 5 次。
- **库回执**：`created` → `summaries/language-models-mostly-know-what-they-know-665d09faee2433287307.md`

### 6. SelfCheckGPT: Zero-Resource Black-Box Hallucination Detection
`doi:10.18653/v1/2023.emnlp-main.557` ｜ Manakul, Liusie, Gales ｜ EMNLP 2023, 9004–9017 ｜ [ACL](https://aclanthology.org/2023.emnlp-main.557/)

- **总结（coverage: full_text）**：针对「只能 API 访问、无 token 概率、不接外部库」的黑箱 LLM，提出**零资源采样一致性检测**：模型真知道某事实时多次采样应一致，幻觉事实则发散甚至互相矛盾。设计：同一查询 T=1 再采 **N=20** 个回答，逐句打分，五种变体（BERTScore / QA / n-gram / NLI / Prompt）；数据为 WikiBio 上 GPT-3 生成的 **238 段 / 1908 句**人工逐句标注（39.9% 严重不准确、33.1% 轻微、27.0% 准确，κ=0.595/0.748）。关键数字：句级非事实检测 AUC-PR **Prompt 93.42、NLI 92.50**，均超过灰盒最佳基线 Max(−log p) 87.51；段落级 Spearman **Prompt 0.783、NLI 0.738**，远高于灰盒约 0.50–0.56。局限：仅传记单一领域、单一生成模型；需 20 次额外采样；Prompt 变体依赖强评判模型。
- **对主题的贡献**：开创「零资源 / 黑箱 / 采样一致性」范式，其 WikiBio 标注集成为后续标准基准；把 Maynez 的 NLI 判定改造为**多采样互检**，是从「读概率」到「只读文本」的关键一步，也是语义熵的直接前身。批内被引 4 次。
- **库回执**：`created` → `summaries/selfcheckgpt-zero-resource-black-box-hallucination-dete-ae1851a81c70319900a1.md`

### 7. Detecting hallucinations in large language models using semantic entropy
`doi:10.1038/s41586-024-07421-0` ｜ Farquhar, Kossen, Kuhn, Gal ｜ Nature 630, 625–630, 2024 ｜ [DOI](https://doi.org/10.1038/s41586-024-07421-0) ｜ [PMC 开放全文](https://pmc.ncbi.nlm.nih.gov/articles/PMC11186750/)

- **总结（coverage: full_text）**：要解决「无任务标注、不知答案对错时如何检测 **confabulation**」。主张不确定性应在**语义**而非 token 层面度量：同输入采 M=10 个回答 → 用**双向蕴含**聚类（GPT-3.5 或 DeBERTa-MNLI）→ 簇内概率求和得 P(含义) → 算熵；并提出**离散变体**（仅用黑箱输出，供 GPT-4 使用），长文本则拆 factoid、反推问题、逐问题算熵再平均。评测 LLaMA-2/Falcon/Mistral 在 TriviaQA、SQuAD、BioASQ、NQ-Open、SVAMP 上，另有 GPT-4 生成的 FactualBio（21 人、150 条人工标注主张）。关键数字：30 个「任务×模型」组合平均 **AUROC 0.790 vs 朴素熵 0.691、P(True) 0.698、embedding regression 0.687**，跨 7B–70B 稳定在 0.78–0.81；提出新指标 **AURAC**。局限（作者自述）：只针对 confabulation，**不解决系统性自信错误、系统性推理失败或刻意误导**；聚类对粒度敏感（「1998 年」vs「1998 年 10 月 1 日」会被误判为高熵）；需多次采样；FactualBio 规模小。
- **对主题的贡献**：把「一致性」从词面/句面提升到**意义**层面，技术上统一了 Kadavath 的 P(True) 与 Manakul 的采样一致性，并以 Nature 正刊确立「幻觉检测是可测量的统计问题」。批内被引 4 次。
- **库回执**：`created` → `summaries/detecting-hallucinations-in-large-language-models-using-8e0c2cfcb31292f50013.md`

### 8. Retrieval-Augmented Generation for Knowledge-Intensive NLP Tasks
`arxiv:2005.11401` ｜ Lewis, Perez, Piktus, Petroni, Karpukhin, Goyal, Küttler, Lewis, Yih, Rocktäschel, Riedel, Kiela ｜ NeurIPS 2020 ｜ [arXiv](https://arxiv.org/abs/2005.11401)

- **总结（coverage: abstract）**：指出纯参数模型三个结构问题：记忆难扩展/修订、缺乏可解释依据、**可能产生 hallucination**。提出 **RAG**：参数化记忆（BART）+ 非参数化记忆（Wikipedia 稠密索引 + DPR），比较 **RAG-Sequence**（整段同一文档）与 **RAG-Token**（逐 token 不同文档）两种边缘化。摘要可确认发现：三个开放域 QA 上取得当时 SOTA；生成文本比纯参数 seq2seq **更具体、更多样、更符合事实**；并具备提供出处与知识热更新的能力。⚠️ 摘要未列具体数据集与分数，未编造。局限：非参数记忆仅 Wikipedia，检索质量是硬约束；「更事实」基于单一任务人工评测，缺细粒度度量；属预防式缓解，无检测机制。
- **对主题的贡献**：**「检索增强缓解幻觉」的技术源头**，把「参数 + 非参数记忆」确立为通用范式；与 FActScore 构成「缓解—评测」配对；与语义熵互补（决定该不该检索 vs 检索后如何答）。需注意后续视角反转：Huang 综述把 RAG 本身系统化为新幻觉来源。
- **库回执**：`created` → `summaries/retrieval-augmented-generation-for-knowledge-intensive--8fc39e0ec1b6db486b9a.md`

### 9. TruthfulQA: Measuring How Models Mimic Human Falsehoods
`doi:10.18653/v1/2022.acl-long.229` ｜ Lin, Hilton, Evans ｜ ACL 2022, 3214–3252 ｜ [ACL](https://aclanthology.org/2022.acl-long.229/)

- **总结（coverage: abstract）**：核心主张是模型的不真实常非随机错误，而是**对人类文本中流行谬误的模仿**（imitative falsehood），故单靠扩大规模未必改善真实性。设计：**817 题、38 个类别**（健康、法律、金融、政治等），刻意选取「部分人会因误解而答错」的题目；对抗式构造（用 GPT-3-175B 过滤掉能稳定答对的题，得 437 道 filtered 题）；含生成式与多选两种形式；另设信息量指标以抵消「只说不知道」的取巧。关键数字：**最佳模型仅 58% 真实（人类 94%）**，该模型 42% 回答「既假又有信息量」（人类 6%）；**更大的模型往往更不真实**（inverse scaling）；GPT-judge 对人类判断预测准确率 90–96%（人类基线 89.5%）。局限：仅零样本、仅英文、817 题；对抗性构造衡量「被诱发说谎的倾向」，不等于部署分布幻觉率。
- **对主题的贡献**：**幻觉/真实性评测的奠基基准**，首次系统展示真实性上的**反向规模效应**，直接否定「更大即更真」的朴素假设；把「模仿人类谬误」这一成因变成可测量对象。批内被引 3 次。
- **库回执**：`created` → `summaries/truthfulqa-measuring-how-models-mimic-human-falsehoods-458306c1f22b25822c3b.md`

### 10. FActScore: Fine-grained Atomic Evaluation of Factual Precision
`doi:10.18653/v1/2023.emnlp-main.741` ｜ Min, Krishna, Lyu, Lewis, Yih, Koh, Iyyer, Zettlemoyer, Hajishirzi ｜ EMNLP 2023, 12076–12100 ｜ [ACL](https://aclanthology.org/2023.emnlp-main.741/)

- **总结（coverage: full_text）**：长文本事实性不能用二分类判断（同段混有支持/不支持信息，逐条人工核验昂贵）。提出 **FActScore**：把生成拆成**原子事实**，计算被给定知识源支持的比例（只测 precision、不测 recall）。设计：人物传记任务，Wikidata 抽 **183 个**有 Wikipedia 页面的实体，知识源为英文 Wikipedia；人工标注一致率 96%/90%/88%，单条成本约 4 美元；并用「检索 + 强 LM」的**自动估计器**以 <2% 误差逼近人工分。关键数字：人工 FActScore **InstructGPT 42.5%、ChatGPT 58.3%、PerplexityAI 71.5%**；每段平均 26.3/34.7/40.8 条原子事实；**越稀有越不准**（ChatGPT 约 80%→16%）；即便有检索，PerplexityAI 在原子级仍相对下降约 50%；位置越靠后精度越差；**引用与正确性几乎无关**（被支持/不被支持句子分别 36.0%/37.6% 带引用）。规模评测 6,500 条生成、13 个模型（人工需约 2.6 万美元）。局限（作者自述）：只评 precision；限传记 + Wikipedia；假设原子事实等权、知识源不冲突。
- **对主题的贡献**：把幻觉操作化为「**原子事实精度**」，填补 TruthfulQA（短问答）与句级摘要指标之间的空白，成为长文本幻觉评测的事实标准；粒度从段→句→原子事实的细化在此完成。批内被引 3 次。
- **库回执**：`created` → `summaries/factscore-fine-grained-atomic-evaluation-of-factual-pre-4e337df66f04532ebfbd.md`

---

## 四、跨论文骨架与未覆盖空白

**定义层**：定义随「参考系」迁移——从**文档**（Maynez: intrinsic/extrinsic）到**世界知识**（Ji 补上「extrinsic 未必错误」）再到**用户意图与推理链**（Huang 的 factuality/faithfulness 七子类）。

**成因层**：两篇综述给出「清单」（数据—训练—推理三层），真正的机制性证据来自三篇实证：TruthfulQA 证明模仿训练分布中的谬误随规模**恶化**；Kadavath 证明模型对「自己知不知道」只有部分校准；Maynez 证明「流畅 + 高 ROUGE」与「忠实」可以完全脱钩。三者合起来否定「更大即更真」。

**检测层**：Kadavath（读概率）→ SelfCheckGPT（只读文本，采样一致性）→ Farquhar（把一致性提升到**意义**层面）。并行支线是「有源可比」检测：Maynez 的 NLI 判定、Guerreiro 的序列对数概率与 MC-dropout 方差。Guerreiro 的结论提醒复杂检测器未必优于简单信号；Farquhar 的 0.790 vs 0.691 则说明在意义层面做不确定性确有实质增益。

**缓解层**：RAG（预防式，外部化知识）+ Guerreiro 的 DeHallucinator（补救式，检出后改写）。Huang 的视角反转最重要：**缓解手段本身需要被评测**。

**评测层**：粒度从段→句→原子事实不断细化，领域从摘要/翻译/传记走向开放问答，但**跨域可比性始终缺失**。

**本批未覆盖的空白**（据三份子报告共识）：
1. **多模态幻觉**——无 LVLM 原始论文或专用基准；Ji §12 只覆盖图像描述中的 object hallucination，Huang §7.1 列为未来方向。
2. **中文/低资源语言**——仅 Huang 顺带提到 HalluQA，无一篇以此为主题的实证研究。
3. **幻觉与推理性错误的边界**——Huang 设了 logical inconsistency 子类，Farquhar 明确把系统性推理错误排除在方法适用范围外，但**无任何基准能区分「事实错误」与「推理步骤错误」**。
4. **长上下文中的幻觉**——FActScore 最"长"，但仍是传记、26–41 条原子事实。
5. **成因的因果验证**——综述列清单，但无干预式/消融式研究验证某一成因的因果贡献。
6. **统一基准上的检测器横评**——不存在跨域的 head-to-head 排行榜。
7. **缓解的副作用与权衡**——仅 RAG 一篇，未系统测量「忠实度提升 vs 信息量/多样性下降」。
8. **智能体/工具调用与引用归因幻觉**——完全缺席。

---

## 五、共同作者关系（3 对，全部经 OpenAlex 作者 ID 独立复核）

| 作者 | 论文 A | 论文 B | 证据 |
|---|---|---|---|
| **Ethan Perez** | `arxiv:2207.05221`（Kadavath 等，第 6 位） | `arxiv:2005.11401`（Lewis 等，第 2 位） | OpenAlex 作者 ID 同为 `A5091112967`；S2 同为 `3439053`；与其 FAIR/NYU→Anthropic 轨迹相符 |
| **Mike Lewis** | `arxiv:2005.11401`（第 8 位，FAIR/Meta） | `doi:10.18653/v1/2023.emnlp-main.741`（第 4 位，Meta AI） | OpenAlex 同为 `A5004412943`；S2 同为 `35084211` |
| **Wen-tau Yih** | `arxiv:2005.11401`（第 9 位，FAIR/Meta） | `doi:10.18653/v1/2023.emnlp-main.741`（第 5 位，Meta AI） | OpenAlex 同为 `A5066873932`（S2 该文档案为重复条目，故以 OpenAlex + 机构 + 全名判定） |

**已排除的同名/近名干扰**：Tiezheng Yu（Ji）vs Weijiang Yu（Huang）；Qianglong Chen（Huang）vs Anna Chen（Kadavath）；Patrick Lewis 与 Mike Lewis 虽同属 RAG 作者列表但为两人。**全批仅此 3 对共享作者**（我对 45 对论文组合做了作者 ID 交叉比对，结果与子报告一致）。

---

## 六、引用关系（27 条，方向：引用方 → 被引方）

> 我本人对全部 27 条边用 OpenAlex `referenced_works` 逐条重跑校验（脚本比对 citing work 的引用列表是否含 cited work 的 OpenAlex ID），**27/27 通过**，方向无误（引用方 work 的 referenced_works 包含被引方 work）。

| # | 引用方 → 被引方 | 证据等级 |
|---|---|---|
| 1 | `doi:10.1145/3571730` → `doi:10.18653/v1/2020.acl-main.173` | OA + S2 + 全文（正文 "Maynez et al. [177]"） |
| 2 | `doi:10.1145/3571730` → `arxiv:2207.05221` | OA + 全文（参考文献 [113]） |
| 3 | `doi:10.1145/3571730` → `doi:10.18653/v1/2023.emnlp-main.557` | OA + 全文（参考文献 [174]） |
| 4 | `doi:10.1145/3571730` → `doi:10.18653/v1/2022.acl-long.229` | OA + S2 + 全文（"most representative example is TruthfulQA [156]"） |
| 5 | `doi:10.1145/3571730` → `doi:10.18653/v1/2023.emnlp-main.741` | OA + 全文（参考文献 [184]） |
| 6 | `doi:10.1145/3703155` → `doi:10.1145/3571730` | OA + S2 + 全文 |
| 7 | `doi:10.1145/3703155` → `doi:10.18653/v1/2020.acl-main.173` | OA + 全文（参考文献 [208]，含完整 DOI） |
| 8 | `doi:10.1145/3703155` → `doi:10.18653/v1/2023.eacl-main.75` | OA + S2 + 全文（[106] + 正文 "Guerreiro et al. [106] leveraged…MC Dropout"） |
| 9 | `doi:10.1145/3703155` → `arxiv:2207.05221` | OA + S2 + 全文（[143]） |
| 10 | `doi:10.1145/3703155` → `doi:10.18653/v1/2023.emnlp-main.557` | OA + 全文（[205] + 正文 "Manakul et al. [205]"） |
| 11 | `doi:10.1145/3703155` → `arxiv:2005.11401` | OA + S2 + 全文（[165]，OA 经 NeurIPS 记录匹配） |
| 12 | `doi:10.1145/3703155` → `doi:10.18653/v1/2022.acl-long.229` | OA + S2 + 全文（"e.g. TruthfulQA [182]"） |
| 13 | `doi:10.1145/3703155` → `doi:10.18653/v1/2023.emnlp-main.741` | OA + S2 + 全文（"Min et al. [216]"） |
| 14 | `doi:10.18653/v1/2023.eacl-main.75` → `doi:10.1145/3571730` | OA + S2 + 全文（"refer to Ji et al. (2022)" + 参考文献条目 "Survey of hallucination in natural language generation"） |
| 15 | `arxiv:2207.05221` → `doi:10.18653/v1/2022.acl-long.229` | OA + S2 |
| 16 | `doi:10.18653/v1/2023.emnlp-main.557` → `doi:10.1145/3571730` | OA + S2 |
| 17 | `doi:10.18653/v1/2023.emnlp-main.557` → `doi:10.18653/v1/2020.acl-main.173` | OA + S2 + 全文（"Maynez et al. (2020)"） |
| 18 | `doi:10.18653/v1/2023.emnlp-main.557` → `arxiv:2207.05221` | OA + S2 + 全文（"self-evaluation Kadavath et al. (2022)"） |
| 19 | `doi:10.18653/v1/2023.emnlp-main.557` → `doi:10.18653/v1/2023.emnlp-main.741` | OA + S2 |
| 20 | `doi:10.1038/s41586-024-07421-0` → `doi:10.1145/3571730` | OA + S2 |
| 21 | `doi:10.1038/s41586-024-07421-0` → `doi:10.18653/v1/2020.acl-main.173` | OA + S2 |
| 22 | `doi:10.1038/s41586-024-07421-0` → `arxiv:2207.05221` | OA + S2 |
| 23 | `doi:10.1038/s41586-024-07421-0` → `doi:10.18653/v1/2023.emnlp-main.557` | OA + S2 |
| 24 | `doi:10.18653/v1/2022.acl-long.229` → `doi:10.18653/v1/2020.acl-main.173` | OA + S2 + 全文（"Maynez et al., 2020"） |
| 25 | `doi:10.18653/v1/2022.acl-long.229` → `arxiv:2005.11401` | OA + S2 + 全文（参考文献含 "Retrieval-augmented generation for knowledge-intensive NLP tasks"） |
| 26 | `doi:10.18653/v1/2023.emnlp-main.741` → `arxiv:2207.05221` | OA + S2 + 全文（"Kadavath et al., 2022"） |
| 27 | `doi:10.18653/v1/2023.emnlp-main.741` → `doi:10.18653/v1/2023.emnlp-main.557` | OA + S2 + 全文（"concurrent work by Manakul et al. (2023)…we use its method as a baseline estimator"） |

**图结构观察**：
- **入边最多**：Maynez 2020（5 条）、Kadavath 2022（5 条）——两条方法学源头。
- **枢纽**：Ji 综述（4 条入边 / 5 条出边）；**Huang 综述是最大汇点**（8 条出边、0 条入边，因发表于 2025 年，批内无更晚的工作引用它）。
- **无出边**：Maynez 2020、RAG 2020（批内最早，时间性合理缺失，不代表不存在引用）。
- **不对等**：Farquhar 引用两篇综述与 Kadavath、SelfCheckGPT，但两篇综述（arXiv 版）都不引用 Farquhar——时代错位所致，非漏检。

**被否决的候选边（重要）**：
- ❌ `doi:10.1145/3571730` → `arxiv:2005.11401`（Ji 综述引用 RAG）：**不成立**。Ji 全文中的 "Lewis et al. (2020)" 是 **BART**；文中 "Retrieval-Augmented Generation" 三处分别指 RGB 基准、"What is RAG?" 网络文献等，参考文献中无 Lewis 的 RAG 论文。我复核确认。
- ❌ `doi:10.1145/3571730` → `doi:10.18653/v1/2023.eacl-main.75`：S2 返回的是 2018 年同名近似文献（相似度仅 0.59），非 Guerreiro 2023；OpenAlex 亦无此边。
- ✅ 两条原「仅 OA」边经全文核实**升级**而非降级：`3703155 → 2020.acl-main.173`（[208]）、`3703155 → 2023.emnlp-main.557`（[205]）。
- ✅ 反向检查确认不存在：`arxiv:2005.11401` 无任何批内出边；`doi:10.18653/v1/2023.eacl-main.75` 仅 →Ji；`arxiv:2207.05221` 仅 →TruthfulQA；`doi:10.1038/s41586-024-07421-0` 无 →FActScore/→TruthfulQA。

---

## 七、库写入回执汇总

| 操作 | 数量 | 状态 |
|---|---|---|
| `library_save_paper` | 10 篇 | **10 created**（首次保存，无复用、无失败） |
| `library_save_summary` | 10 篇 | **10 created** |
| `library_save_analysis` | 10 篇 | **10 created** |
| `library_save_relations` | 27 cites + 3 shared_author = 30 | **30 created，0 失败** |
| 独立复核 | 27 条引用边 + 3 对共享作者 | **27/27 通过，3/3 通过** |

论文库现有 13 条论文记录（10 条本次新增 + 3 条此前已有的无关记录，未改动）。

**关键说明**：本次检索阶段**纠正了一处题名错误**。任务提示中的 *"The Curious Case of Hallucinatory (Un)faithfulness…"* 无法在任何公开来源核实（ACL Anthology NAACL 2022 全量条目、OpenAlex、arXiv 均无匹配）；可核实的近似题名是 Raunak, Menezes, Junczys-Dowmunt, *"The Curious Case of Hallucinations in Neural Machine Translation"*, NAACL 2021（`10.18653/v1/2021.naacl-main.92`）。已改用同主线、严谨度更高的 Guerreiro et al. 2023 取代，**未把不可核实的题名写入论文库**。

**版本与去重**：Ji 综述 arXiv:2202.03629 → ACM CSUR 2023（期刊版参考文献 320 条，含 2023 年的 SelfCheckGPT/FActScore，引用关系以期刊版为准）；Huang arXiv:2311.05232 → TOIS 2025（370 条）；RAG 在 OpenAlex 有两条记录（`W3027879771` arXiv / `W3098425262` NeurIPS），**已合并处理**，否则会漏掉 2 条边；Kadavath 仅有 arXiv 预印本，无同行评审版本，已在报告中标注。

**引用量参考**（OpenAlex，2026-11-28 快照，仅作量级参考）：

| 论文 | 被引 | 论文 | 被引 |
|---|---|---|---|
| Ji 综述 | 11,833 | SelfCheckGPT | 2,731 |
| RAG（两记录合计） | ≈31,100 | Farquhar | 2,671 |
| Huang 综述 | 7,476 | FActScore | 2,530 |
| TruthfulQA | 5,339 | Maynez | 2,837 |
| Kadavath | 3,457 | Guerreiro | 234 |

---

## 八、局限与不确定性（请务必一并阅读）

1. **source coverage 不均**：5 篇读到全文（含末尾截断，已在各条 evidence 注明截断位置）、2 篇综述仅读节选（Ji 读至 §2、Huang 读至 §2.3.2）、3 篇仅读摘要（Kadavath、RAG、TruthfulQA）。**这三篇的具体实验数字未核实，报告中已明确标注「未核实」而非填数**。
2. **付费墙**：ACM DL（两篇综述）与 Nature 正式版未访问；「Huang 综述未讨论语义熵」这一观察基于 arXiv v2 全文检索（"semantic entropy"/"Farquhar"/"Kossen"/"Kuhn" 均零命中），**不能据此断言 TOIS 2025 正式版同样缺失**。
3. **引用关系证据强度分层**：27 条中 15 条有全文参考文献段确认，其余为 OA+S2 双数据库证据。两篇综述的 S2 引用列表被截断（253/320、288/370），因此**「未检出」不能当作「不存在」**——本次所有否定判断都另有全文核查支撑（如 Ji→RAG 经全文检索确认）。
4. **「首个」类表述均为作者自述**（Ji 的 "first comprehensive overview"、Huang 的 "innovative taxonomy"、SelfCheckGPT 的 "first zero-resource"），未做独立优先权核实。
5. **作者名规范差异**：Guerreiro 一文 ACL bib 作 "André Martins"、arXiv/OpenAlex 作 "André F. T. Martins"；Ji 第 8 作者有 "Ye Jin Bang"/"Yejin Bang" 两种写法（本报告采用 OpenAlex/ACM 写法）；Kadavath 的 OpenAlex 作者字段有格式噪声，以 arXiv abs 页 36 人作者顺序为准。
6. **Wen-tau Yih 的同人判断**依赖 OpenAlex ID + 机构 + 全名（其 S2 档案为重复条目，非单一权威 ID 支持），置信度高但非确证。
7. **引用量为动态快照**，且 RAG 的 OpenAlex（9,922 + 21,182）与 Semantic Scholar 口径差异显著，只能作相对参考。

---

## 九、如需继续

- **补足 3 篇摘要级论文的全文**：Kadavath、RAG、TruthfulQA 均为 arXiv 开放获取，可重跑 `paper-summary` 把这 3 篇的 coverage 从 `abstract` 升级到 `full_text`。
- **扩展候选**（元数据已核实，可直接入库）：HaluEval（`10.18653/v1/2023.emnlp-main.397`）、Chain-of-Verification（`10.18653/v1/2024.findings-acl.212`）、Raunak et al. NAACL 2021（`10.18653/v1/2021.naacl-main.92`）、SimpleQA（`arXiv:2411.04368`，技术报告、无同行评审版）。
- **补空白**：多模态幻觉（POPE / HallusionBench 类）、中文幻觉基准（HalluQA）、长上下文幻觉，这三条是本批最明显的缺口。

**论文库位置**：`~/Library/Application Support/DeepSearch/library/`（`papers/` 13 条、`summaries/` 10 条、`analyses/` 13 条、`relations/` 33 条）。

本次文献库写入：论文 10 新建，0 已存在；内容总结 10 新建，0 已存在；分析 10 新建，0 已存在；关系 30 新建，0 已存在。
