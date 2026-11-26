# RTL 设计项目

## 项目概览

这是一个使用 Verilog 开发硬件模块的 RTL 设计项目。
项目包含 RTL 源代码、可复用的库模块、开发过程中生成的文档，以及用于仿真和综合的工程文件。

## 项目目录结构

```text
.
├── CLAUDE.md              // 项目说明文件（本文件）
├── flow_status.md         // 实时阶段完成状态快照（由 vflow 写入）
├── ddoc/                  // 各子模块需求文件，作为 vdesign 的输入
├── doc/                   // 生成的模块文档和 IP 级文档
├── lib/                   // 可复用的 RTL 库模块
│   ├── module_1.v         // 单文件库模块
│   ├── module_1.md        // module_1 的文档
│   └── module_2/          // 多文件库模块
│       ├── module_2.v     // 顶层 RTL
│       ├── any.v          // module_2 使用的子模块
│       └── module_2.md    // module_2 的文档
├── rtl/                   // 本项目开发的 RTL 代码
│   ├── module_m.v
│   └── module_n.v
├── tb/                    // 测试平台
│   ├── <module>/          // 由 vfill 生成的单元测试平台
│   │   └── <module>_tb.sv //   （实现阶段用于各子模块的 Lint/仿真）
│   └── <ip>/              // 由 vtestgen 搭建的 IP 级测试平台工程
│       ├── Makefile       //   顶层调度器，自动发现 tb_*.sv
│       ├── script/
│       │   ├── library.mk //   各测试用例的 Synopsys VCS 构建规则
│       │   └── rtl.f      //   自动生成的 RTL 层级文件列表
│       ├── clock.vh       //   参数化时钟 + 异步复位同步释放生成器
│       ├── dut.vh         //   寄存器映射、DUT 例化、CPU BFM 任务与序列
│       ├── sti_<iface>.sv //   每个数据接口对应的 CPU 可控激励驱动器
│       ├── sco_<iface>.sv //   每个流式输出对应的 CPU 可控记分板（可选）
│       ├── tb_<name>.sv   //   自检测试用例（仅通过 CPU 总线控制）
│       ├── tc_list.md     //   带状态的测试用例索引
│       └── sim/<tc>/      //   一次性构建目录（编译/例化/仿真日志）
├── issue/                 // 失败报告与调试报告
│   └── <ip_name>/
│       ├── issue_NNN_<tcname>.md   // 失败上下文（vtestrun 生成）
│       ├── debug_NNN_<tcname>.md   // 根因诊断（vdebug 生成）
│       ├── run_summary.md          // 总体通过/失败统计
│       └── debug_summary.md        // 跨问题的根因归类汇总
├── synth/                 // 由 vsynth 生成的综合输出（FPGA: Vivado / IC: Synopsys DC）
│   └── <module>/
│       ├── vsynth.tcl     // Vivado 或 Synopsys DC 综合脚本
│       ├── utilization.rpt / area.rpt
│       ├── timing_summary.rpt
│       ├── power.rpt
│       └── synth_report.md
└── prj/                   // 仿真与综合工程文件
```

- `./rtl` 中的每个模块都必须有对应的 `./doc/<module>.md`。
- `./lib` 中的每个模块都必须在同一文件夹内包含 `<module>.md`。
- 各子模块需求文件存放在 `./ddoc/<module>_req.md`（模块名为去掉 `_req` 后缀的基础名称）。
- 设计方案文件与需求文件并列存放：`./ddoc/<module>_proposal.md`。
- 供其他工作参考的设计文档存放在 `./doc/<module>.md`。
- 顶层集成骨架 `./rtl/<ip>_top.v` 归 `varch` 管理。`vdesign` 仅生成子模块骨架 `./rtl/<module>.v`，绝不可创建或覆盖 `<ip>_top.v`。

## 设计工作流

```
ip_req.md
  │
  ├─[varch]──► ddoc/<submodule>_req.md  （每个子模块一份）
  │            rtl/<ip>_top.v           （顶层例化骨架）
  │
  ├─[vdesign]─► rtl/<module>.v          （含 //@ 指导标记的代码骨架）
  │             ddoc/<module>_proposal.md（架构 + 算法方案）
  │             doc/<module>.md         （模块文档）
  │
  ├─[vfill]──► rtl/<module>.v           （完整实现）
  │            tb/<module>/             （测试平台 + 仿真）
  │
  ├─[vflow]───► flow_status.md          （实时阶段完成状态快照）
  │
  ├─[vsynth]──► synth/<module>/vsynth.tcl        （综合脚本）
  │             synth/<module>/synth_report.md   （资源利用率、Fmax、功耗）
  │
  ├─[vtestgen]► tb/<ip>/{Makefile,script/,clock.vh,dut.vh}（测试平台工程）
  │             tb/<ip>/sti_<iface>.sv          （CPU 可控激励驱动器）
  │             tb/<ip>/tb_<name>.sv            （自检测试用例，仅通过 CPU 总线）
  │             tb/<ip>/tc_list.md              （测试用例索引）
  │
  ├─[vtestrun]► issue/<ip>/issue_NNN_<name>.md   （逐项失败报告）
  │             issue/<ip>/run_summary.md        （总体通过/失败汇总）
  │
  ├─[vdebug]──► issue/<ip>/debug_NNN_<name>.md  （根因诊断报告）
  │             issue/<ip>/debug_summary.md      （批量：根因归类汇总）
  │
  └─[vdoc]────► doc/<ip>.md             （完整 IP 集成文档）
```

## 可用 Skills

| Skill     | 用途 |
|-----------|---------|
| `varch`   | 将 IP 需求拆分为子模块；生成各子模块 `ddoc/` 需求文件与顶层骨架 |
| `vdesign` | 根据需求文件生成设计方案、模块文档和带 `//@` 指导标记的 RTL 骨架 |
| `vfill`   | 根据已批准的设计方案实现 Verilog 代码，随后执行 Lint 检查与仿真 |
| `vexplain`| 根据任意 RTL 模块的 Verilog 源码生成模块文档 |
| `vdoc`    | 将所有子模块文档汇总为一份 IP 级完整文档 |
| `vsynth`  | 支持 FPGA（Vivado）与 IC（Synopsys DC）综合单个模块或完整 IP；报告资源/面积、Fmax 与功耗 |
| `vtestgen`| 生成全面的 IP 级自检测试用例，并输出 `tc_list.md` |
| `vtestrun`| 运行 `tc_list.md` 中的所有测试用例；将逐项失败报告写入 `./issue/` |
| `vdebug`  | 沿 RTL 层级追踪失败信号，分类定位根因并输出调试报告 |
| `vflow`   | 扫描项目状态，生成 `flow_status.md`，并编排完整的设计流程 |

## 可用 Agents

| Agent              | 模型   | Skills             | 用途 |
|--------------------|--------|--------------------|---------|
| `rtl-architect`    | Opus   | varch, vexplain    | 将 IP 需求拆分为子模块 |
| `rtl-designer`     | Opus   | vdesign            | 生成设计方案、文档和 RTL 骨架 |
| `rtl-coder`        | Opus   | vfill              | 实现代码、执行 Lint 与仿真 |
| `rtl-documentation`| Opus   | vdoc, vexplain     | 构建完整的 IP 文档 |
| `rtl-synthesizer`  | Sonnet | vsynth             | 综合模块或 IP 并生成综合报告 |
| `rtl-tester`       | Opus   | vtestgen, vtestrun | 生成 IP 测试用例、运行测试并报告失败 |
| `rtl-debugger`     | Opus   | vdebug, vexplain   | 追踪 RTL 信号路径直至定位根因并撰写调试报告 |
| `rtl-orchestrator` | Opus   | vflow + all skills | 带检查点和调试循环端到端驱动完整流程 |

## 约定与规范

- RTL 文件中的 `//@` 注释是供 `vfill` 使用的设计指导标记。在实现完成前不要删除它们。其语法和生命周期定义在 `.claude/skills/shared/CodingStyle.md` 中。
- 编码风格规范定义在 `.claude/skills/shared/CodingStyle.md` 中。
- 模块文档必须遵循 `.claude/skills/shared/ModuleDocContract.md`，确保无需阅读 RTL 代码即可使用文档。
- 复位（Reset）：采用**异步复位、同步释放**（低电平有效 `rst_n`）；每个时钟域须配备独立的复位同步器，多时钟域跨时钟传输遵循 `.claude/skills/shared/CodingStyle.md` §15。
- `rtl/` 和 `lib/` 中的可综合代码必须兼容 Verilog-2005（IEEE 1364-2005）——禁止使用 SystemVerilog（IEEE 1800）语法结构。`tb/` 目录下的测试平台代码例外，可以使用 SystemVerilog（`.sv`）；详见 `.claude/skills/shared/CodingStyle.md`。
- IP 级测试用例必须以判定标记 `[FINISH] PASS` / `[FINISH] FAIL` 结束；`vtestrun` 和测试平台 Makefile 仅根据该标记判定通过或失败。
- 外部工具可用性：每个 skill 都在 Prerequisites 表中列出了所需工具。如果缺少必需工具（SpyGlass `sg_shell`、VCS `vlogan`/`vcs`、Vivado、`dc_shell`），请停止并报告缺失的工具——绝不伪造 Lint、仿真或综合结果。在 `vflow` 中，将受依赖的阶段标记为 `✗ BLOCKED (tool unavailable: <tool>)`，并继续扫描其他阶段。
