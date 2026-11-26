---
name: vflow
description: 扫描项目状态以判定各阶段完成度，生成 flow_status.md，并编排从架构设计到文档编写的完整 RTL 设计流程
---

# RTL 流程编排器

## 概述

包含两项职责：

1. **状态扫描** —— 检查项目目录以判定单个 IP 的各阶段完成情况，然后写入 `./flow_status.md`。
2. **流程执行** —— 在正确时机调用对应技能推进流程，在检查点暂停，并循环执行“调试-修复-复测”闭环。

输入为一个 IP 名称，后面可任选跟随一个模式关键字。

**在做任何其他操作前必须先解析 IP 名称 —— 严禁跨 IP 猜测。** `flow_status.md` 以及所有下游技能都仅针对单个目标 IP 运行。

**多 IP 演进支持。** 仓库不限制仅含单个 IP，新 IP 可在项目进行中随时添加。内置扫描器会根据目标 `<ip>` 的架构文档（`ddoc/<ip>_arch.md`）与顶层骨架（`rtl/<ip>_top.v`）自动限定属于当前 `<ip>` 的子模块集合，再统计 Phase 2 与 Phase 3 状态，避免多个 IP 并存时互相串扰。

- 已指定名称 → 直接使用该名称。
- 未指定名称，且项目根目录下恰好存在一个候选顶层需求 `.md` 文件（即非 `CLAUDE.md`、`flow_status.md` 或其他生成/状态文档的 `.md` 文件）→ 使用该文件对应的 IP。
- 未指定名称，且存在两个或以上候选文件 → **停止并询问用户选择哪个 IP**（列出所有候选项）。不做启发式猜测；单次调用绝不运行多个 IP。
- 未指定名称，且无候选文件 → 停止并报告未找到。

### 调用模式

| 调用方式 | 行为 |
|----------|------|
| `vflow [<ip>]` | **扫描并执行**（默认）：Step 1 → Step 2 → Step 3。 |
| `vflow [<ip>] status`（亦支持 `scan`、`--scan-only`、`--dry-run`） | **仅扫描**：Step 1 → Step 2，展示 `flow_status.md`，然后停止。除 `flow_status.md` 外不修改任何文件；不调用任何下游技能。 |

## Step 1 - 扫描项目状态

**切勿为了计算状态符号而通读整个 `.md` 文件。** 所有状态均来源于文件存在性、修改时间（mtime）或 `grep`/`awk` 计数，内置扫描器已全部实现。（在 Step 2 中为展示未决问题而列举 `RTL_BUG` *位置*时，允许对 `debug_summary.md` 做定点 `grep`，这不属于整文件读取。）在项目根目录运行一次扫描器即可，不要以内联命令重复执行单项检查：

```bash
bash <skill-dir>/scan.sh <ip>
```

`<skill-dir>` 是包含本 `SKILL.md` 的目录（即当前运行副本所在路径 —— 仓库内的 `skills/vflow/` 或全局的 `~/.claude/skills/vflow/`）。将 `scan.sh` 解析为本文件的同级文件。若无法定位该脚本或其执行出错，则回退为以内联方式执行相同的存在性/mtime/计数检查，而不要跳过扫描。

**从零开始（Greenfield）属于正常状态。** 一个全新 IP 仅有 `./ddoc/<ip>.md` 而尚未创建 `./rtl`（Phase 1 会创建 `rtl/`）。扫描器将缺失 `./rtl` 视为架构设计前状态，并报告 `P1 PENDING`（其后所有阶段均为 PENDING）—— **不会**报错。仅当 `./ddoc` 本身不存在（说明你不在项目根目录）时才会输出 `ERR:`。因此，在全新项目上运行时，直接进入 Phase 1（`varch`）；不要将 `P1 PENDING` 当作异常问题。

扫描器为每个阶段信号输出一行紧凑结果：`P1 DONE|PENDING`、`P2 d/n`、`P3 left=N`、`P4 DONE|PENDING`、`P5 RUN|SCAFFOLDED|NONE`、`P7 DONE|PENDING`，以及（仅当存在测试运行记录时）`FAILED=N`、`DEBUG=current|stale|none`，并在 `DEBUG=current` 时附加 `RTLBUG=N`。若出现 `?` 值（`FAILED=?`、`RTLBUG=?`），表示 `run_summary.md` 或 `debug_summary.md` 中的计数行格式异常或缺失 —— 请手动检查该文件的分类明细，切勿默认当作 `0`。`RTLBUG` 读取自 `debug_summary.md` 的 Results 章节中的分类明细表，依赖于该章节列出各分类的计数。若扫描器输出 `ERR: …`，说明当前不在项目根目录或目录结构不符合规范 —— 请停止并先解决该问题。

### 根据扫描输出判定阶段状态

| 阶段 | DONE 条件 | 其他情况 |
|------|-----------|----------|
| 1 – 架构设计（Architecture） | `P1 DONE` | PENDING |
| 2 – 模块设计（Design） | `P2 d/n` 且满足 `n>0 && d==n` | `⚠ IN PROGRESS (d/n)`；`n==0` 表示尚无可设计的子模块 → PENDING（Phase 1 尚未 DONE），绝非 DONE |
| 3 – RTL 实现（Implementation） | `P3 left=0`（且 Phase 2 为 DONE） | `⚠ IN PROGRESS`（仍残留标记） |
| 4 – 逻辑综合（Synthesis） | `P4 DONE` | PENDING |
| 5 – IP 级测试（IP Testing） | `P5 RUN` | 若为 `SCAFFOLDED` 则 `⚠ IN PROGRESS`，否则 PENDING |
| 6 – 调试定位（Debug） | `FAILED=0`，或 `DEBUG=current` 且 `RTLBUG=0` | 存在失败且 `DEBUG=none`/`stale` → 待调试（debug pending）；`DEBUG=current` 且 `RTLBUG>0` → `⚠ IN PROGRESS`（等待修复） |
| 7 – 文档编写（Documentation） | `P7 DONE` | PENDING |

注意事项（每条一项规则）：
- **Phase 3** 仅反映标记状态 —— 不存在 `//@` 并不证明 lint 或仿真已通过。仿真通过是在执行时强制校验的（Phase 3 遇失败会暂停），因此在已知的仿真失败尚未解决前，重新扫描不得仅凭没有 `//@` 标记就将该模块升级为完成状态。
- **Phase 6 时效性** —— `vtestrun` 每次复测都会覆盖 `run_summary.md`，而旧的 `debug_summary.md` 仍会残留；`DEBUG=stale` 表示该调试报告早于最新一次测试运行，**不能**满足 Phase 6 的完成条件。针对当前失败，应视调试为尚未运行。

## Step 2 - 写入 flow_status.md

覆盖写入 `./flow_status.md`（它是一份实时快照，而非历史记录）。

- **标题头** —— IP 名称与扫描日期。
- **阶段表** —— 每个阶段一行。状态符号：`✓ DONE`、`⚠ IN PROGRESS (N/M)`、`✗ PENDING`、`✗ BLOCKED (<reason>)`、`✗ ERROR (<reason>)`。其中 `BLOCKED` 表示前置阶段尚未 DONE；`ERROR` 表示该阶段的技能异常中止（参见“编排规则”）。
- **下一步动作（Next action）** —— 用一行指明紧接的下一步操作。通常为技能调用 + 目标对象（例如 `vfill → rtl/foo_ctrl.v`）。也可以是非技能状态：**wait**（停留在用户门控处，例如 `WAITING on user RTL fix (Phase 6B)`）、**blocked**（需先完成的前置项）或 **error**（出错的阶段）。
- **未决问题（Open issues）** *（仅当 `run_summary.md` 显示 `FAILED>0` 时包含）* —— 列出 Failed 数量。若 `DEBUG=current`，列出每个 `RTL_BUG` 的根因位置（每个唯一位置占一行）；若为 `stale`，注明必须重新运行调试。

## Step 3 - 执行流程

**仅扫描模式到此结束** —— 展示 `flow_status.md`，不调用任何技能。

否则，执行下一个未完成的阶段。状态为 DONE 的阶段完全跳过。

---

### Phase 1 — 架构设计（Architecture） `[CHECKPOINT]`

**触发时机：** Phase 1 为 PENDING。

对 IP 需求文件运行 `varch`；它会生成 `ddoc/<ip>_arch.md`，并派生出各个子模块的 `_req.md` 文件与 `rtl/<ip>_top.v`。

**检查点（Checkpoint）：** 展示模块划分方案与接口定义；等待用户明确批准。若用户提出修改意见，编辑 `ddoc/<ip>_arch.md` 并重新运行 `varch`（它仅重新生成受影响的子模块并报告变更集），然后再次展示。未经批准不得推进。

---

### Phase 2 — 模块设计（Design） `[CHECKPOINT（逐子模块）]`

**触发时机：** Phase 2 为 PENDING 或 IN PROGRESS。

对 `ddoc/` 中每个尚缺少 `rtl/<module>.v` 的子模块：

1. 对 `ddoc/<module>_req.md` 运行 `vdesign`。
2. **检查点（Checkpoint）：** 展示该子模块的设计方案；在进入下一个子模块前等待用户批准。若有修改意见，修订后重新展示。

一次只处理一个子模块，切勿批量审批。

---

### Phase 3 — RTL 实现（Implementation） `[AUTO]`

**触发时机：** Phase 3 为 PENDING 或 IN PROGRESS。

对每个仍包含 `//@` 标记的 `rtl/<module>.v`（不含 `<ip>_top.v`）运行 `vfill`。顶层骨架文件中的 `//@` 是集成说明，而非代码填充指引 —— 绝不要对其运行 `vfill`。

按顺序处理所有待实现的子模块，不设检查点。若 `vfill` 在 lint 或仿真环节失败，立即报告并暂停 —— 错误未解决前不得继续。

---

### Phase 4 — 逻辑综合（Synthesis） `[AUTO]`

**触发时机：** Phase 3 为 DONE，且 Phase 4 为 PENDING。

对完整 IP 运行 `vsynth` —— 目标指定为顶层模块 `<ip>_top`，从而使综合报告输出至 `synth/<ip>_top/synth_report.md`（扫描器检查该路径）。若尚未指定目标平台（FPGA/Vivado 或 IC/Synopsys DC）、器件/工艺库与时钟周期，由 `vsynth` 询问使用者后再执行；综合完成后在状态中附上一行 Fmax / 资源利用率（或面积）摘要并继续。

---

### Phase 5 — IP 级测试（IP Testing） `[AUTO]`

**触发时机：** Phase 4 为 DONE，且 Phase 5 为 PENDING 或 IN PROGRESS。

先运行 `vtestgen`（搭建测试平台骨架并生成测试集），再运行 `vtestrun`。若测试平台骨架已搭建且已存在 `tc_list.md`（原为 IN PROGRESS），则直接续跑 —— 不要重新搭建骨架。`vtestrun` 完成后读取 `FAILED`：
- `0` → 跳过 Phase 6，直接进入 Phase 7。
- `>0` → 进入 Phase 6。

---

### Phase 6 — 调试与修复循环（Debug and Fix Loop） `[AUTO + GATE]`

**触发时机：** Phase 5 为 DONE 且存在失败用例。

#### 6A — 调试（Debug）
对当前 IP 以批处理模式运行 `vdebug`。

#### 6B — 门控（Gate）：等待用户修复 RTL
向用户展示：当前未决失败总数；每一条 `RTL_BUG`（分类、文件、模块、代码块、一行简述）；`TC_BUG` 条目（需要修复测试用例）；`DOC_AMBIGUITY` 条目（需要澄清文档规范）。并明确提示：**“必须先完成 RTL 修复，流程才能继续。应用修复后请告知。”**

`TC_BUG` / `DOC_AMBIGUITY` 不会阻塞流程。若已不存在任何 `RTL_BUG`，跳过此门控并进入 Phase 7。

#### 6C — 修复后复测（Re-test after fix）
收到用户已完成修复的信号后：

1. 重新运行 `vtestrun` —— 测试结果是验证修复生效的唯一真实依据。`vtestrun` 会重新编译运行所有 RTL/TB 源码新于其上次 `simulate.log` 的测试用例；一次 RTL 修复修改了 `rtl/`，因此**所有**依赖该源码的测试用例都会重新仿真（能捕获原本通过用例中的回归问题，不会跳过），而无关用例的结果则会被复用。（该操作会覆盖 `run_summary.md`，依据时效性规则，旧的 `debug_summary.md` 将变为 stale。）
2. 若出现新的失败 → 对其运行 `vdebug`（生成最新的 `debug_summary.md`）并返回 6B。
3. 若无失败 → 进入 Phase 7。

循环上述过程，直至全部通过或用户终止。

---

### Phase 7 — 文档编写（Documentation） `[AUTO]`

**触发时机：** 所有前置阶段均为 DONE，且无未决 `RTL_BUG`。该前置条件只能由 6B/6C 或 Phase 5 零失败建立 —— Phase 7 仅可通过这两条路径到达；任何其他路径均须返回 Phase 6。

对当前 IP 运行 `vdoc`。随后重新执行 **Step 1–2**（扫描并写入 `flow_status.md`）—— 而非重新运行整个技能 —— 并将全部 DONE 的状态作为完工总结呈现给用户。

---

## 编排规则

- **绝不跳过任何 CHECKPOINT。**
- **除非用户要求，绝不重新运行已为 DONE 的阶段。**
- **绝不在 Phase 3 存在 lint/仿真失败时继续推进。**
- **遇到任何阶段异常中止（abort）立即停止。** 正常的*结果*（技能正常执行完毕，报告了测试失败或时序违例）按各阶段规则处理；而*异常中止*（输入缺失、工具崩溃、异常报错、产物格式损坏）则不可忽略 —— 必须停止，将该阶段标记为 `✗ ERROR (<reason>)`，原样呈现该技能的输出，绝不继续推进。此规则同样适用于 `[AUTO]` 阶段。（工具不可用是唯一预先归类的中止情形 → 标记为 `✗ BLOCKED`，见下文。）
- **无需清理 RTL 探针。** `vdebug` 绝不编辑 `rtl/` 或 `lib/`；其探针仅存在于一次性测试平台 include 文件中，且会由 `vdebug` 自行清理。
- **每个阶段结束后务必更新 `flow_status.md`。**
- **绝不伪造工具输出。** 若缺少必需工具（P4 缺少 Vivado/DC、P5 缺少 VCS），将该阶段标记为 `✗ BLOCKED (tool unavailable: <tool>)`，向用户报告，并继续扫描其余阶段。

## 已知问题与解决方案

<!-- 发现问题后按以下格式追加记录：
### <简短问题标题>
**现象：** / **原因：** / **修复：**
-->
