---
name: vfill
description: 根据已批准的设计方案实现 Verilog 代码，随后执行静态检查与功能仿真
effort: medium
allowed-tools: Read, Write, Bash, Grep
---

# Verilog 编码器

## 概述

本指南定义了根据已批准的设计方案实现 Verilog 模块的工作流程。

开始之前，请先读取：

1. 目标 Verilog 源文件 — 获取其中的 `//@` 指导注释与端口声明
2. 设计方案文件 `./ddoc/<module_name>_proposal.md`（与需求文件位于同一目录）— 这是代码实现的权威依据（source of truth）

## 环境前提

| 工具     | 用途                                    | 检查命令            |
|----------|-----------------------------------------|---------------------|
| sg_shell | Synopsys SpyGlass RTL 静态检查（Lint）  | `sg_shell -version` |
| vlogan   | Synopsys VCS Verilog / SV 编译器        | `vlogan -ID`        |
| vcs      | Synopsys VCS 展开与仿真可执行文件生成   | `vcs -ID`           |

在运行任何 lint 或仿真步骤之前，先使用上述检查命令确认所需工具已安装。如果缺少某个必需工具，**立即停止并报告哪个工具不可用——绝不可伪造 lint、仿真或细化（elaboration）结果。** 在缺少工具的情况下仍可完成 Verilog 代码填充（步骤 1），但除非步骤 2 和步骤 3 实际执行，否则绝不可报告其已通过。（在 `vflow` 调度下运行时，依赖该工具的阶段将呈现为 `✗ BLOCKED (tool unavailable: <tool>)`。）

## 开始之前 — 重跑安全性

在编辑文件前，检查 `rtl/<module>.v` 中是否存在 `//@` 标记（这是 `vflow` 判断完成状态的依据，见 CodingStyle §18）：

| 状态 | 检测方式 | 执行动作 |
|-------|--------|--------|
| **骨架（Backbone）** | 存在 `//@` 标记 | 首次运行 — 完成代码实现，并将所有 `//@` 标记全部转换移除。 |
| **已填充（Already filled）** | 不再有 `//@` 标记 / 已包含实际逻辑 | 此前已实现过：不要从头重新填充。请以增量方式执行所需修改，**就地更新设计方案的 `## Implementation Notes (vfill)` 章节而非追加重复章节**，然后重新执行 lint 与仿真。 |

## 步骤 1 — 填充 Verilog 代码

基于以下依据完成目标 Verilog 源文件的编写：

- 已批准的设计方案文件
- `.claude/skills/shared/CodingStyle.md` 中定义的编码风格规范
- `.claude/skills/shared/DesignPatterns.md` 中的设计模式 — 当设计方案点名了某项模式（或骨架形态明显对应其中索引的某种模式）时，按该模式的规范形态构建代码并遵循其 **Ruling** 裁定，而不是另选一种虽然可行但风格不同的写法。仅根据当前模块调整信号名称、位宽与复位范围。

填充完成的文件属于可综合 RTL，因此必须**仅使用纯 Verilog-2005（IEEE 1364-2005）——严禁使用任何 SystemVerilog 语法结构**（CodingStyle §0），且文件顶部必须带有 `` `default_nettype none ``，并在末尾以 `` `default_nettype wire `` 恢复（CodingStyle §14）。

当目标模块调用了子模块时，遵循以下查阅顺序：

1. 首先阅读子模块文档——仅阅读其端口/参数章节，无需通读全文。文档可能位于 `./doc`、`./lib` 及其子目录，或 `./rtl`
2. 仅当文档信息不足时，才去阅读子模块的 RTL 代码

除非确需补充理解接口或行为细节，否则不要阅读子模块 RTL 代码。

完成 Verilog 代码编写后：

1. 将设计更新与重要说明记录到设计方案的 `## Implementation Notes (vfill)` 章节中（由 `vdesign` 预置为空；若旧版设计方案缺少该章节则补加）。仅在该章节内写入，重跑时就地更新——`vdesign` 的重跑安全检查正是通过判断此章节是否有内容来识别已填充模块的。这些信息有助于理解模块的功能与行为，并可在调试阶段提供参考。
2. **将模块文档校准至实际实现（as-built）。** `doc/<module>.md` 是由 `vdesign` 按*预期*值撰写的；若实际实现存在偏差——如实际延迟或流水线深度、复位值、协议细节、寄存器字段或访问类型——请将受影响的章节（`ModuleDocContract`，尤其是 Timing §6 与 Register Map §9）更新为**实际实现**的行为。模块文档存在的全部意义就是替代阅读 RTL；一旦实现发生偏移而文档仍停留在预期状态，就会悄无声息地破坏所有下游使用者（`vtestgen`、`vdoc`）。若无偏差，则无需修改。
3. 将所有 `//@` 指导注释转换为普通的 `//` 注释。

## 步骤 2 — 代码静态检查与清理

分两轮执行检查。两轮均须通过后方可进入仿真阶段。

请在临时工作目录（例如 `./tb/<module_name>`，即步骤 3 仿真所使用的同一目录）下执行这些命令，以便 `sg_shell` / `vlogan` / `vcs` 将中间工程目录与日志文件输出到该目录，而不会污染代码仓库根目录。所有 RTL/库文件路径均相对于该工作目录指定。

将每个工具的输出重定向至日志文件，并且**仅回读包含问题发现的行**，切勿读取完整日志：

### 第一轮 — Synopsys SpyGlass

按照 `.claude/skills/shared/HierarchyFilelist.md` 中的遍历流程构建 `<rtl_files>` 显式列表，在 `./tb/<module_name>` 下生成临时 `lint.tcl`（读入全部 RTL/库文件、设置顶层 `set_option top <top_module>`、运行 `current_goal lint/lint_rtl` 与 `run_goal`、导出 `write_report moresimple > spyglass_lint.rpt`；若项目存在 `.awl` waiver 文件则一并 `read_file -type awl`）：

```bash
sg_shell -tcl lint.tcl 2>&1 | tee lint.log
# 随后仅检查错误与告警：
grep -nE '^Error' lint.log
grep -nE 'Error|Warning' spyglass_lint.rpt
```

### 第二轮 — Synopsys VCS 编译与展开预检

以纯 Verilog-2005 模式执行编译与展开检查（其中 `<rtl_files>` 为按照 `.claude/skills/shared/HierarchyFilelist.md` 遍历构建的全部 Verilog 源文件显式列表，优先搜索 `./rtl/`，其次搜索 `./lib/`，去重并对缺失子模块报告硬错误）：

```bash
vlogan -full64 -kdb +v2k <rtl_files> 2>&1 | tee vcs_lint_compile.log
vcs -full64 -kdb +lint=TFIPC-L -top <top_module> -o simv_lint 2>&1 | tee vcs_lint_elab.log
# 随后仅检查错误与告警：
grep -nE 'Error|Warning' vcs_lint_compile.log vcs_lint_elab.log
```

对于单个小型模块，文件列表遍历非常简短，因此无需生成持久化的 filelist 文件——该产物归属于 IP 级技能。

### 步骤 2A — 解决 Lint 问题

审查两个工具报告的全部警告与错误。

针对每一条警告或错误：

1. 判断其成因：是 RTL 代码错误、缺失文件、缺失包含路径，还是有意为之的设计行为。
2. 提出修复方案。
3. 若确认为有意为之的设计行为且经批准豁免，必须写入 SpyGlass `.awl` waiver 文件中显式屏蔽并注明理由。
4. 仅在修复不与已批准设计冲突的前提下应用修改。

SpyGlass waiver 示例：

```tcl
waive -rule <RULE_ID> -file "<rel_path_to_v_file>" -comment "<豁免原因>"
```

应用所有拟定的修复后，重新运行未通过的那一轮检查并重新 grep 其日志——切勿在每次迭代时重复打印整份日志。

循环执行上述流程，直至满足以下条件：

- 两个工具均无残留的错误
- 若仍有残留警告，均已在 `.awl` 中显式豁免并给出明确理由，且在不改变预期设计的前提下无法安全消除

严禁悄无声息地忽略任何警告。

## 步骤 3 — 功能仿真

在 `./tb/<module_name>` 目录下生成自检测试平台（self-checking testbench）文件 `<module_name>_tb.sv`。所有编译与仿真命令都必须在该目录内运行。测试平台属于验证代码，因此采用 SystemVerilog（`.sv`）编写——按 CodingStyle §0 规定 `tb/` 目录下允许使用 SystemVerilog；仅可综合 RTL 被限制为 Verilog-2005。

测试平台必须满足以下要求：

- 覆盖已批准设计中的每一个工作场景
- 将实际输出与期望值比对，出现不匹配时使用 `$error` 报错
- 结束时必须精确打印唯一一个判定标记（见 CodingStyle §19）：当所有场景全部通过时打印 `[FINISH] PASS`，任意场景出现不匹配时打印 `[FINISH] FAIL`——随后调用 `$finish`。这是唯一的机器可读结果；诊断上下文信息应打印在 `[ERROR] time= ...` 行中，不要混入判定行。

在 `./tb/<module_name>` 目录内使用 Synopsys VCS 运行仿真（RTL 与 TB 分开调用 `vlogan` 编译以严格维持语言隔离）。所有路径必须相对于该目录——RTL 目录使用 `../../rtl`，库目录使用 `../../lib`。

```bash
vlogan -full64 -kdb +v2k <rtl_files>
vlogan -full64 -kdb -sverilog <testbench_file>
vcs -full64 -kdb -debug_access+all -timescale=1ns/1ps <testbench_module> -o simv
./simv | tee sim.log
```

测试平台可能会打印大量 `$display` 日志行，但真正重要的是结果：仅回读 `grep -nE '\[ERROR\]|\[FINISH\]' sim.log`，不要读取完整日志。这正是 `[FINISH]`/`[ERROR]` 约定的意义所在。修复后重跑时，同样只重新 grep——不要整份重新读入日志。

为方便用户后续复现仿真，请将上述命令写入脚本 `./tb/<module_name>/run.sh` 并直接运行该脚本，而不是临时逐条手动敲命令。

### 步骤 3A — 解决仿真失败

针对每一个失败的测试场景：

1. 判断故障位于 RTL 还是测试平台。
2. 提出修复方案。
3. 仅在修复不与已批准设计冲突的前提下应用修改。

循环迭代，直至所有场景全部通过。

## 步骤 4 — 自检

在宣布模块完成之前逐项确认——这是 `vflow` 依赖的交接条件：

- [ ] `rtl/<module>.v` 中已无任何残留的 `//@` 标记（哪怕遗漏一条也会导致 `vflow` 一直停留在 IN PROGRESS 状态——见 CodingStyle §18）。
- [ ] 仅使用 Verilog-2005，且首尾带有 `` `default_nettype none `` / `` wire `` 成对保护（§0、§14）。
- [ ] SpyGlass 与 VCS 两轮检查均干净通过；所有保留警告均有 `.awl` waiver 记录及明确理由。
- [ ] 功能仿真通过全部场景；`./tb/<module_name>/run.sh` 可完整复现仿真运行。
- [ ] 设计方案中的实现笔记已更新且仅此一份（无重复追加——参见“重跑安全性”）。
- [ ] `doc/<module>.md` 与**实际实现（as-built）**行为完全一致——包括延迟、复位值、寄存器映射表——凡实现偏离原方案之处均已同步更新。

若某个工具不可用，请如实报告哪项检查未能运行——切勿将其标记为已通过。

## 已知问题与修复记录

本节记录运行本技能过程中遇到的问题及其解决方法，用于避免重复犯错。

<!-- Add entries below as issues are discovered. Format:
### [Tool] - <简短问题标题>
**现象（Symptom）：** 观察到的表现
**原因（Cause）：** 根本原因
**修复（Fix）：** 采取的解决措施
-->
