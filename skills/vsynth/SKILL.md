---
name: vsynth
description: 使用 Vivado 对单个 Verilog 模块或完整 IP 进行逻辑综合，并报告资源利用率、最高工作频率（Fmax）与功耗
effort: medium
model: sonnet
allowed-tools: Read, Write, Bash, Grep, Glob
---

# Verilog 综合器

## 概述

本指南定义了使用 Vivado 对单个模块或完整 IP 层级执行 Out-of-Context（OOC，上下文无关）逻辑综合并生成结构化综合报告的工作流。

输入为模块名或 IP 名。输出包括：

1. 位于 `synth/<module>/` 下的 Vivado TCL 综合脚本
2. Vivado 原始报告文件（资源利用率、时序、功耗）
3. 结构化综合报告 `synth/<module>/synth_report.md`

## 前置条件

| 工具 | 用途 | 检查命令 |
|------|------|----------|
| Vivado | 逻辑综合、优化与报告生成 | `vivado -version` |

运行综合前，请先使用上述检查命令验证 Vivado 是否已安装。若未安装，**立即停止并报告 Vivado 不可用 —— 绝不伪造资源利用率、时序、功耗或 Fmax 结果。** 在缺少工具的情况下，Step 1–4（范围识别、文件列表、脚本生成）仍可执行，但除非综合真正运行完成，否则绝不得将 Step 5–7 报告为已完成。（在 `vflow` 调用下，综合阶段会呈现为 `✗ BLOCKED (tool unavailable: vivado)`。）

## 参数

本技能接收一个模块名或 IP 名，后可跟可选的 `key=value` 覆盖参数：

- `part=<vivado_part>` —— 目标器件型号（默认 `xczu7ev-ffvc1156-2-e`）
- `period=<ns>` —— 时钟约束周期，单位 ns（默认 `2.800`）

示例：`vsynth foo_top part=xc7a100t-csg324-1 period=5.0`。未提供覆盖参数时，使用 Step 4 中的默认值。

## 开始之前 —— 重跑安全检查

检查 `synth/<module>/synth_report.md` 是否已存在：

| 状态 | 检测方式 | 处理动作 |
|------|----------|----------|
| **首次运行** | 不存在 `synth/<module>/synth_report.md` | 正常生成脚本并运行综合。 |
| **已综合过** | 报告文件已存在 | **不要**静默重新综合。仅在以下情况重跑：用户明确要求、覆盖参数（part/period）发生变化，或层级中存在比报告更新的 RTL 源文件（`find <sources> -newer synth/<module>/synth_report.md`）。否则直接汇报已有结果并停止。重跑时原地覆盖旧输出，不要堆积过时文件。 |

## Step 1 - 确定综合范围

判断目标是**单模块（single module）**还是**完整 IP（full IP）**：

- **单模块**：目标模块在 `./rtl/` 中没有子模块，其唯一依赖来自 `./lib/` 中的库模块。
- **完整 IP**：目标模块例化了 `./rtl/` 中的其他模块，需遍历完整层级。

阅读 `./doc/<module>.md` 或 `./lib/<module>/<module>.md` 中的模块文档以了解层级结构。然后阅读顶层 Verilog 文件，提取端口列表并识别所例化的子模块。

## Step 2 - 构建源文件列表

按照 `.claude/skills/shared/HierarchyFilelist.md` 中的通用流程，从顶层模块出发遍历例化层级，收集所有必需的 Verilog 文件。

记录完整文件列表。所有路径均相对于 `synth/<module>/` 目录，使用 `../../` 前缀表示。

示例：
- `./rtl/foo_top.v` → `../../rtl/foo_top.v`
- `./lib/fifo/fifo.v` → `../../lib/fifo/fifo.v`

在脚本中将文件列表分为两组：

- **设计文件（Design files）** —— 顶层模块及 `./rtl/` 下的项目 RTL 文件。使用普通的 `read_verilog` 读取，确保它们始终被展开（elaborate）。
- **库文件（Library files）** —— `./lib/` 下的可复用库模块。使用 `read_verilog -v` 读取（Vivado 将 `-v` 指定的文件视为按需加载的*库*文件，仅在被引用时才展开）。**不要**将顶层模块列在 `-v` 下 —— `-v` 文件仅在被例化时才会被拉入，会导致顶层解析不稳定。

如果整个综合目标本身就是一个单独的库模块（无 `./rtl/` 设计文件），请将其作为设计文件用普通的 `read_verilog` 读取。

## Step 3 - 检测时钟端口

扫描顶层模块端口列表中的时钟信号（命名为 `clk` 或匹配 `*_clk` 的端口）。

- **找到一个时钟**：将其用于时序约束。
- **找到多个时钟**：询问用户哪一个是主约束时钟。以相同周期对每个时钟端口施加 `create_clock`。
- **未找到时钟**：该模块为纯组合逻辑 —— 在 Step 4 中跳过 `create_clock` 和 `report_timing_summary`，并在 Step 7 中省略“时序摘要（Timing Summary）”章节。

## Step 4 - 生成综合脚本

创建输出目录 `synth/<module>/`，并写入 `synth/<module>/vsynth.tcl`。

默认参数（若用户提供了参数则覆盖）：
- **目标器件（Part）：** `xczu7ev-ffvc1156-2-e`
- **时钟周期（Clock period）：** `2.800` ns

TCL 脚本模板：

```tcl
# vsynth.tcl — 由 vsynth 生成
# Module : <module>
# Part   : <part>
# Clock  : <period> ns

# ── 源文件 ──────────────────────────────────────────────────────────────────────
# 设计文件 (./rtl/) — 始终展开
read_verilog [list \
    <rel_path_design1> \
    <rel_path_design2> \
]
# 库文件 (./lib/) — 按需库展开
read_verilog -v [list \
    <rel_path_lib1> \
    <rel_path_lib2> \
]

# ── 综合 ────────────────────────────────────────────────────────────────────────
synth_design -top <top_module> -part <part> -mode out_of_context

# ── 时序约束 ────────────────────────────────────────────────────────────────────
create_clock -period <period> -name <clock_name> [get_ports <clock_port>]

# ── 优化 ────────────────────────────────────────────────────────────────────────
opt_design

# ── 报告输出 ────────────────────────────────────────────────────────────────────
report_utilization    -file utilization.rpt    -hierarchical
report_timing_summary -file timing_summary.rpt -max_paths 100 -warn_on_violation
report_power          -file power.rpt
```

对于纯组合逻辑模块（无时钟），省略 `create_clock` 块以及 `report_timing_summary` 命令。当层级中不包含任何 `./lib/` 模块时，省略 `read_verilog -v` 块。

## Step 5 - 运行综合

在 `synth/<module>/` 目录内以批处理模式运行 Vivado：

```bash
cd synth/<module>
vivado -mode batch -nolog -nojournal -source vsynth.tcl 2>&1 | tee vivado_run.log
```

使用 `grep` 审查 `vivado_run.log`，不要整文件读取 —— 这样既能保证统计精确，又能控制上下文大小：

- **错误（Errors）：** 若存在任何错误或严重警告，立即停止流程。

  ```bash
  grep -E '^(ERROR|CRITICAL WARNING):' vivado_run.log
  ```

  若有匹配项，停止执行。修复 TCL 脚本或文件列表后重新运行。综合失败时切勿进入 Step 6。

- **警告（Warnings）：** 获取总条数与按错误码分类汇总；除非警告导致结果无效，否则不要因警告中止。

  ```bash
  grep -cE '^WARNING:' vivado_run.log                                   # 总数
  grep -E  '^WARNING:' vivado_run.log \
    | grep -oE '\[[A-Za-z]+ [0-9]+-[0-9]+\]' | sort | uniq -c | sort -rn  # 按代码分类
  ```

  将按代码分类统计表及总条数写入报告的“综合警告（Synthesis Warnings）”章节。然后针对与综合推断相关的警告代码（如推断出锁存器 latch、多驱动网络 multi-driven net、未连接/无驱动端口 unconnected/undriven port）引用日志原文，例如：

  ```bash
  grep -E '^WARNING:.*\[Synth 8-327\]' vivado_run.log   # 推断出锁存器
  ```

## Step 6 - 解析报告并计算 Fmax

综合成功运行后，解析以下三份报告文件。

### 资源利用率 —— `utilization.rpt`

定位第一张资源利用率汇总表（`"Slice Logic"`、`"Block RAM / FIFO"`、`"DSP"`），提取以下数据：

| 资源 | 已用（Used） | 可用（Available） | 利用率（Utilization %） |
|------|--------------|-------------------|-------------------------|
| LUT | | | |
| FF | | | |
| BRAM | | | |
| DSP | | | |

### 时序 —— `timing_summary.rpt`

定位 `"Design Timing Summary"` 章节，提取 `WNS` 和 `TNS` 数值。

使用约束时钟周期与 WNS 计算 Fmax：

```
Fmax (MHz) = 1000.0 / (clock_period_ns - WNS_ns)
```

当存在时序违例时，`WNS_ns` 为负值。若 WNS ≥ 0，时序状态报告为 **PASS**；否则报告为 **FAIL**。

该 Fmax 仅反映指定约束时钟域的关键路径。若设计包含多个时钟（见 Step 3），须在报告中注明该 Fmax 仅适用于受约束时钟，其他时钟域不受此数值约束。

### 功耗 —— `power.rpt`

提取片上总功耗（total on-chip power），并拆分为动态功耗（Dynamic）和静态功耗（Static）分量（原始单位可能为 mW 或 W，统一换算为 mW）。

## Step 7 - 编写综合报告

使用下方模板写入 `synth/<module>/synth_report.md`。

````markdown
# Synthesis Report: <module>

## 配置信息（Configuration）

| 项目 | 值 |
|------|----|
| 综合范围（Scope） | Single module / Full IP (<N> submodules) |
| 目标器件（Target Part） | <part> |
| 时钟约束（Clock Constraint） | <period> ns (<freq> MHz) |
| 综合模式（Synthesis Mode） | Out-of-Context |
| 日期（Date） | <date>（当前日期） |

## 资源利用率（Resource Utilization）

| 资源 | 已用（Used） | 可用（Available） | 利用率（Utilization） |
|------|--------------|-------------------|-----------------------|
| LUT | | | % |
| FF | | | % |
| BRAM | | | % |
| DSP | | | % |

## 时序摘要（Timing Summary）

| 指标 | 值 |
|------|----|
| 时钟周期（Clock Period） | <period> ns |
| WNS | <wns> ns |
| TNS | <tns> ns |
| **Fmax** | **<fmax> MHz** |
| 状态（Status） | PASS / FAIL |

## 功耗估算（Power Estimate）

| 功耗域 | 功耗 |
|--------|------|
| 动态功耗（Dynamic） | mW |
| 静态功耗（Static） | mW |
| **总功耗（Total）** | **mW** |

## 综合警告（Synthesis Warnings）

总计：<N> 条警告（若无警告则填 "None"）。

按消息代码分类：

| 数量（Count） | 代码（Code） | 含义（Meaning） |
|---------------|--------------|-----------------|
| | | |

需重点关注的推断类警告（引用原始日志行，若无则填 "None"）：

<推断锁存器 / 多驱动 / 未连接端口日志行，或 "None">
````

对于纯组合逻辑模块，完整省略“时序摘要（Timing Summary）”章节。

## 已知问题与解决方案

本章节记录运行本技能过程中遇到的问题及其解决方式。

<!-- 发现问题后按以下格式在下方追加记录：
### [工具] - <简短问题标题>
**现象：** 观察到的现象
**原因：** 根本原因
**修复：** 采取的解决措施
-->
