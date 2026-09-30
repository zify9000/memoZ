<div align="center">

# memoZ

**给 AI agent 的项目记忆体系**——把记忆沉淀在磁盘上，对抗上下文重置

[![type](https://img.shields.io/badge/type-AI_agent_skill-blue)](https://github.com/zify9000/memoZ)
[![platform](https://img.shields.io/badge/platform-Linux%20%7C%20macOS%20%7C%20Windows-lightgrey)](https://github.com/zify9000/memoZ)

</div>

> [!IMPORTANT]
> **核心原则**：稳定的、代码推不出来的信息才值得写成文档；代码能回答的问题，让 agent 去问代码。

## 为什么需要它

AI agent 的上下文会被压缩和重置，磁盘文档是它唯一的长期记忆。memoZ 在项目中建立七个各司其职的文件，构成一条完整的追问链——agent 冷启动时按固定顺序读完，即可恢复对项目的完整理解：

```mermaid
flowchart LR
    SOUL["SOUL<br/>要做什么产品"] --> design["design/<br/>产品长什么样"]
    design --> decision["decision/<br/>为什么是这个样子"]
    decision --> impl["impl/<br/>产品的内部细节"]
    impl --> ARCH["ARCHITECTURE<br/>骨架是什么"]
    ARCH --> PROGRESS["PROGRESS<br/>进行到哪一步"]
    PROGRESS --> AGENTS["AGENTS<br/>怎么维护这套体系"]
```

## 七个文件，一条追问链

| 文件 | 回答的问题 | 稳定性 | 谁来写 |
|:-----|:-----------|:-------|:-------|
| `.memoZ/SOUL.md` | 要做什么产品、明确不做什么 | 最稳定 | 人写 |
| `.memoZ/design/` | 产品长什么样（活文档，原地更新） | 稳定 | agent |
| `.memoZ/decision/` | 当初为什么这样拍板（ADR） | 稳定 | agent 起草、人核对 |
| `.memoZ/impl/` | 产品的内部细节（模块级） | 半稳定 | agent 随改动更新 |
| `.memoZ/ARCHITECTURE.md` | 骨架是什么（一页地图） | 稳定 | agent |
| `.memoZ/PROGRESS.md` | 进行到哪一步（活态快照） | 易变 | agent 每次任务收口 |
| `AGENTS.md` | 这套体系如何维护 | 稳定 | sync 脚本机械写入 |

`decision/` 内部：三个全大写 `.md` 都是索引（体例：全大写 = 索引，其余 = 内容）——`INDEX.md`（决策账本，只记已生效决策，冷启动先读）＋ `DRAFTS.md`（待人核对的草稿队列，按起草日期升序）＋ `ARCHIVE.md`（旧决策映射表，只写不读）；内容侧则是 `<序号-主题>/`（按词表分类的 ADR，序号只排序、不进编号）＋ `archive/<序号-主题>/<原编号>.md`（被合并取代的旧 ADR，冷存储）。

## 内置防腐机制

- **三层防腐**：索引筛查（账本只装已生效决策，O(1) 查阅）→ 状态流转（新旧决策可追溯）→ 合并归档（旧 ADR 连索引一起进冷存储）
- **草稿不污染账本**：未核对的草稿单放 `DRAFTS.md`，“未经人核对不得生效”由结构保证而非自觉
- **账本不被归档拖累**：归档索引（只进不出）单放 `ARCHIVE.md`，否则冷区块会吃掉账本三行中的一行
- **机器校验**：`check.sh` / `check.ps1` 逐条 WARN——漏登记、幽灵条目、ADR 落盘错位、草稿悬挂与堆积、行数条数健康线
- **章节同步**：`sync.sh` / `sync.ps1` 把维护规则机械写入项目根的 AGENTS.md，被篡改或过期可校验
- **人机分工**：agent 当场起草 ADR，人核对后才生效——agent 以为的理由不一定是人的理由

## 快速上手

1. 把本仓库放进 agent 的 skills 目录（如 `~/.agents/skills/memoZ`）
2. 在项目里对 agent 说：**"用 memoZ 初始化项目记忆体系"**——它会探查代码、拉出整套框架，并与你确认 SOUL（定位、边界、成功判据）
3. 此后进入伴随开发模式：日常维护规则已写进项目根的 AGENTS.md，agent 每次会话自动执行

脚本也可以直接跑：

```bash
# 安装/同步 AGENTS.md 的"项目记忆体系"章节（Windows 用 scripts/sync.ps1）
bash scripts/sync.sh <项目根目录>

# 内容层机器校验，防腐健康线逐条 WARN（Windows 用 scripts/check.ps1）
bash scripts/check.sh <项目根目录>
```

完整方法论（模板、触发时机、体检流程、反模式）见 [SKILL.md](SKILL.md)。

## 仓库结构

```
SKILL.md                        # 完整方法论（模板、流程、体检流程、反模式）
references/agents-chapter.md    # AGENTS.md 章节的标准副本（唯一事实源，含版本号）
scripts/sync.sh                 # 章节安装/同步/校验脚本（Linux / macOS）
scripts/sync.ps1                # 同上，Windows PowerShell 版
scripts/check.sh                # .memoZ/ 内容层机器校验（Linux / macOS）
scripts/check.ps1               # 同上，Windows PowerShell 版
```
