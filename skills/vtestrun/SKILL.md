---
name: vtestrun
description: 通过测试平台 Makefile 运行 tc_list.md 中的全部 IP 级测试用例，捕获运行结果，并为每条失败用例撰写不含修复建议的问题报告
effort: medium
model: sonnet
---

# Verilog 测试用例运行器

## 概述

本技能通过 `vtestgen` 所搭建的 Makefile 驱动测试平台，运行 `tc_list.md` 中列出的全部 IP 级测试用例，捕获构建与仿真日志，并为每条失败的用例撰写结构化的问题报告。

输入为一个 IP 名称。输出包括：

1. `./issue/<ip>/issue_NNN_<tcname>.md` — 每条失败测试用例对应一份文件
2. `./issue/<ip>/run_summary.md` — 总体通过/失败统计及失败索引

**本技能仅报告失败上下文，不进行根因分析、不提出修复方案，也不建议任何代码修改。**

## 前置条件

| 工具   | 用途                           | 检查命令         |
|--------|--------------------------------|------------------|
| vlogan | Synopsys VCS 编译 / 静态检查   | `vlogan -ID`     |
| vcs    | Synopsys VCS 展开（elaborate） | `vcs -ID`        |
| make   | 构建编排                       | `make --version` |

## Step 1 - 读取测试用例清单

读取 `tb/<ip>/tc_list.md`，将测试用例表格解析为待运行列表。仅包含状态为 `OK` 的行；跳过状态为 `SKIPPED` 的行。

为每条记录提取：`file`（`.sv` 文件名）、`module`（`tb_*` 模块名，等于去掉后缀的文件名）、`category`（类别）和 `description`（描述）。继续前请确认 `tb/<ip>/Makefile` 与 `tb/<ip>/script/rtl.f` 均已存在。

## Step 2 - 创建输出目录

若 `./issue/<ip>/` 不存在则创建它。严禁删除已有的问题报告文件；新文件顺延使用下一个可用的 `NNN` 编号（在现有最大编号基础上递增，否则从 `001` 开始）。

## Step 3 - 运行每条测试用例

在 `tb/<ip>/` 目录内执行。`vtestrun` 负责给出**权威**的通过/失败结论，但**无需**对 `vtestgen` 已经跑过的测试用例重复仿真——两者依据的是同一个 `[FINISH]` 标记。全部重跑只是无谓重复 `vtestgen` 的自检仿真。唯一绝对不能做的，是采信**过期（stale）**结果（即 `simulate.log` 的时间早于其所依赖的任意 RTL/TB 源文件——例如在 Phase 6 修复 RTL 之后），因为只要 `simulate.log` 存在，构建规则就会成为空操作（no-op），且 `make cleanf` 会保留先前 PASS 的目录。

因此，对每条测试用例应**复用最新结果，仅重建过期（或缺失）的用例**：

```bash
# 最新条件 = simulate.log 存在，且没有任何 RTL/TB 源文件比它更新
if [ -f sim/tb_<module>/simulate.log ] && \
   [ -z "$(find ../../rtl ../../lib *.vh sti_*.sv sco_*.sv tb_<module>.sv \
                -newer sim/tb_<module>/simulate.log 2>/dev/null)" ]; then
    : # 结果仍为最新 — 直接读取其 [FINISH] 判定标记，无需重新仿真
else
    rm -rf sim/tb_<module> && make tb_<module>   # 过期或缺失 — 清理并重新构建仿真
fi
```

这样一来，紧接在 `vtestgen` 之后的**首次**运行就只做纯粹的判定汇总（不进行二次仿真），而**修复后的**复测则会重建所有 RTL/TB 发生变动的测试用例（修复会修改 `../../rtl`，因此所有受影响的用例都会重新运行，回归问题依然会被捕获）。如果希望忽略时间戳（mtime）强制全量重跑，请使用 `make retest`（等价于 `clean all`）。

`make tb_<module>` 会生成 `sim/tb_<module>/` 目录，内含 `compile.log`、`elaborate.log` 和 `simulate.log`。所有测试用例执行完毕后，`make report` 会以每条用例一行的格式打印 PASS/FAIL 汇总；可用于交叉核对。

### 通过/失败判定规则

判定**仅依据** `simulate.log` 中的 `[FINISH]` 判定标记（参见 `.claude/skills/shared/CodingStyle.md`）。不要根据日志中是否出现 `[ERROR]` 文本做判定——`[ERROR]` 行仅用于收集进问题报告，不作为通过/失败的判定依据。

满足以下任一条件即判定为 **FAIL**：
- `compile.log`（vlogan）或 `elaborate.log`（vcs）报告错误，或构建步骤失败
- `simulate.log` 包含 `[FINISH] FAIL`
- `simulate.log` 完全不含 `[FINISH]` 行（仿真崩溃，或因超时被终止）

仅当 `simulate.log` 包含 `[FINISH] PASS` 时，测试用例才判定为 **PASS**。

## Step 4 - 撰写问题报告

为每条 FAIL 用例分配下一个连续的问题编号（不足 3 位左侧补零），并写入 `./issue/<ip>/issue_NNN_<module>.md`。完全依据捕获的日志填充以下各个章节。切勿加入分析、猜测或修复建议。

**章节：Testcase（测试用例）**
一张表格，包含：File（`tb/<ip>/<file>`）、Module、Category、Description。

**章节：Failure Summary（失败摘要）**
原样摘录 `simulate.log` 中的第一条 `[ERROR]` 行（最具诊断价值的信息）。如果没有 `[ERROR]` 行——例如超时或崩溃——则使用 `[FINISH] FAIL` 行；若是构建失败，则使用 `compile.log`/`elaborate.log` 中的第一条错误行。仅限一行。

**章节：Simulation Log（仿真日志）**
使用围栏代码块，按出现顺序收录 `simulate.log` 中最多前 10 条 `[ERROR]` 行以及 `[FINISH] FAIL` 行。若是构建失败，则改为收录 `compile.log`/`elaborate.log` 中的 vlogan/vcs 错误行，并将仿真部分留空。若测试用例超时，则收录终止前 `simulate.log` 的最后 10 行。

**章节：Reproduction（复现步骤）**
使用 bash 围栏代码块：
```bash
cd tb/<ip>
make cleanf
make tb_<module>
# 日志路径：sim/tb_<module>/{compile,elaborate,simulate}.log
```

**结尾声明**
文件末尾添加：`> 本报告仅记录观察到的失败上下文，不提出任何修复方案。`

Simulation Log 章节规则：
- 最多收录前 10 条由 `cpu_read_check` 或显式检查输出的 `[ERROR]` 行。
- 不要包含 `[INFO]` 行或 VCS 工具横幅信息。
- 对于构建失败，收录完整的 vlogan/vcs 错误输出。

## Step 5 - 撰写运行汇总

所有测试用例运行完毕后，写入 `./issue/<ip>/run_summary.md`。请务必保持下方 Results 表格“每行一项指标”的格式：`vflow` 的扫描脚本（`scan.sh`）会从 `| Failed | N |` 这一行读取失败计数，以决定是否需要进入 Phase 6，因此计数必须位于该行的第二列，且行名保持不变。

```markdown
# Test Run Summary: <ip>

## Results

| Metric             | Count |
|--------------------|-------|
| Total run          | N     |
| Passed             | N     |
| Failed             | N     |
| Skipped (vtestgen) | N     |

## Failures

| Issue | Testcase | Category | Failure Summary |
|-------|----------|----------|-----------------|
| [001](issue_001_<module>.md) | tb_<name> | <category> | <首条 [ERROR] 或 [FINISH] FAIL 行，截断至 80 字符> |

## Skipped Testcases

| Testcase | Reason |
|----------|--------|
| tb_<name> | 在 vtestgen 自检中被跳过 |

---
> Run completed: <日期与时间>
```

如果所有测试用例均通过，请在汇总中将失败数写为 0，并省略 Failures 表格。

## 已知问题与修复方案

<!-- 在运行本技能过程中发现问题时追加于此。格式如下：
### [工具] - <简短标题>
**现象：** ...
**原因：** ...
**修复：** ...
-->
