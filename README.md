# rtl-skills（中文版）

这是一套 [Claude Code](https://claude.com/claude-code) 的 **skills** 和 **agents** 集合，用于自动化完整的 RTL/Verilog 设计流程——从一份单页的 IP 需求文档出发，一路推进到完成综合、测试和文档编写的硬件设计。

将它们放入你的 Verilog 项目后，Claude 便能完成 IP 架构设计、编写 RTL 代码、执行 Lint 与仿真、构建自检测试平台、运行回归测试、调试故障、使用 Vivado 进行综合并生成文档——每一步都由职责单一、便于审查的 skill 驱动。

## 仓库包含内容

| 路径 | 内容说明 |
|------|----------|
| `skills/` | 每个 skill 对应一个文件夹，内含 `SKILL.md`，定义工作流、输入与输出 |
| `agents/` | Agent 定义文件（`*.yaml`），将多个 skills 打包为特定角色，并指定所用模型和对话轮次预算（turn budget） |
| `skills/shared/` | 跨 skill 的公共契约：编码风格、模块文档格式、层级文件列表（hierarchy filelist）规则 |
| `CLAUDE.md` | 项目说明文件，描述接入此流程的项目应遵循的目录结构与规范 |

## 设计流程

```
ip_req.md
  │
  ├─[varch]────► ddoc/<submodule>_req.md   （每个子模块一份）+ rtl/<ip>_top.v 顶层骨架
  ├─[vdesign]──► rtl/<module>.v 代码骨架 + ddoc/<module>_proposal.md + doc/<module>.md
  ├─[vfill]────► rtl/<module>.v 完整实现 + tb/<module>/（Lint + 仿真）
  ├─[vflow]────► flow_status.md            （实时阶段完成状态快照与流程编排）
  ├─[vsynth]───► synth/<module>/           （FPGA: Vivado / IC: Synopsys DC：资源或面积、Fmax、功耗）
  ├─[vtestgen]─► tb/<ip>/                  （CPU 总线测试平台工程 + 自检测试用例）
  ├─[vtestrun]─► issue/<ip>/               （回归测试结果 + 逐项失败报告）
  ├─[vdebug]───► issue/<ip>/debug_*.md     （根因诊断，不提出修改方案）
  └─[vdoc]─────► doc/<ip>.md               （完整的 IP 集成文档）
```

## Skills（技能）

| Skill | 用途 |
|-------|------|
| `varch` | 将 IP 需求拆分为子模块，定义接口，生成架构文档、各子模块需求文档以及顶层代码骨架 |
| `vdesign` | 根据需求文件生成设计方案（proposal）、模块文档，以及带有 `//@` 指导标记的 RTL 代码骨架 |
| `vfill` | 根据已批准的设计方案实现 Verilog 代码，随后执行 Lint 检查与仿真 |
| `vexplain` | 根据任意 RTL 模块的 Verilog 源码生成模块文档 |
| `vdoc` | 将各个子模块的文档汇总为一份完整的 IP 级文档 |
| `vsynth` | 支持 FPGA（Vivado）和 IC（Synopsys DC）综合单个模块或整个 IP；报告资源利用率/面积、Fmax 与功耗 |
| `vtestgen` | 搭建基于 Makefile 驱动、由 CPU 总线控制的测试平台工程，并生成自检测试用例 |
| `vtestrun` | 运行 `tc_list.md` 中的所有测试用例，收集结果，并为每项失败用例撰写问题报告 |
| `vdebug` | 沿 RTL 层级追踪失败信号，归类根因，输出调试报告 |
| `vflow` | 扫描项目状态，生成 `flow_status.md`，并端到端编排整个设计流程 |

## Agents（智能体）

Agent 将一个或多个 skills 打包成一个角色，并绑定固定的模型与轮次预算。

| Agent | 模型 | Skills | 用途 |
|-------|------|--------|------|
| `rtl-architect` | Opus | varch, vexplain | 将 IP 需求拆分为子模块 |
| `rtl-designer` | Opus | vdesign | 生成设计方案、文档和 RTL 骨架 |
| `rtl-coder` | Opus | vfill | 实现代码、执行 Lint 与仿真 |
| `rtl-documentation` | Opus | vdoc, vexplain | 构建完整的 IP 文档 |
| `rtl-synthesizer` | Sonnet | vsynth | 综合模块或 IP 并生成报告 |
| `rtl-tester` | Opus | vtestgen, vtestrun | 生成 IP 测试用例、运行测试并报告失败 |
| `rtl-debugger` | Opus | vdebug, vexplain | 追踪 RTL 信号路径直至定位根因 |
| `rtl-orchestrator` | Opus | vflow + all skills | 带检查点（checkpoints）和调试循环地驱动完整流程 |

## 约定与规范

- **RTL 中的 `//@` 标记**是提供给 `vfill` 的设计指导注释；其语法与生命周期定义在 `skills/shared/CodingStyle.md` 中。
- **可综合 RTL**（`rtl/`、`lib/`）必须符合 Verilog-2005（IEEE 1364-2005）标准。`tb/` 目录下的测试平台可使用 SystemVerilog（`.sv`）。
- **复位（Reset）** 采用**异步复位、同步释放**，默认低电平有效（`rst_n`），多时钟域须为各时钟域独立配备复位同步器。
- **模块文档**遵循 `skills/shared/ModuleDocContract.md` 规范，确保无需阅读 RTL 源码即可使用。
- **测试用例判定**必须以 `[FINISH] PASS` / `[FINISH] FAIL` 结尾；通过与否仅依据该标记判定。
- 每个 skill 都在 Prerequisites 表中列出了所需的外部工具（SpyGlass `sg_shell`、VCS `vlogan`/`vcs`、Vivado、Design Compiler `dc_shell`）。如果缺少工具，skill 会停止并如实报告，而不会伪造结果。

## 前置依赖

- Claude Code（运行于 Linux 服务器环境，支持 Bash 与 GNU Make）
- 静态检查：**Synopsys SpyGlass**（`sg_shell`，供 `vfill` 使用）
- 仿真器：**Synopsys VCS**（`vlogan`/`vcs`，供 `vfill`、`vtestgen`、`vtestrun`、`vdebug` 使用）
- **Vivado**（FPGA 综合）或 **Synopsys Design Compiler**（IC 综合，供 `vsynth` 使用）

Skills 支持优雅降级：如果某个必需工具未安装，受影响的阶段会被标记为阻塞（blocked），其余流程仍可继续。

## 快速开始

1. 让 Claude Code 能够加载这些 skills 和 agents（例如将 `skills/` 和 `agents/` 复制到项目的 `.claude/` 目录，或在你的配置中引用本仓库）。
2. 将 `CLAUDE.md` 复制到你的 RTL 项目中，使目录布局和规范自动生效。
3. 编写顶层 IP 需求文档（`ip_req.md`），然后运行 `varch` 开始——或者直接将整个任务交给 `vflow` / `rtl-orchestrator` agent 端到端驱动。

## 快速上手演练

在 Claude Code 中调用 skill（输入 `/<skill>` 或直接让 Claude 运行它）。一个典型 IP 的开发步骤如下：

1. **编写需求。** 在 `ddoc/<ip>_req.md` 中用通俗文字写一份 IP 规格说明——包括接口、寄存器和行为描述。这是唯一需要你手动编写的文件。

2. **架构设计** — `/varch ddoc/<ip>_req.md`
   将 IP 拆分为子模块，并生成 `ddoc/<ip>_arch.md`（结构单一事实来源）、每个模块的 `ddoc/<submodule>_req.md` 以及 `rtl/<ip>_top.v` 顶层骨架。你可以编辑架构文档并重新运行来调整设计。

3. **设计每个子模块** — `/vdesign ddoc/<module>_req.md`
   生成设计方案（`ddoc/<module>_proposal.md`）、模块文档以及包含 `//@` 指导标记的 RTL 骨架。**继续之前请先审查设计方案。**

4. **代码实现** — `/vfill rtl/<module>.v`
   依据批准的设计方案补全 Verilog 代码，随后在 `tb/<module>/` 下执行 Lint 检查和单元测试仿真。

5. **测试 IP** — 先 `/vtestgen` 再 `/vtestrun`
   `vtestgen` 会在 `tb/<ip>/` 下搭建由 CPU 总线驱动的测试平台及自检测试用例；`vtestrun` 会运行全部用例，并将通过/失败结果及逐条失败报告写入 `issue/<ip>/`。

6. **调试失败用例** — `/vdebug issue/<ip>/issue_NNN_<name>.md`
   将失败信号一路追踪到根因并撰写调试报告（仅做诊断，不自动修改代码）。随后回到 `vfill` 应用修复，再重新运行 `vtestrun`。

7. **综合** — `/vsynth <module>`
   选择 FPGA（Vivado）或 IC（Synopsys DC）分支并指定器件/工艺库与时钟周期，在 `synth/<module>/` 下报告资源利用率或面积、Fmax 和功耗。

8. **生成文档** — `/vdoc`
   将所有子模块文档聚合为单一的 `doc/<ip>.md`。

### 让 Agent 自动驱动整个流程

无需手动逐一执行上述步骤，你可以直接将 IP 交给编排器（orchestrator），让它自动管理依赖关系以及“调试→修复→重测”循环：

```
Use the rtl-orchestrator agent to take ddoc/<ip>_req.md through the full flow.
```

它会运行 `vflow` 扫描项目状态、写入 `flow_status.md`，并按顺序调用各个 skill，在需要人工审查的检查点暂停。你也可以随时单独运行 `/vflow` 查看已完成进度和下一步操作。

> 提示：所有 skills 均支持断点续跑且基本幂等——重新运行某一步会从当前状态继续，而不是推倒重来，因此可以放心迭代。

## 许可证

基于 [Apache License 2.0](LICENSE) 协议开源。
