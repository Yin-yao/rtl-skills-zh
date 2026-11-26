---
name: vtestgen
description: 为 IP 搭建基于 Makefile 驱动、由 CPU 总线控制的测试平台工程，生成完备的自检测试用例集，使用 make 逐一验证，并输出测试用例清单
---

# Verilog 测试用例生成器

## 概述

本技能分两个阶段构建 IP 级测试环境：

- **Phase A — 搭建测试平台工程框架。** 解析 `<ip>_top`，然后在 `tb/<ip>/` 下生成一个可复用的、由 Makefile 驱动的仿真工程：包含构建系统、时钟/复位生成器、DUT 例化核心、CPU 总线 BFM 任务，以及为每个数据接口配备一个可由 CPU 控制的激励驱动器。
- **Phase B — 规划并生成测试套件。** 围绕六个必选测试类别规划测试用例，将每个用例编写为轻量级 `tb_*.sv`（**仅通过 CPU 总线**驱动整个测试平台），使用 `make` 逐一验证，并生成 `tc_list.md`。

`vtestrun` 后续将通过同一份 Makefile 执行该测试套件。

输入为一个 IP 名称。输出包括：

```
tb/<ip>/Makefile              顶层调度 Makefile（自动发现 tb_*.sv）
tb/<ip>/script/library.mk     单测试用例的 xvlog/xelab/xsim 构建规则
tb/<ip>/script/rtl.f          生成的 RTL 层次化文件列表
tb/<ip>/script/skip.list      被跳过的测试用例名称列表，Makefile 会将其排除
tb/<ip>/clock.vh              参数化时钟与同步复位生成器
tb/<ip>/dut.vh                寄存器映射、DUT 信号与例化、sti 例化、CPU BFM 任务与通用序列
tb/<ip>/sti_<iface>.sv        每个数据接口对应的可由 CPU 控制的激励驱动器
tb/<ip>/sco_<iface>.sv        每个可校验数据流输出对应的可由 CPU 控制的计分板（可选）
tb/<ip>/tb_<name>.sv          自检测试用例（仅通过 CPU 总线控制）
tb/<ip>/tc_list.md            带状态的测试用例索引清单
tb/<ip>/sim/<tc>/             临时仿真构建目录
```

所有产物的模板文件均位于本 SKILL.md 同级的 `templates/` 目录下。请将其视为标准结构，并根据解析出的 IP 信息填充其中的 `{{...}}` 占位符。测试平台代码使用 SystemVerilog（`.sv`）——`tb/` 目录下允许使用 SystemVerilog（参见 `.claude/skills/shared/CodingStyle.md`）。

**核心设计原则 — CPU 总线是唯一的控制平面。** 每个测试用例都仅使用 `cpu_write` / `cpu_read` / `cpu_read_check`（以及在 `dut.vh` 中基于它们构建的高层序列）驱动整个测试平台。DUT 通过 CPU 总线进行配置；流量发生器位于独立的 `sti_*.sv` 模块中，且其本身也是 CPU 总线从设备，因此测试脚本同样使用 `cpu_write` 配置并启动激励。

## 前置条件

| 工具  | 用途             | 检查命令          |
|-------|------------------|-------------------|
| xvlog | 编译 / 静态检查  | `xvlog --version` |
| xelab | 展开（elaborate）| `xelab --version` |
| xsim  | 仿真             | `xsim --version`  |
| make  | 构建编排         | `make --version`  |

如果缺少任何必需工具，请直接报告并停止——严禁伪造验证结果。

---

# Phase A — 搭建测试平台工程框架

## Step A1 - 理解 IP 并解析顶层模块

在生成任何文件之前，先阅读以下文档与代码：

1. `./doc/<ip>.md` — 完整的 IP 行为说明、架构设计、接口协议及寄存器映射。
2. `./rtl/<ip>_top.v` — 精确的顶层端口列表、信号名称和位宽。

解析顶层模块端口声明并对每个端口进行**分类**：

| 类别                     | 识别方式 | 测试平台处理方式 |
|--------------------------|----------|------------------|
| clock（时钟）            | 名称匹配 `clk*` / `*_clk` | 在 `clock.vh` 中生成，周期参数为 `T_<NAME>` |
| reset（复位）            | 名称匹配 `rst*` / `*_rst*` / `*_n` | 在 `clock.vh` 中生成同步复位 |
| CPU bus（CPU 总线）      | `*cpu*`，或 `*_we`/`*_oe`/`*_addr`/`*_din`/`*_dout`，或类 APB/AXI-Lite 接口组 | 连接到 `cpu_*` 及 BFM 任务；构建寄存器映射 |
| data-plane in（数据面输入） | 其余输入信号（valid/data/sof/eof/...），按前缀分组 | 由 `sti_*.sv` 模块驱动 |
| data-plane out / status（数据面输出/状态） | 其余输出信号 | 状态输出：通过 CPU 可读状态寄存器校验。**流式（stream）**输出（连续的 `valid`/`data` 拍）需配备 `sco_*.sv` 计分板（Step A6）进行逐拍校验 |

同时提取所有**参数**（名称 + 默认值，例如 `DATA_W`、`ID_BIT`、`RS_LV`）。

如果该 IP **没有** CPU 总线，仍需在测试平台中生成 CPU 总线作为 `sti_*` 驱动器的控制平面，并将 DUT 的数据端口直接连接到 sti 输出或观测逻辑。请向用户说明此情况。

在生成任何文件**之前**，先呈现一份简短的解析摘要（参数、端口分类、识别出的时钟、识别出的数据接口 → 规划的 `sti_*` 驱动器、识别出的流式输出 → 规划的 `sco_*` 计分板）。根据用户反馈进行调整。

## Step A2 - 创建目录骨架、拷贝构建系统并生成 rtl.f

创建目录 `tb/<ip>/` 和 `tb/<ip>/script/`（`sim/` 目录由 Makefile 按需创建）。严禁删除已有文件；如果 `Makefile` / `script/library.mk` 已存在，请与模板做差异对比（diff），仅提示是否更新，不可静默覆盖。

原样拷贝：
- `templates/Makefile`   → `tb/<ip>/Makefile`
- `templates/library.mk` → `tb/<ip>/script/library.mk`

基于 `templates/rtl.f` 生成 `tb/<ip>/script/rtl.f`：按照 `.claude/skills/shared/HierarchyFilelist.md` 遍历 `<ip>_top` 的例化层次结构，以 `RTL_FILES += $(RTL_FOLDER)/...` 或 `$(LIB_FOLDER)/...` 的形式列出所有必需文件，且顶层模块置于最前。两份 Makefile 均会 `include` 该片段，因此它是编译文件列表的唯一事实来源（禁止使用通配符展开）。

## Step A3 - 生成 `tb/<ip>/clock.vh`

展开 `templates/clock.vh`：为每个识别出的时钟生成一个 `always` 翻转块（周期为 `T_<NAME>`），为每个时钟域生成一个使用 `RS_LV` 的同步复位（有效电平 = `RS_LV`，经过 `10*T_<NAME>` 后释放）。其中一个时钟作为“系统”时钟（`{{SYS_CLK}}`，供看门狗/运行时长使用）；CPU 总线使用 `{{CPU_CLK}}`（两者可以是同一个时钟）。

## Step A4 - 生成 `tb/<ip>/dut.vh`

展开 `templates/dut.vh`：

- `{{REGISTER_MAP}}` — 为每个 CPU 寄存器生成 `localparam REG_<NAME> = 20'h..;`。实际地址取自 `doc/<ip>.md` 或 RTL 译码逻辑；如果尚不存在，则输出带有明确标记的 TODO 块并附带示例寄存器。
- `{{DUT_SIGNALS}}` — 以精确的位宽和名称声明每个 DUT 端口：由测试平台驱动的输入和 CPU 总线声明为 `reg`/由任务控制，DUT 输出声明为 `wire`，数据面输入声明为 `wire`（由 sti 模块驱动）。
- `{{DUT_PARAM_MAP}}` / `{{DUT_PORT_MAP}}` — `.NAME(value)` 连接行；将 CPU 端口组连接到 `cpu_*`，数据面端口连接到对应的 `sti_*` 输出，时钟/复位连接到生成的对应信号。DUT 的读数据输出连接到 `dut_cpu_dout` 线网，以便进行多路选择。
- `{{STI_INSTANCES}}` — 每个 `sti_*.sv` 对应一个实例（Step A5），各自在 **`0x100` 字地址窗口**上分配唯一的 `STI_ADDR`（`STI_BASE`、`STI_BASE+'h100` 等），共享 CPU 总线。**将 `RS_LV`（以及 `DATA_W`）绑定为 DUT 的参数值**，使驱动器按照 DUT 的复位极性复位——若 DUT 为 `RS_LV=1` 而驱动器保持默认 `RS_LV=0`，该驱动器将在整个仿真期间一直处于复位状态。
- `{{SCO_INSTANCES}}` — 每个 `sco_*.sv` 对应一个实例（Step A6），各自在 **`0x100` 字地址窗口**上分配唯一的 `SCO_ADDR`（`SCO_BASE`、`SCO_BASE+'h100` 等），共享 CPU 总线并旁路监听（tap）DUT 输出。与 sti 驱动器一样，**将 `RS_LV`（以及 `DATA_W`）绑定为 DUT 的参数值**。若未生成计分板，则留空（并移除 `SCO_BASE`）。
- **每个从设备独占 256 字（`0x100`）地址窗口**，以确保其内部寄存器——包括随位宽变化、跨越 `NW = DATA_W/32` 个字的载荷（payload）/捕获（capture）寄存器——绝不会越界覆盖到下一个从设备的基址（支持 `DATA_W` 最高至 8192）。保持所有从设备基址按 `0x100` 对齐，且所有按字寻址的载荷寄存器位于各自窗口之内。
- `{{STI_DOUT_OR}}` / `{{SCO_DOUT_OR}}` — 将各 sti / sco 实例的 `*_dout` 相或后接入读数据多路选择器。当对应分组为空时，用 `32'h0` 替代该项。
- `{{CPU_CLK}}` / `{{CPU_CLK_UPPER}}` — BFM 任务使用的 CPU 时钟域名称。

模板中已包含三个 BFM 任务（`cpu_write`、`cpu_read`、`cpu_read_check`）；保持其逻辑不变，仅修正时钟名。`cpu_read_check` 在比对不匹配时会打印 `[FINISH] FAIL` 并调用 `$finish`——这是判定协议中的失败路径。

每次总线访问都会保持参数化数量的 CPU 时钟周期——写操作为 `CPU_WR_LAT`，读操作为 `CPU_RD_LAT`（由测试用例声明，默认为 1）。当 DUT 的 CPU 从设备每次访问需要多于一个周期时，请调高这两个参数；读数据会在 `CPU_RD_LAT` 窗口末尾、`cpu_oe` 仍有效时采样。对于具有可变延迟 `ready`/`ack` 握手的从设备，请在任务中轮询该信号，而非采用固定延迟。

**将可复用的高层序列放在 `dut.vh` 中，而不是放在测试用例里。** 凡是会被多个测试用例重复调用的多步骤 CPU 操作序列——例如加载配置块、触发并轮询 “done” 状态位、逐字装载载荷数据、发送一拍并等待捕获、回读载荷数据——都应基于 BFM 任务封装在 `dut.vh` 中（如 `cfg_run`、`sti_load`、`sti_read`、`sti_beat`）。通过对按字寻址的 `sti_*` 寄存器执行 `0..NW-1` 循环，使这些序列保持位宽无关（width-generic）。这样既能让每个 `tb_*.sv` 只保留纯粹的测试意图，又能让不同 `DW` 参数的测试用例复用完全相同的序列。模板已自带一段注释掉的 `arm_stream` / `check_stream` 序列对（即 Step A5 中的驱动器↔计分板运行时同步握手）：当测试平台包含 `sti_*`/`sco_*` 配对时取消注释并保留，否则移除其中的 sco 部分。

## Step A5 - 为每个数据接口生成 `tb/<ip>/sti_<iface>.sv`

针对 Step A1 中识别出的每个数据面输入分组，展开 `templates/sti_template.sv`：

- 文件命名为 `sti_<iface>.sv`，模块名为 `sti_<iface>`。
- **保持 CPU 从设备封装壳不变**（`ENA/RATE/MODE/SEED/CLR` 的写译码、输出到 `cpu_dout` 的读译码、基于 `STI_ADDR` 的地址自译码）——这正是测试脚本能够仅通过 `cpu_write` 控制驱动器的关键。
- `GENERATOR BODY` 默认提供**可按 MODE 选择的激励模式**（运行时通过 `MODE` 寄存器选择，无需重新编译）：`MODE_LFSR`（伪随机数据，重复拼接以填满 `DATA_W`）、`MODE_COUNT`（字节流递增计数器）和 `MODE_FILE`（通过 `$readmemh` 回放 `PATTERN_FILE` 中的 `DATA_W` 宽数据字）。保留适用于该接口的模式，按需补充所需模式（如报文突发、AXI 主设备、sof/eof 帧定界等），并与 DUT 的握手协议（valid/ready）和数据位宽保持一致。特定项目的“自定义测试向量”应存放在 hex 文件中通过 `MODE_FILE` 驱动，而不是硬编码在模块体中。
- **与镜像 `sco_*` 的运行时同步。** 驱动器和计分板是两个相互独立的发生器；`CLR` 寄存器用于在无需整片 DUT 复位的情况下将各自重新装载到序列起点（依据 `SEED` 重新置种，计数器清零）。测试用例通过以下流程实现两者同步：向两者写入**相同**的 `MODE`/`SEED` → 同时向两者发送 `CLR` 脉冲 → 使能 sco → 使能驱动器。由于 sco 仅在输出拍被接收时递增，该同步机制在存在 DUT 流水线延迟和反压的情况下依然成立，**但前提是 DUT 按 1:1 顺序透传数据流**（如 FIFO/CDC/透传模块）。对于会丢包、乱序或变换数据拍的 DUT，镜像发生器不再适用——请改用参考模型型 `sco_*`（Step A6）。将装载与使能握手封装进 `dut.vh` 序列中，供所有测试用例复用。
- **在两端正确连接握手信号 `ready`。** 驱动器通过其 `out_ready` 端口接收 DUT 的*输入* `ready`——它会保持当前数据拍直到握手成功才推进到下一拍，从而在反压下与 sco 保持严格同步（lock-step）；如果 DUT 输入接口没有 `ready` 信号，则在 `dut.vh` 中将 `out_ready` 恒置为 `1'b1`。DUT 的*输出* `ready` 仅由 sco *旁路监听*——必须由其他逻辑驱动它：常规测试可直接拉高，反压测试则应增加一个小型 ready/限流驱动器（`sti_*` 风格的 CPU 从设备）。
- 引出 DUT 数据端口所需的全部输出信号；并将状态计数器以及任何捕获到的输出暴露为可读寄存器，以便测试用例通过 `cpu_read_check` 校验。
- **让驱动器保持位宽通用（width-generic）——绝不硬编码数据位宽。** 按 DUT 数据位宽参数化（`DW`，外加 `UW`/`EW` 边带位宽），一切派生量均由其计算得出（`localparam NW = (DW+31)/32;`，`NB = DW/8;`）。所有载荷/捕获寄存器及 `out_data` 都必须定义为 `[DW-1:0]`；模板自带的模式已基于 `DW` 自动适配位宽。如果驱动器硬编码了单一宽度，它在默认 `DW` 下看似正常，却会在第一个非默认位宽测试用例中失败。
- 如果测试用例必须**通过 CPU 总线写入精确载荷**（而非经由 `MODE_FILE`），请将其暴露为**按字寻址（word-addressed）**寄存器（CPU 为 32 位）：从基偏移开始排列（载荷第 `i` 个字位于 `STI_DATA+i`，`i = 0..NW-1`），采用范围检查 + 变址位段选择（`payload[(cpu_addr-STI_DATA)*32 +: 32]`）进行译码，与 `sco_template.sv` 对捕获载荷按字寻址的方式完全一致。此类载荷占用 `NW` 个 CPU 字，因此从设备的地址步长必须足够容纳它（参见 Step A4）。

后续可以随时新增其他 `sti_*.sv` 文件；Makefile 中的 `sti_*.sv` 通配规则会自动将其纳入编译。

## Step A6 - 为每个可校验数据流输出生成 `tb/<ip>/sco_<iface>.sv`（可选）

仅对产生**连续数据流**（`valid`/`data` 拍）的数据面输出生成计分板——在这类接口上，逐拍校验比仅读取最终状态寄存器更有价值。如果 IP 只有状态寄存器输出，请跳过此步骤——这类输出直接使用 `cpu_read_check` 校验即可。若未生成任何计分板，请同时从 `dut.vh` 中移除 `SCO_INSTANCES` / `SCO_DOUT_OR` / `SCO_BASE` 相关钩子。

针对每个此类输出，展开 `templates/sco_template.sv`：

- 文件命名为 `sco_<iface>.sv`，模块名为 `sco_<iface>`。
- **保持 CPU 从设备封装壳不变**（`ENA/MODE/SEED/CLR` 的写译码、`ERRCNT/CHKCNT` 及按字寻址的首次失配捕获寄存器的读译码、基于 `SCO_ADDR` 的地址自译码）。这样测试脚本才能仅通过 CPU 总线配置和读取计分板。
- 计分板只**旁路监听（tap）** DUT 输出（`in_valid`/`in_ready`/`in_data`）——绝不可驱动 DUT。在 `dut.vh` 的 `{{SCO_INSTANCES}}` 中完成该旁路连接。
- 仅替换 `COMPARE BODY` 以匹配接口握手协议。**默认方式：** 计分板依据 `MODE`/`SEED`/`PATTERN_FILE` **自行重新生成**期望数据流——采用与 `sti_*.sv` 相同的 `MODE_LFSR`/`MODE_COUNT`/`MODE_FILE` 数据源——从而无需通过 CPU 总线灌入期望载荷。测试用例只需将计分板的 `MODE`/`SEED` 配置为与送入 DUT 的驱动器一致即可。**备选方式：** 构建参考模型，根据观测到的 DUT 输入实时重算期望值（仅在数据变换非平凡时使用）；或者针对不规则的期望数据，增加由测试用例写入的按字寻址 `EXP` 寄存器。
- 一旦发生不匹配，计分板先打印 `[ERROR] ...`，随后打印 `[FINISH] FAIL` 并调用 `$finish`（自失败机制，与 `cpu_read_check` 保持一致）。同时仍暴露 `ERRCNT` 寄存器，以便测试用例按需改为在运行结束后通过 `cpu_read_check(SCO_ERRCNT, 32'd0)` 延后判定。
- 与 sti 驱动器一样保持**位宽通用**——以 `DATA_W` 参数化，据此派生 `NW`/`NB`，对捕获载荷按字寻址，严禁硬编码位宽。

后续新增的 `sco_*.sv` 文件同样会被 Makefile 中的 `sco_*.sv` 规则自动发现并编译。

---

# Phase B — 规划并生成测试套件

## Step B1 - 规划测试套件

围绕以下六个必选类别列出所有计划编写的测试用例：

| 类别           | 覆盖目标 |
|----------------|----------|
| Reset          | 复位后 DUT 进入确定的空闲状态；所有输出均处于文档规定的复位值 |
| Basic          | 文档中的每项功能或工作模式至少对应一条用例 |
| Edge           | 边界数据值（全 0、全 1、最大值减 1）、空/满条件、单周期突发 |
| Back-pressure  | 拉低/暂停 valid/ready 握手；在持续反压下流水线能够正确暂停并排空 |
| Error inject   | 超规格激励、并发事件、上溢/下溢条件 |
| Stress         | 无空闲周期的背靠背事务；至少持续 1000 个时钟周期的满吞吐量压测 |

在编写任何代码之前，以表格形式向用户展示完整测试计划，并根据反馈调整。

## Step B2 - 编写各个测试用例

针对计划中的每条测试用例，展开 `templates/tb_basic.sv` 创建 `tb/<ip>/tb_<category>_<name>.sv`。文件名须全小写、使用下划线分隔、不含空格，并以 `tb_` 为前缀（便于 Makefile 自动发现）。

每条测试用例必须满足以下要求：

- 声明时钟周期参数（`T_*`）、`RS_LV`（设置为从 `<ip>_top` 解析出的 DUT 自身 `RS_LV` 默认值，确保测试平台复位极性与 DUT 一致）、CPU 访问延迟参数（`CPU_WR_LAT`、`CPU_RD_LAT`）以及时钟/复位寄存器，随后引入 `` `include "clock.vh" ``；
- 声明 DUT 参数，随后引入 `` `include "dut.vh" ``；
- 包含一个看门狗 `initial` 块，超时时打印 `[FINISH] FAIL`；
- 包含单个测试脚本 `initial` 块，**仅使用** `dut.vh` 中的可复用序列以及 `cpu_write`/`cpu_read`/`cpu_read_check` 完成全部流程：释放复位、配置 DUT、配置并启动 `sti_*` 驱动器、运行流量、通过 `cpu_read_check` 检查状态或捕获输出，最后打印 `[FINISH] PASS` 结束。

保持测试用例简洁轻量——仅包含序列调用和黄金参考比对，禁止总线底层细节操作，也禁止直接访问 DUT 或 sti 内部信号。

### 校验与判定约定

- 状态/寄存器输出通过 `cpu_read_check` 对 CPU 可读寄存器进行校验。发生不匹配时，它会自动打印 `[ERROR] time= ... MISMATCH ...`，随后打印 `[FINISH] FAIL` 并执行 `$finish`。
- **流式输出由对应的 `sco_*` 计分板校验：** 测试脚本将计分板的 `MODE`/`SEED` 配置为与送入 DUT 的驱动器一致，并用 `cpu_write` 使能它；计分板自行重新生成期望数据流，并在首个失配拍自动报错退出。如需延后判定，则在运行结束后断言 `cpu_read_check(SCO_ERRCNT, 32'd0)`。无论哪种方式，测试脚本都只通过 CPU 总线与测试平台交互。
- 若需在手动失败前补充诊断上下文，请打印包含相关信号值的 `[ERROR] time= ...` 行，然后再打印 `[FINISH] FAIL` 并调用 `$finish`。`vtestrun` 会收集所有 `[ERROR]` 行写入问题报告。
- 通过的测试用例以 `[FINISH] PASS` 随后 `$finish` 结束。该标记是唯一的机器可读判定依据（参见 `.claude/skills/shared/CodingStyle.md`）。

## Step B3 - 使用 make 对每条测试用例进行自检

在 `tb/<ip>/` 目录内执行：

```bash
make tb_<category>_<name>
```

该命令会编译 RTL + `sti_*.sv` + 当前单条测试用例，执行展开（elaborate），并在超时保护下运行仿真。

**此自检只是结构性门槛，而非最终判定。** 只要测试用例能在超时时间内产出干净的 `[FINISH]` 标记——无论是 `PASS` **还是** `FAIL`——即视为通过自检。这里的目标是保证测试用例格式正确、能够正常运行，而不是要求 DUT 必须通过。给出权威的通过/失败结论是 `vtestrun` 的职责。**切勿**为了强行得到 `[FINISH] PASS` 而篡改测试用例：那样会掩盖真实的 DUT Bug。

> 重跑说明：只要该测试用例已存在 `simulate.log`，`make tb_<name>` 就会成为空操作（no-op）。修改代码后，必须先清理旧结果——运行 `make cleanf`（删除非 PASS 的仿真目录）或 `rm -rf sim/tb_<name>`——再重新运行。

| 结果 | 处理动作 |
|------|----------|
| 编译错误（xvlog）        | 修正 `dut.vh` 或 sti 模块中的信号名/位宽/端口映射；清理后重跑 |
| 展开错误（xelab）        | 将缺失的 RTL/库文件加入 `rtl.f`；确认每个 `sti_*.sv` 均已编译；清理后重跑 |
| 仿真超时（无 `[FINISH]`） | 激励未启动或 DUT 卡死——检查 `cpu_write` 使能序列/握手逻辑；清理后重跑 |
| 缺少 `[FINISH]` 标记     | 测试用例结束时未打印判定标记——修正结果输出代码块；清理后重跑 |
| `[FINISH] FAIL`          | 测试用例已干净运行完毕——自检**通过**。首先确认测试用例自身的期望值是否正确：若期望值有误则修正它；若期望值正确而 DUT 行为不符，则保持原样——这是留给 `vtestrun`/`vdebug` 处理的真实问题。无论哪种情况，都将该测试用例标记为 `OK`。 |

每条测试用例最多允许重写 2 次。如果经过 2 次尝试后仍无法产出干净的 `[FINISH]`（编译/展开错误，或超时且无判定标记），请在 `tc_list.md` 中将其记为 `SKIPPED` 并继续处理其余用例，不要因单条用例阻塞整个测试套件。

## Step B4 - 编写测试用例清单

待所有测试用例编写并自检完成后，生成 `tb/<ip>/tc_list.md`：

```markdown
# Testcase List: <ip>

## Bench

Makefile 驱动的测试工程位于 `tb/<ip>/`。使用 `make tb_<name>` 运行单条测试用例；使用 `make report` 汇总结果。RTL 文件列表：`tb/<ip>/script/rtl.f`。状态为 `SKIPPED` 的测试用例会同步写入 `tb/<ip>/script/skip.list`，Makefile 在执行 `make`/`make report` 时会将其排除（`.sv` 文件保留在原处）。

## Testcases

| # | File | Module | Category | Description | Status |
|---|------|--------|----------|-------------|--------|
| 1 | tb_reset_basic.sv | tb_reset_basic | Reset | 复位后 DUT 进入空闲状态 | OK |
| 2 | tb_basic_stream.sv | tb_basic_stream | Basic | 单报文端到端流转正常 | OK |
| 3 | tb_edge_empty.sv | tb_edge_empty | Edge | 空输入边界条件 | SKIPPED |
```

状态取值：`OK`（结构完好的测试用例——自检产出了干净的 `[FINISH]`，无论 PASS 还是 FAIL）、`SKIPPED`（经过 2 次尝试仍无法产出干净的 `[FINISH]`）。因真实 DUT Bug 导致 `[FINISH] FAIL` 的测试用例在此仍应标为 `OK`——其失败应由 `vtestrun` 报告，而不能在生成阶段隐藏。

随后，将当前所有 `SKIPPED` 行镜像**重新生成**为 `tb/<ip>/script/skip.list`：用当前状态为 `SKIPPED` 的测试用例名称（例如 `tb_edge_empty`）完全覆盖该文件，每行一个名称。务必基于最新的 `tc_list.md` 整体重写，切勿追加。如此一来，先前被跳过但现已干净通过自检的用例在 `tc_list.md` 中变为 `OK` 后，就会自动从 `skip.list` 中移除并重新参与 Makefile 运行；仍处于跳过状态的用例则继续保持排除。`tc_list.md` 是唯一事实来源；`skip.list` 只是面向 Makefile 的机器可读投影。若没有任何跳过的测试用例，则写入空的 `skip.list`（或省略该文件）。

## 必须遵守的约定

- **仅通过 CPU 总线控制：** 测试脚本只能通过 CPU BFM 任务和 `dut.vh` 序列操作测试平台。禁止在 `tb_*.sv` 中直接探测或驱动 DUT 或 sti 内部信号。
- **判定规范：** 打印 `[FINISH] PASS` / `[FINISH] FAIL` 后调用 `$finish`；`cpu_read_check` 失配时自动报错失败；无判定标记即视为 FAIL。
- **位宽通用：** `sti_*.sv`、`sco_*.sv` 和 `dut.vh` 序列必须参数化，严禁硬编码数据位宽。
- **复位极性通用：** `sti_*.sv`/`sco_*.sv` 依据自身的 `RS_LV` 参数执行复位，严禁硬编码 `!rst_n`；`dut.vh` 必须将每个 sti/sco 实例的 `RS_LV` 绑定到 DUT 的对应值（`clock.vh` 中的测试平台复位已由 `RS_LV` 驱动）。
- **计分板作为 CPU 从设备观测器：** `sco_*.sv` 仅旁路监听 DUT 输出，绝不驱动 DUT；与其他从设备一样通过 CPU 总线进行配置与读取。
- **可复用序列集中在 `dut.vh`**，而非散落在各测试用例中。
- 测试平台位于 `tb/` 下，使用 SystemVerilog；RTL 保持为 Verilog-2005。

## 已知问题与修复方案

### [xsim] - `function automatic` 内的局部非压缩数组无法按索引保持数据
**现象：** 参考模型型 `sco_*.sv`（或任何测试平台函数）若在 `function automatic` 中使用局部非压缩数组构建查找表——例如 `reg [31:0] rk [0:31];`——会产生错误结果；检查后会发现**每个元素读回的都是元素 0 的值**（在 xsim 2020.2 中，该函数体内的局部非压缩数组无法按索引保留写入值）。
**原因：** xsim 对 `automatic` 函数中的局部非压缩数组处理存在缺陷。
**修复：** 改用**压缩（packed）**向量配合位段选择：
`reg [1023:0] rkv; rkv[32*i +: 32] = val;  ... rkv[32*j +: 32]`。压缩类型的局部变量工作可靠。（RTL 中模块级的非压缩 `reg` 数组不受影响——此问题仅针对 `automatic` 函数的局部变量。）

### [make] - `$(shell …)` 中的 `#` 会破坏 Makefile 解析
**现象：** `make` 中止并报错 `"unterminated call to function 'if': missing ')'"`。
**原因：** GNU make 即使在 `$(shell …)` 内部也会将 `#` 视为注释，导致包含 `#` 的 `sed` 命令（例如处理 skip.list 的 `sed 's/#.*//'`）将整行截断。
**修复：** 对 `#` 进行转义——写作 `sed 's/\#.*//'`。（`templates/Makefile` 中已修复；若手动编辑请务必保留转义。）

### [xsim] - 测试用例的 `RS_LV` 必须为 1 位宽以匹配复位释放比较
**现象：** 所有测试用例均无输出并挂起直至看门狗超时；测试脚本卡在 `wait (rst_n_clk === ~RS_LV)`。
**原因：** 声明 `parameter RS_LV = 0` 会使其成为 32 位整数，导致 `~RS_LV = 32'hFFFF_FFFF` 永远无法与 1 位宽的 `rst_n_clk` 满足 `===` 相等。
**修复：** 在每个测试用例中声明 `parameter RS_LV = 1'b0`（与 `tb_basic.sv` 模板一致），始终保持 1 位宽。

### [xsim] - 不能对带位宽字面量直接做位段选择
**现象：** 对类似 `cpu_write(REG, 128'h..[127:96])` 的语句报 `syntax error near '['`。
**原因：** 直接在带位宽字面量上进行位段选择或位选择是非法语法。
**修复：** 先将常量赋给 `localparam`/`reg`，再对该标识符切片（`localparam [127:0] V = 128'h..; ... V[127:96]`）。

### [Verilog] - 仅含常量右值的 `always @(*)` 可能永不触发
**现象：** 由 `always @(*) y = {W{1'b0}};` 驱动的输出在仿真中一直保持 `X`。
**原因：** 该语句块的敏感列表为空（右值不含任何信号），仿真器不保证会执行它。**修复：** 使用连续赋值 `assign` 驱动常量（并将端口改为 `wire`），或在块中引入真实信号。
