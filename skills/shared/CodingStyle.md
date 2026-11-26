# RTL — Verilog 编码规范指南

本项目编写 Verilog 代码的规范。创建或编辑任意 `.v` 模块时均需遵循这些规则，以确保新代码与团队代码风格保持一致。除明确标注为*建议*（*prefer*）的条款外，其余规则均为强制要求。

---

## 0. 语言标准

- **RTL（可综合 `.v` 文件）必须仅使用纯 Verilog-2005（IEEE 1364-2005）语法。** 设计代码中禁止使用任何 SystemVerilog（IEEE 1800）结构——不得使用 `logic`/`bit`、`always_ff`/`always_comb`/`always_latch`、`typedef`/`struct`/`enum`、`interface`、`package`、`.*` 端口连接、`unique`/`priority` 或 `assert`。仅可使用 Verilog-2005 特性（`reg`/`wire`、`always @(posedge clk)`、`generate`、`localparam`、`$clog2` 等）。
- **测试平台（Testbench）可以使用 SystemVerilog**（`.sv` 文件）：`logic`、类（class）、`interface`、`program`、受约束随机（constrained-random）、断言（assertion）、`$display` 辅助函数等在验证代码中均允许使用，但严禁出现在 DUT 中。
- 通过文件扩展名保持严格区分：可综合设计代码使用 `.v`（Verilog-2005），验证代码使用 `.sv`（SystemVerilog）。

## 1. 模块声明

- 使用 ANSI 风格端口列表（在模块头部内联声明端口），不要使用 Verilog-95 风格。
- 带参数模块使用 `module name #( ... ) ( ... );` 形式。
- 模块头部内的参数和端口声明缩进一级（4 个空格）；右括号 `)` 以及参数列表与端口列表之间的 `) (` 置于第 0 列（与 `module` 对齐）。

```verilog
module pkt_cal #(
    parameter ID_NO = 16,   //! 通道 ID 数量，ID_NO < G1*G2
    parameter ID_W  = 4     //! ID 总线位宽
) (
    input clk,      //! 时钟
    input rst_n,    //! 异步复位，低电平有效（同步释放）
    ...
);
```

- 参数名采用 `UPPER_SNAKE_CASE`（全大写下划线分隔），按列对齐，右侧使用 `//!` 文档注释并对齐。
- `clk` 和 `rst_n` 始终作为前两个端口（多时钟域模块按时钟域对应命名，如 `clk_a`/`rst_n_a`）。
- 复位端口统一低电平有效（`rst_n`），采用**异步复位、同步释放**规范（见 §5、§12）。

## 2. 参数与局部参数（`parameter` 与 `localparam`）

- 模块可配置值使用 `parameter`；内部派生值使用 `localparam`。
- 位宽参数命名：所有以 bit 为单位的位宽（总线、字段、计数器）使用 `*_W`；项目数量/个数使用 `*_NO`（例如 `ID_W`、`D_W`、`RM_W`、`ID_NO`）。位宽建议使用 `*_W`——旧的 `*_BIT` 后缀已弃用。
- `localparam` 可以使用细化（elaboration）期表达式（`$clog2`、取模、三元运算符）。多行算术表达式采用行首运算符风格，并将 `;` 单独置于一行：

```verilog
localparam LPF_W  = MBIT          // 主相位
                    + 2             // 扩展位用于溢出检测
                    + $clog2(TAP)   // 抽头数量
                    ;
```

## 3. 命名规范

| 元素 | 规范 | 示例 |
|---------|-----------|---------|
| 模块（Module） | `<ip>[_<block>]` 小写（`<ip>` 依具体项目而定） | `pkt_cal_scheduler` |
| 参数 / 局部参数 | `UPPER_SNAKE` | `TS_W`, `QR_RAM_W` |
| 寄存器（触发器） | 后缀 `_ff` | `cal_req_ff`, `pus_s1_id_ff` |
| FSM 次态（组合逻辑） | 后缀 `_ns` | `cal_state_ns` |
| 线网（Wire / net） | 小写下划线，功能前缀 | `sch_rd_req`, `rr_rd_id` |
| 流水线各级信号 | `[<pipe>_]s<N>_<signal>[_ff]` | `pus_s3_count_waddr`, `s2_head_ff` |
| 冒险 / 前递（Hazard / forwarding） | `hz_<resource>_p<X>_p<Y>_ff` | `hz_cww_p3_p2_ff` |
| 存储器端口组 | `m<name>_{st,waddr,wdata,ld,raddr,rdata}` | `mlink_raddr`, `mhead_rdata` |
| Generate 索引 | `gi`（声明为 `genvar gi;`） | |
| 寄存器堆寄存器 | `rf_*`（+ `_ff`） | `rf_period_1s_ff` |
| 主/从总线（在端口处） | `m_*` / `s_*` | `m_valid`, `s_carry` |
| 模块间互联线网（在父模块中） | `<master>2<slave>_<bus>` 或 `<master>_<bus>` | `ctl2prc_data`, `sch_rd_req` |

- **模块命名中的 `<ip>` 前缀须根据当前具体项目的实际 IP 名称确定**（例如项目 IP 为 `dma` 时命名为 `dma_ctrl`、`dma_arb`；本文档代码示例中的 `pkt_cal*` 仅为占位示意，切勿直接照搬）。
- **每个触发器（flip-flop）都必须带有 `_ff` 后缀；组合逻辑线网绝不能带 `_ff` 后缀。**
- 在模块内部使用功能子块前缀为信号划分命名空间（例如 `rr_` 轮询仲裁、`ar_` 访问请求、`bm_` 突发监控、`ck_` 检查器、`sp_` 调度处理）。

### 3.1 流水线命名

一个模块可能包含多条相互独立的流水线**处理通路**（例如并行运行的 PUSH 通路和 POP 通路）。为每条处理通路指定一个简短名称，并将其作为该通路中**每个**信号的前缀，使不同流水线在级号上互不冲突：

| 处理通路 | 前缀 | 信号示例 |
|---------|--------|-----------------|
| 初始化引擎（init engine） | `ip_` | `ip_waddr_ff`, `ip_fifo_init_ff` |
| 压入通路（push path） | `pus_` | `pus_s0_active`, `pus_s3_count_wdata` |
| 弹出通路（pop path） | `pop_` | `pop_s2_head_ff`, `pop_s3_rnull` |

- **流水级信号格式：`[<pipe>_]s<N>_<signal>[_ff]`**，其中 `<pipe>` 为处理通路名，`s<N>` 为级号（`s0`、`s1`、…），`<signal>` 为功能名，`_ff` 仅附加在寄存后的信号上。
- **当模块仅包含单条数据流水线时，`<pipe>` 可省略**（`ip_` 初始化引擎不计入其中）。此时省略前缀以获得更简短的名称——`s0_active`、`s3_count_wdata`。一旦模块中出现第二条数据流水线，则必须立即加上 `<pipe>` 前缀，防止两条流水线的级号发生命名冲突。
- 在同一流水级内，不带 `_ff` 的组合值由上一级寄存器驱动；带 `_ff` 的寄存拷贝则驱动下一级。这样可以清晰展现级间数据传递关系：

```verilog
    // stage 2 读取 stage 1 的寄存器，stage 2 的寄存器驱动 stage 3
    wire  pus_s2_active = pus_s1_active_ff;
    reg   pus_s2_active_ff;
    always @(posedge clk or negedge rst_n)
        if (!rst_n) pus_s2_active_ff <= 'd0;
        else        pus_s2_active_ff <= pus_s2_active;
```

- 为每一级流水添加 `//=== stage N: <本级功能>` 注释横幅（见 §4）。
- 对于可变深度的多级移位，在级号字段中使用范围表示法（`s<X>t<Y>` = 第 X 级至第 Y 级），并使用由深度参数索引的寄存器数组：

```verilog
    reg  pop_s4t8_active_ff [1:MEM_PIPELINE];   // 第 4..8 级，深度 = MEM_PIPELINE
```

- 用于比较两个流水级之间冲突的**冒险 / 前递信号**使用 `hz_<resource>_p<X>_p<Y>_ff`，含义为“第 X 级与第 Y 级之间的某资源冒险”（例如 `hz_cww_p3_p2_ff` = 计数器写-写冒险，第 3 级对比第 2 级）。当对应的 `hz_*` 标志置位时，相应的前递多路选择器选择旁路值。

### 3.2 总线命名

**总线（bus）**是指一组共同传输、共享同一前缀 `<bus>_` 的相关信号。前缀统一标示总线名，每个成员信号追加自身角色后缀。这能让多信号接口在视觉上成组呈现，并便于以统一名称沿模块层次向下传递整组总线。

- 总线的每个成员均以总线名作为前缀，后接角色后缀：`<bus>_<member>`。**总线成员绝不携带 `_ff` 后缀**，即使它由寄存器直接驱动也是如此——总线名标识的是接口线网，而非触发器本身。如需寄存，应将值寄存到独立的 `_ff` 信号中，再由其驱动总线成员。
- 在项目约定方向前缀的场合添加方向前缀——`s_` 表示从端（slave，该模块为目标端），`m_` 表示主端（master，该模块为驱动端）——构成 `s_<bus>_*` / `m_<bus>_*`。
- 使用一个分节横幅（§4）统一说明整组总线及其成员，而无需逐条重复注释总线背景。

本项目中的标准总线：

| 总线 | 前缀 | 成员 |
|-----|--------|---------|
| Valid/ready 流接口（主端 / 从端） | `m_*` / `s_*` | `m_valid`, `m_ready`, `m_data` ↔ `s_valid`, `s_ready`, `s_data` |
| 存储器端口组 | `m<name>_*` | `m<name>_st`, `_waddr`, `_wdata`, `_ld`, `_raddr`, `_rdata` |

### 3.3 模块间互联线网

§3.2 中的 `m_`/`s_` 方向前缀用于命名**模块端口处**的信号——它从该模块自身视角表明端口角色（主端驱动、从端接收）。而在**父模块**中，将某个子模块的主端口连接到另一个子模块从端口的线网既不属于主端也不属于从端，因此不带 `m_`/`s_` 前缀。应按其所建立的连接关系来命名：

- **`<master>2<slave>_<bus>`** —— 承载从模块 `<master>` 到模块 `<slave>` 的总线 `<bus>` 的线网。其中 `2` 读作“to”，从而在连接处一目了然地看出生产者和消费者：`ctl2prc_data`、`ctl2prc_valid` 将 `u_foo_ctrl` 的主端口连接到 `u_foo_proc` 的从端口。
- **`<master>_<bus>`** —— 简化形式，在仅凭源端即可无歧义识别该线网时使用（单一消费者，或不存在特定归属目标的扇出信号）：`sch_rd_req`、`rr_rd_id`。

规则：

- 仅当 `2<slave>` 部分不增加额外信息时才可省略；只要存在两条及以上共享相同 `<master>_<bus>` 词根、否则会产生冲突的线网，就必须保留 `2<slave>`。
- `<master>` / `<slave>` 采用实例/子块的简称，而非完整模块名——与其他地方使用的功能子块前缀保持一致（§3，例如 `sch`、`rr`、`ctl`、`prc`）。
- 这些线网在父模块中均为 `wire`，绝不携带 `_ff` 后缀（与总线成员规则相同，§3.2）。产生数据的子模块在内部寄存，并从其主端口输出驱动该线网。
- 两端模块的端口本身仍遵循 §3.2：主端驱动 `m_<bus>_*`，从端接收 `s_<bus>_*`。只有中间互联线网采用 `<master>2<slave>` 形式。

```verilog
    // 父模块连接 u_foo_ctrl（主端） → u_foo_proc（从端）
    wire [DATA_W-1:0] ctl2prc_data;                       // ctl 驱动，prc 接收
    foo_ctrl u_foo_ctrl ( .m_data (ctl2prc_data), ... );  // 主端口：m_*
    foo_proc u_foo_proc ( .s_data (ctl2prc_data), ... );  // 从端口：s_*
```

## 4. 分节注释横幅

使用带框线注释将代码划分为带标题的逻辑区块，缩进至模块主体层级（4 个空格）：

```verilog
    //==========================================================================
    // scheduler
    //==========================================================================
```

子区块使用单行 `//===` 或 `//----` 分隔线。

## 5. 时序逻辑块风格

- 支持多时钟域设计：各时钟域内的寄存器使用对应时钟 `posedge <clk>`（跨时钟域传输严格遵循 §15）。采用低电平有效 `rst_n` 的**异步复位、同步释放**标准写法：

```verilog
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cal_req_ff      <= 'd0;
            cal_req_id_ff   <= 'd0;
        end else begin
            cal_req_ff      <= sa_rd_valid & sa_rd_ready;
            cal_req_id_ff   <= sa_rd_id;
        end
    end
```

- 时序逻辑块中使用非阻塞赋值 `<=`。复位值写作 `'d0` / `'b0`。
- **每组逻辑相关的寄存器使用一个独立的 `always` 块**（通常按单个信号或单个流水级划分），不要把所有寄存器塞进一个庞大的 `always` 块中。
- 将左值（LHS）目标与 `<=` 运算符按列对齐。

## 6. 组合逻辑

- 输出胶合逻辑及简单组合线网使用连续赋值 `assign`。
- 建议在声明 `wire` 的同时内联写出其驱动表达式（声明 + 赋值），并按列对齐：

```verilog
    wire                rr_rd_req = (|(rr_cur_req_pending)) & rr_nstall;
    wire [ID_W-1:0]   rr_rd_id  = {rr_loop_ff, rr_low_id_bits};
```

- 多路选择器写作垂直对齐的三元运算符链，将 `?`/`:` 以及末尾的 `;` 各自对齐到独立列：

```verilog
    assign mem_qr_waddr     = ip_init   ? ip_cnt
                                        : req_id
                                        ;
```

- 多比特拼接拆分为每行一个字段，采用行首逗号风格：

```verilog
    assign mem_qr_wdata     = ip_init   ? 'd0
                                        : { req_c
                                          , req_r
                                          , req_q
                                          }
                                        ;
```

- 多行布尔表达式采用行首运算符风格并对齐：

```verilog
            ar_wr_pending_req_ff    <= (ctrl_wr_req)
                                    && (  (!rq_running_ff)
                                       || (ar_rd_id_ff != ctrl_wr_id)
                                       )    /* 检查输出端不存在挂起的相同 ID */
                                    ;
```

## 7. `case` / `casez` 用法

- 优先级译码器或独热（one-hot）译码器使用 `casez`，配合 `?` 无关位（don't-care）和 `_` 数字分隔符。**必须始终包含 `default :` 分支。**

```verilog
            casez (rr_cur_req_pending)
                4'b???1 : rr_low_id_bits = 'd0;
                4'b??10 : rr_low_id_bits = 'd1;
                4'b?100 : rr_low_id_bits = 'd2;
                4'b1000 : rr_low_id_bits = 'd3;
                default : rr_low_id_bits = 'd0;
            endcase
```

- 对齐 `:` 与赋值列。在 `endcase` 后用注释回显 `case` 选择表达式。

## 8. `generate` 结构

- 对于基于参数的结构性选择（例如 `ENA_IFG`、`REG_IN`），使用 `generate`/`endgenerate` 配合 `if/else`。
- 为 `generate-for` 循环命名块标签 `begin : <label>`；在模块顶部附近集中声明一次 `genvar gi;`。

```verilog
        for (gi = 0; gi < NE; gi = gi + 1) begin : sa
            pkt_cal_sae #( ... ) isae ( ... );
        end
```

- 在每个分支中，确保所有信号均有明确定义（对禁用分支中的信号驱动为已知常量值），避免任何线网悬空。

## 9. 模块例化

- **仅允许使用命名端口连接**（`.port(signal)`）——禁止使用按位置连接。
- 将参数重载和端口连接按列对齐，端口名在左，连接信号在右：

```verilog
    pkt_cal_timer #(
        .TS_W (TS_W)
    ) itimer (
        .clk     (clk),
        .rst_n   (rst_n),
        .active  ('d1),
        .timeslot(tmr_timeslot)
    );
```

- 实例名使用带 `i` 前缀的描述性名称（例如 `itimer`、`icontroller`、`ischeduler`）——不要使用 `_inst` 后缀。
- 未使用的输出端口使用内联注释占位符显式留空：`.stat_count (/*sa_stat_count*/)`。

## 10. 注释与文档

- 对端口和参数的文档注释使用 Doxygen 风格的 `//!` 标记（以便自动化工具提取文档）。这类注释属于**永久性**文档并予以保留。切勿与 `//@` 设计意图标记混淆——`//@` 是临时脚手架，在实现完成前会由 `vfill` 移除（见 §18）。
- 使用行尾 `/* ... */` 块注释说明设计意图与设计依据。
- 在流水线代码开头用注释块预先说明流水线架构及每一级的功能：

```verilog
    // 调度器流水线共 4 级
    // stage 0: 接收请求，从 RAM 读取数据
    // stage 1: 为下一处理步骤重定时
    // stage 2: 写回
```

## 11. Lint 纪律

- 代码必须通过 **Synopsys SpyGlass** 静态检查流程（常用 goal 如 `lint/lint_rtl`、`cdc/cdc_verify_struct`）。
- 对确属有意为之的告警，统一在项目级 SpyGlass waiver 文件（`.awl`）中显式豁免并写明 `-comment` 理由，严禁静默忽略：

```tcl
waive -rule W164a -file "rtl/foo.v" -msg "*LHS*width*" -comment "有意截断/零扩展"
```

- 常见关注规则包括：位宽不匹配（`W116`、`W164a`/`W164b`）、未使用信号（`W528`）、锁存器推断（`InferLatch`）及多驱动等。

## 12. 复位与初始化

- **异步复位、同步释放（Asynchronous Assert, Synchronous Deassert）**：所有时序逻辑统一采用低电平有效异步复位 `rst_n`（`always @(posedge clk or negedge rst_n)`，`if (!rst_n)`）。
- 外部异步复位信号 `rst_ext_n` 进入芯片/IP 顶层或每个独立时钟域时，**必须经两级触发器复位同步器同步释放后再扇出**至本时钟域内的所有触发器，防止复位撤离阶段产生亚稳态与 Recovery/Removal 时序违例：

```verilog
    // 时钟域复位同步器（异步复位、同步释放）
    reg rst_sync1_ff;
    reg rst_sync2_ff;
    always @(posedge clk or negedge rst_ext_n) begin
        if (!rst_ext_n) begin
            rst_sync1_ff <= 1'b0;
            rst_sync2_ff <= 1'b0;
        end else begin
            rst_sync1_ff <= 1'b1;
            rst_sync2_ff <= rst_sync1_ff;
        end
    end
    wire rst_n = rst_sync2_ff;
```

- 多时钟域设计中，每个时钟域必须配备各自独立的复位同步器（如 `rst_n_clk_a`、`rst_n_clk_b`），并通过 Synopsys SpyGlass CDC/RDC 检查。
- 绝不能从 0 开始计数的计数器应复位为 `'d1`（例如时钟周期计数器）。
- 对于分布式 RAM / 块 RAM（BRAM）的启动预清零，使用**初始化引擎（init-engine）**模式：在启动阶段遍历地址计数器（`ip_init` / `ip_cnt`），在 `ip_init` 有效期间由 RAM 写多路选择器选择 `ip_cnt`/`'d0`。

## 13. 模块层次与数据流

- 严格进行层次分解：顶层/封装（wrapper）模块仅包含线网声明、子模块例化以及极薄的胶合逻辑。
- 流式接口统一采用 **valid/ready**（`*_valid` / `*_ready`）握手机制；总线命名遵循 §3.2。
- 流水线命名遵循 §3.1。

---

## 14. 正确性与安全性规则

以下规则用于防止硬件功能缺陷——代码审查人员应拦截任何违反这些规则的合并请求。

- **在每个文件顶部添加 `` `default_nettype none ``**，并在文件末尾用 `` `default_nettype wire `` 恢复。这样可将未声明或拼写错误的信号转化为编译错误，而不是被静默推断为 1 位 `wire`。
- **阻塞赋值与非阻塞赋值是硬性规则：** 所有 `always @(posedge clk)` 块中只能使用非阻塞赋值 `<=`；所有 `always @*` 块中只能使用阻塞赋值 `=`。绝不可在同一个块中混用。
- **严禁意外推断出锁存器（latch）。** 每个 `always @*` 块必须在所有分支路径上为所有输出赋值——在块顶部为组合 `reg` 提供默认赋值，并在每个 `case`/`casez` 中包含 `default :` 分支。
- **`casez` 隐患：** 对*输入*数据使用 `casez` 时，数据本身（而不仅是匹配模式）中的 `z`/`?` 位也会被视为无关位，从而掩盖真实 bug。请将 `?` 仅限用于 `case` 的*模式项*；不需要无关位匹配时请使用普通 `case`。
- **复位范围必须明确：** 所有控制/状态触发器以及任何门控握手的信号（`*_valid`、FSM 状态、计数器）都必须复位。始终受 valid 信号限定的宽位宽数据通路寄存器可以不复位——但必须加注释明确说明这一选择。
- **禁止多驱动线网。** 每个信号只能由唯一一个 `always` 块或 `assign` 语句驱动。
- **逻辑中禁止出现魔术数字。** 每个非平凡常量都应赋予具名 `parameter`/`localparam`；凡推断位宽不够显而易见之处，均须显式标注位宽字面量（写作 `8'd0`，而非 `0`）。在复位和赋值上下文中使用由左值自动决定位宽的 `'d0` / `'b0` 是允许的（见 §5）。
- **绝不允许清零操作与非重复事件的捕获发生竞争。** 当一个*单发（one-shot）*事件——例如单周期脉冲或单次边沿——被锁存进某个可由其他主体清零的状态位时，如果清零操作恰好与置位发生在同一周期，该事件将被**永久丢失**，因为单发源不会再次触发。（与之相对的是*幂等（idempotent）*源：某一周期漏采的电平在下一周期仍保持有效，因此不存在竞争——这也是电平信号安全而单发脉冲不安全的原因。）这一隐患有多种表现形式：写 1 清零（W1C）的**挂起中断（pending-interrupt）**位与新 IRQ 边沿竞争（经典的*中断丢失*）；**粘滞错误/状态（sticky error/status）**位与其清零竞争；在 **req-ack 握手**中捕获的脉冲/请求与 ack 清零竞争；以及最隐蔽的一种——被*轮询读取*的**读清零（clear-on-read）**“完成”/事件标志位，读取本身就是参与竞争的清零操作，连显式写操作都看不到，最终导致轮询永久挂死。请在以下两层之一彻底消除该隐患：**（1）**在锁存器内部赋予**置位（事件捕获）高于清零的优先级**，使同时到达的清零仅产生*延后*效果而绝不丢弃事件（这正是 W1C 中断控制器的标准规则）；和/或 **（2）**将事件捕获并暴露为底层**电平**信号，让消费者直接采样该电平。仅对允许丢失的事件使用读清零 / W1C 单发位；绝不可让绝不能丢失的关键事件仅通过存在竞争的单发标志来传达。（粘滞/W1C 锁存器及完整示例见 `DesignPatterns.md` P5。）

## 15. 跨时钟域（CDC）

- 任何跨时钟域传输的信号**必须**经过显式同步器；严禁将异域信号直接采样进入本域逻辑。
- 单比特控制信号跨时钟域：使用带 `_meta_ff` / `_sync_ff` 后缀的两级触发器同步器，以便在审查中清晰可见并便于施加时序约束。
- 多比特跨时钟域：使用格雷码指针（异步 FIFO）或请求/应答（request/acknowledge）握手机制——严禁对总线直接使用按位并行的两级触发器同步。
- 使用注释标明每条 CDC 路径，并为其配置相应的时序约束（`set_false_path` / `set_max_delay`）。

## 16. 有限状态机（FSM）

- 使用 `*_state_ff` 寄存器保存当前状态；在单个组合逻辑 `always @*` 块中计算次态 `*_state_ns`，且必须包含 `default :` 分支。
- 状态编码使用具名 `localparam`（`UPPER_SNAKE`），禁止使用裸数字。
- 将输出逻辑与次态计算块分离（由状态寄存输出，或置于独立的组合逻辑块中）。

## 17. 验证与仿真钩子

- **断言（Assertion）只允许放在测试平台 `.sv` 中，绝不能出现在 RTL 中**（见 §0——RTL 仅限 Verilog-2005，不支持 `assert`）。请通过从测试平台绑定（bind）到 DUT 的 SystemVerilog 断言来检查设计意图（独热性、无溢出、握手合法性等），不要写在 `.v` 设计文件内。
- 在 RTL 中，唯一允许的纯仿真代码是 Verilog-2005 调试输出（`$display` / `$write`；禁止使用属于 SystemVerilog 的 `$error`/`$fatal`），并且**必须**用 `` `ifdef SIM `` … `` `endif `` 包裹，确保永远不会进入综合流程。

## 18. 设计意图标记（`//@`）

`//@` 注释是设计意图标记（design-direction markers）：用于告知 `vfill` 需要实现哪些逻辑的指令。它们属于临时脚手架，而非永久文档。请与 §10 的 Doxygen 文档注释 `//!` 严格区分（`//!` 是永久保留的文档；`//@` 在逻辑实现后会被移除）——这两种标记绝不重叠。

### 语法

- 以 `//@` 作为前导记号的单行注释。写作 `//@ <direction>`。
- 每行一条指令，单独占一行，放置在所描述逻辑所属的代码区块内。

### 内容

- 仅使用纯自然语言描述设计意图——说明*要实现什么*，绝不说明*怎么写代码*。
- 标记中绝不能包含 Verilog 代码：不得出现赋值语句、表达式或构成合法 RTL 的运算符。应以自然语言提及信号名称。

### 生命周期

- **创建方：** 由 `vdesign` 在 `rtl/<module>.v` 骨架文件中创建，以及由 `varch` 作为集成说明创建在 `rtl/<ip>_top.v` 中。
- **消费方：** 由 `vfill` 消费——一旦所描述的逻辑实现完成，`vfill` 必须将每条 `//@` 转换为普通 `//` 注释（或直接删除）。已完成的模块中不得残留任何 `//@`。
- `vflow` 通过检测 `rtl/` 下（不含 `_top.v`）**不存在**任何 `//@` 来判定实现阶段（Phase 3）是否完成。哪怕残留一条 `//@`，该模块仍会被标记为 IN PROGRESS，未转换的标记会静默阻塞整个流程。
- `rtl/<ip>_top.v` 中的集成标记不纳入 Phase 3 完成度检测；它们在 IP 集成阶段解决，而非在子模块填充阶段解决。

## 19. 测试平台判定标记

*（仅适用于测试平台 `.sv` 文件）*

每个 `vtestgen` 测试用例在结束前都必须打印恰好一条判定标记，随后调用 `$finish`：

- 测试用例通过时打印 `[FINISH] PASS`。
- 出现任何比对不匹配或超时时打印 `[FINISH] FAIL`。共享任务 `cpu_read_check` 在读比对失败时会自动输出 `[FINISH] FAIL`。

该标记——而非日志中是否出现 `[ERROR]` 文本——是唯一供机器解析的结果依据。测试平台 Makefile 和 `vtestrun` 通过 grep 查找 `FINISH` 并读取其后的单词来判定通过/失败；如果缺少该标记则视为 FAIL（例如测试平台崩溃或未执行到结果输出行）。诊断上下文信息打印在 `[ERROR] time= ... ` 行中，`vtestrun` 会将其汇总进问题报告，但不会用它来做通过/失败判定。

## 20. 禁止事项

- **禁止以大段注释的形式保留废弃代码或备选代码。** 请直接删除（git 会保存历史记录），或者——如果确实是编译期可选项——使用 `parameter`/`` `ifdef `` 进行条件控制。
- **禁止**使用按位置端口连接、硬编码非低电平有效复位或未同步释放的外部异步复位、魔术数字，或在同一个块中混用阻塞/非阻塞赋值（参见前文）。
- **SpyGlass 检查**：可综合 RTL 必须通过 Synopsys SpyGlass 静态检查（含 Lint 与 CDC），豁免项统一写入 `.awl` 文件（参见 §11、§21）。

## 21. 规范执行与自动化

- **RTL 静态检查（Lint / CDC）**：使用 **Synopsys（新思科技）SpyGlass** 对可综合 RTL 执行静态检查，覆盖编码规范、位宽匹配、无意外锁存器、`default :` 分支完备性、复位一致性及跨时钟域（CDC）等规则（具体 goal 如 `lint/lint_rtl`、`cdc/cdc_verify_struct` 按项目配置执行）。
- 所有新增或修改的可综合 RTL 文件在提交前须通过 SpyGlass 检查；对确属有意为之的告警，须通过项目统一的 SpyGlass waiver 文件（`.awl`）显式豁免并说明理由，严禁静默忽略。
