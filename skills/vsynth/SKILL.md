---
name: vsynth
description: 支持 FPGA（Vivado）和 IC（Synopsys DC）双流程分支，对单个 Verilog 模块或完整 IP 进行逻辑综合，并输出资源/面积、最高工作频率（Fmax）与功耗报告
effort: medium
model: sonnet
allowed-tools: Read, Write, Bash, Grep, Glob
---

# Verilog 综合器（FPGA / IC 双分支）

## 概述

本指南定义了针对 **FPGA** 与 **IC（ASIC）** 两条流程分支，对单个模块或完整 IP 层级执行逻辑综合并生成结构化综合报告的工作流：

- **分支 A — FPGA（Vivado）**：使用 Vivado 执行 Out-of-Context（OOC）综合，不预设默认器件型号，报告 LUT/FF/BRAM/DSP 资源利用率、Fmax 与功耗。
- **分支 B — IC（Synopsys Design Compiler）**：使用 Synopsys DC（`dc_shell`）基于用户指定的标准单元工艺库执行综合，报告组合/时序单元面积、Fmax 与功耗。

输入为模块名或 IP 名。输出包括：

1. 位于 `synth/<module>/` 下的综合脚本（`vsynth.tcl`）
2. 工具原始报告文件（利用率/面积、时序、QoR、功耗等）
3. 结构化综合报告 `synth/<module>/synth_report.md`

## 前置条件

按用户选择的分支检查对应 EDA 工具是否可用：

| 分支 | 工具 | 用途 | 检查命令 |
|------|------|------|----------|
| FPGA | Vivado（`vivado`） | FPGA OOC 逻辑综合、优化与报告生成 | `vivado -version` |
| IC | Synopsys Design Compiler（`dc_shell`） | ASIC 逻辑综合、工艺库映射与报告生成 | `dc_shell -version` |

运行综合前，请先使用上述检查命令验证当前分支所需工具已安装。若未安装，**立即停止并报告对应工具不可用 —— 绝不伪造资源利用率、面积、时序、功耗或 Fmax 结果。** 在缺少工具的情况下，Step 1–4（范围识别、文件列表、脚本生成）仍可执行，但除非综合真正运行完成，否则绝不得将 Step 5–7 报告为已完成。（在 `vflow` 调用下，综合阶段会呈现为 `✗ BLOCKED (tool unavailable: vivado)` 或 `✗ BLOCKED (tool unavailable: dc_shell)`。）

## 参数与运行前咨询（无硬编码默认值）

本技能接收一个模块名或 IP 名，后可跟可选的 `key=value` 参数：

- **公共参数**：
  - `target=fpga|ic` —— 目标流程分支（`fpga` 使用 Vivado；`ic` 使用 Synopsys DC）
  - `period=<ns>` —— 时钟约束周期，单位 ns（**不设硬编码默认值**；纯组合逻辑模块可省略）
- **分支 A（FPGA / Vivado）参数**：
  - `part=<vivado_part>` —— 目标 FPGA 器件型号（**严禁预设或指定任何默认型号**，必须由使用者提供）
- **分支 B（IC / Synopsys DC）参数**：
  - `lib_setup=<setup.tcl>` —— 加载目标工艺库、`search_path`、`target_library` 与 `link_library` 的 setup 脚本（如 `.synopsys_dc.setup`）；或显式提供 `target_lib="<db_files>"` 与 `link_lib="<db_files>"`（**严禁硬编码工艺库**）
  - `sdc=<file.sdc>` —— 可选外部 SDC 约束文件路径（未提供时基于 `period` 生成基础时钟约束）

示例：
- FPGA：`vsynth foo_top target=fpga part=<your_fpga_part> period=5.0`
- IC：`vsynth foo_top target=ic lib_setup=../../tech/dc_setup.tcl period=2.0`

**运行前必须咨询使用者（严禁擅自填充默认值）：** 若调用时未明确 `target`、对应分支的硬件目标（FPGA 分支缺少 `part`，或 IC 分支缺少 `lib_setup` / `target_lib`），或时序模块缺少 `period`，**必须暂停并主动向使用者询问确认**，获得明确参数后再进入脚本生成与综合执行。

## 开始之前 —— 重跑安全检查

检查 `synth/<module>/synth_report.md` 是否已存在：

| 状态 | 检测方式 | 处理动作 |
|------|----------|----------|
| **首次运行** | 不存在 `synth/<module>/synth_report.md` | 完成参数确认后正常生成脚本并运行综合。 |
| **已综合过** | 报告文件已存在 | **不要**静默重新综合。仅在以下情况重跑：用户明确要求、参数（`target`/器件或工艺库/`period`）发生变化，或层级中存在比报告更新的 RTL 源文件（`find <sources> -newer synth/<module>/synth_report.md`）。否则直接汇报已有结果并停止。重跑时原地覆盖旧输出，不要堆积过时文件。 |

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

将文件列表分为两组：

- **设计文件（Design files）** —— 顶层模块及 `./rtl/` 下的项目 RTL 文件。
- **库文件（Library files）** —— `./lib/` 下的可复用 RTL 库模块。
  - 在 **FPGA（Vivado）** 分支中：设计文件使用普通 `read_verilog`，`./lib/` 模块使用 `read_verilog -v`（按需展开，切勿把顶层模块放入 `-v`）。
  - 在 **IC（Synopsys DC）** 分支中：所有实际被例化的 RTL 与 `./lib/` Verilog 文件均需加入 `analyze -format verilog`（若整个综合目标本身就是一个单独的库模块，则直接作为待分析设计文件）。

## Step 3 - 检测时钟端口

扫描顶层模块端口列表中的时钟信号（命名为 `clk` 或匹配 `*_clk` 的端口）。

- **找到一个时钟**：将其用于时序约束（周期使用使用者确认的 `<period>`）。
- **找到多个时钟**：询问使用者哪一个是主约束时钟，或各时钟域是否分别指定周期；确认后再生成 `create_clock` 约束。
- **未找到时钟**：该模块为纯组合逻辑 —— 在 Step 4 中跳过 `create_clock` 和时序摘要报告命令，并在 Step 7 中省略“时序摘要（Timing Summary）”章节。

## Step 4 - 生成综合脚本

创建输出目录 `synth/<module>/`，并根据使用者确认的分支写入 `synth/<module>/vsynth.tcl`。

### 分支 A：FPGA（Vivado OOC）脚本模板

```tcl
# vsynth.tcl — 由 vsynth 生成 (Target: FPGA / Vivado)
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

### 分支 B：IC（Synopsys Design Compiler）脚本模板

```tcl
# vsynth.tcl — 由 vsynth 生成 (Target: IC / Synopsys DC)
# Module  : <top_module>
# Library : <lib_setup_or_target_lib>
# Clock   : <period> ns

# ── 工艺库与环境配置 ────────────────────────────────────────────────────────────
# 若使用者提供了 setup 脚本，直接 source；否则显式设置 search_path / target_library / link_library
source <rel_path_lib_setup>
# 或：
# set_app_var search_path    [concat $search_path <lib_search_dirs>]
# set_app_var target_library [list <target_lib_dbs>]
# set_app_var link_library   [concat * $target_library <extra_link_dbs>]

define_design_lib WORK -path ./work

# ── 读入与展开 RTL ──────────────────────────────────────────────────────────────
analyze -format verilog [list \
    <rel_path_design1> \
    <rel_path_design2> \
    <rel_path_lib1> \
]
elaborate <top_module>
current_design <top_module>
link
check_design > check_design.rpt

# ── 时序与环境约束 ──────────────────────────────────────────────────────────────
# 若使用者提供了外部 SDC，使用 read_sdc；否则按确认周期施加基础时钟约束
create_clock -name <clock_name> -period <period> [get_ports <clock_port>]
# 可选补充（按使用者要求添加）：set_clock_uncertainty / set_input_delay / set_output_delay / set_operating_conditions

# ── 综合优化 ────────────────────────────────────────────────────────────────────
compile_ultra

# ── 报告输出 ────────────────────────────────────────────────────────────────────
report_area       -hierarchy > area.rpt
report_timing     -max_paths 100 -transition_time -nets -attributes -nosplit > timing_summary.rpt
report_qor        > qor.rpt
report_power      -hierarchy > power.rpt
report_constraint -all_violators > constraint_violators.rpt

exit
```

对于纯组合逻辑模块（无时钟），省略 `create_clock` 块。若使用者要求使用普通 `compile` 或指定额外编译选项（如门控时钟、扫描链综合选项），按使用者要求调整命令。

## Step 5 - 运行综合

在 `synth/<module>/` 目录内以批处理模式运行对应工具，并用 `grep` 审查日志（不要整文件读取）：

### 分支 A：FPGA（Vivado）

```bash
cd synth/<module>
vivado -mode batch -nolog -nojournal -source vsynth.tcl 2>&1 | tee vivado_run.log
```

- **错误（Errors）**：`grep -E '^(ERROR|CRITICAL WARNING):' vivado_run.log`。若有匹配项立即停止，修复后重跑，绝不进入 Step 6。
- **警告（Warnings）**：
  ```bash
  grep -cE '^WARNING:' vivado_run.log
  grep -E  '^WARNING:' vivado_run.log | grep -oE '\[[A-Za-z]+ [0-9]+-[0-9]+\]' | sort | uniq -c | sort -rn
  grep -E  '^WARNING:.*\[Synth 8-327\]' vivado_run.log   # 推断出锁存器等关键告警
  ```

### 分支 B：IC（Synopsys DC）

```bash
cd synth/<module>
dc_shell -f vsynth.tcl 2>&1 | tee dc_run.log
```

- **错误与链接失败（Errors）**：
  ```bash
  grep -E '^Error:|Unable to resolve reference|unresolved reference' dc_run.log
  ```
  若有匹配项（语法错误、库文件缺失、`link` 失败）立即停止，修复脚本或库路径后重跑，绝不进入 Step 6。
- **警告（Warnings）**：
  ```bash
  grep -cE '^Warning:' dc_run.log
  grep -E  '^Warning:' dc_run.log | grep -oE '\([A-Za-z0-9_-]+-[0-9]+\)' | sort | uniq -c | sort -rn
  grep -E  '^Warning:.*\((ELAB-311|LINT-52|LINT-1|LINT-2)\)' dc_run.log   # 推断锁存器、悬空/无驱动端口等关键告警
  ```

## Step 6 - 解析报告并计算 Fmax

综合成功运行后，按所选分支解析原始报告：

### 分支 A：FPGA（Vivado）

- **资源利用率（`utilization.rpt`）**：定位 `"Slice Logic"`、`"Block RAM / FIFO"`、`"DSP"` 汇总表，提取 LUT、FF、BRAM、DSP 的 `Used`、`Available` 与 `Utilization %`。
- **时序（`timing_summary.rpt`）**：定位 `"Design Timing Summary"`，提取 `WNS` 与 `TNS`。
- **功耗（`power.rpt`）**：提取片上总功耗（Total）、动态功耗（Dynamic）与静态功耗（Static），统一换算为 mW。

### 分支 B：IC（Synopsys DC）

- **面积（`area.rpt` / `qor.rpt`）**：提取 `Combinational area`、`Noncombinational area`、`Total cell area`（以及细胞数量 `Leaf Cell Count` / 宏单元面积 `Macro/Black Box area`，并在报告中注明工艺库面积单位，如 $\mu\text{m}^2$ 或库单位）。
- **时序（`qor.rpt` / `timing_summary.rpt`）**：提取目标时钟组的最大建立时间裕量（Setup `WNS` / `Critical Path Slack`）与 `TNS`（及违例路径数）。
- **功耗（`power.rpt`）**：提取 `Cell Internal Power` + `Net Switching Power`（合计为动态功耗 Dynamic）、`Cell Leakage Power`（静态/漏电功耗 Static）以及 `Total Power`，统一换算为 mW。

### Fmax 计算（两分支通用）

使用约束时钟周期与 Setup WNS 计算 Fmax：

```
Fmax (MHz) = 1000.0 / (clock_period_ns - WNS_ns)
```

当存在时序违例时，`WNS_ns` 为负值。若 `WNS >= 0`，时序状态报告为 **PASS**；否则报告为 **FAIL**。

该 Fmax 仅反映指定约束时钟域的关键路径。若设计包含多个时钟（见 Step 3），须在报告中注明各时钟域的约束情况及 Fmax 归属。

## Step 7 - 编写综合报告

使用下方模板写入 `synth/<module>/synth_report.md`（根据实际运行的分支保留对应的资源/面积章节，移除另一分支的占位章节）：

````markdown
# Synthesis Report: <module>

## 配置信息（Configuration）

| 项目 | 值 |
|------|----|
| 综合范围（Scope） | Single module / Full IP (<N> submodules) |
| 目标流程（Target Flow） | FPGA (Vivado) / IC (Synopsys DC) |
| 目标器件 / 工艺库（Part / Library） | <part_or_library> |
| 时钟约束（Clock Constraint） | <period> ns (<freq> MHz) |
| 综合模式（Synthesis Mode） | Out-of-Context (Vivado) / compile_ultra (DC) |
| 日期（Date） | <date>（当前日期） |

<!-- 分支 A (FPGA / Vivado) 使用本节，IC 分支请删除本节 -->
## 资源利用率（Resource Utilization）

| 资源 | 已用（Used） | 可用（Available） | 利用率（Utilization） |
|------|--------------|-------------------|-----------------------|
| LUT | | | % |
| FF | | | % |
| BRAM | | | % |
| DSP | | | % |

<!-- 分支 B (IC / Synopsys DC) 使用本节，FPGA 分支请删除本节 -->
## 面积统计（Area Summary）

| 指标 | 数值（单位：<工艺库面积单位>） |
|------|--------------------------------|
| 组合逻辑面积（Combinational Area） | |
| 时序逻辑面积（Noncombinational Area） | |
| 宏单元面积（Macro / Black Box Area） | |
| **总单元面积（Total Cell Area）** | |
| 单元总数（Leaf Cell Count） | |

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
| 静态 / 漏电功耗（Static / Leakage） | mW |
| **总功耗（Total）** | **mW** |

## 综合警告（Synthesis Warnings）

总计：<N> 条警告（若无警告则填 "None"）。

按消息代码分类：

| 数量（Count） | 代码（Code） | 含义（Meaning） |
|---------------|--------------|-----------------|
| | | |

需重点关注的推断类 / 结构类警告（引用原始日志行，若无则填 "None"）：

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
