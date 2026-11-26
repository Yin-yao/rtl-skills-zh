---
name: vdoc
description: 将所有单模块文档汇总整合为一份完整的 IP 级文档
---

# Verilog IP 文档生成器

## 概述

本指南定义了收集开发过程中生成的全部文档，并将其综合整理为一份完整的 IP 级文档的工作流程。

输入为 IP 名称。输出为一份覆盖整个 IP 的单一 Markdown 文件：`./doc/<ip_name>.md`。

## 步骤 1 — 收集文档来源

**以各模块文档作为主要信息源——不要同时去通读每一个 `_req.md` 和 `_proposal.md`。** `ModuleDocContract` 已经保证 `./doc/<module>.md` 足够完备，足以“无需阅读其 RTL 即可例化、驱动并推理该模块”，因此它已经包含了本技能需要汇总的全部接口与功能内容。在模块文档之外再把每个模块的需求和设计方案全部读一遍既冗余，也是本流程最大的 token 开销来源；仅将其作为回退补充（见下方读取优先级表）。

| 来源 | 路径 | 内容 | 读取时机 |
|--------|----------|---------|--------------|
| 模块文档 | `./doc/<module>.md` | 各模块的接口与功能描述 | **始终读取** — 主要信息源 |
| 顶层骨架 | `./rtl/<ip_name>_top.v` | 顶层端口与模块间连线 | **始终读取** |
| 库模块文档 | `./lib/**/<module>.md` | 复用库模块的文档 | **始终读取**（针对被复用的模块） |
| 综合报告 | `./synth/<ip_name>_top/synth_report.md` | 资源利用率、Fmax、功耗 | 存在时读取（仅 grep 摘要表，用于第 7 节） |
| 设计方案 | `./ddoc/<module>_proposal.md` | 架构、算法、时序图 | **仅作回退** — 当模块文档缺少第 2 节架构描述所需的算法/时序细节时 |
| 需求文件 | `./ddoc/<module>_req.md` | 原始单模块需求 | **极少读取** — 仅用于解决模块文档中出现的矛盾 |

按照 `.claude/skills/shared/HierarchyFilelist.md` 中的公共流程，从顶层骨架出发遍历例化层次，构建该 IP 内全部子模块的列表（使用其中基于 grep 的提取方法——不要通读每一份 RTL 文件）。

## 步骤 2 — 检测并补全文档缺口

针对 IP 中的每一个子模块：

1. 检查 `./doc/` 或 `./lib/` 目录下是否存在对应的文档文件。
2. 如果文档缺失，先使用 `vexplain` 从 RTL 源码生成文档，再继续后续流程。
3. 如果设计方案文件缺失但 RTL 存在，将其记录为文档缺口——切勿凭空推断未在文档中记载的架构。

在所有子模块均具备完整文档之前，不要进入步骤 3。

## 步骤 3 — 生成 IP 文档

在 `./doc/<ip_name>.md` 创建 IP 文档。

### 必需章节

#### 1. IP 概述（IP Overview）

- 一段话概述该 IP 的设计目标、目标应用场景及核心特性
- 列出所有子模块，每个子模块附一句话简介

#### 2. 架构（Architecture）

- 使用 mermaid 格式绘制 IP 架构框图，展示全部子模块及其互连关系
- 信息来源：`varch` 设计方案或顶层骨架

#### 3. 顶层端口说明（Top-Level Port Description）

- 完整端口表，包含列：名称（Name）、方向（Direction）、位宽（Width）、描述（Description）
- 信息来源：`./rtl/<ip_name>_top.v`

#### 4. 模块间接口表（Inter-Module Interface Table）

- 子模块间的每组接口各占一张表
- 包含列：信号名（Signal Name）、方向（相对于主端，Direction (relative to master)）、位宽（Width）、描述（Description）
- 信息来源：`varch` 设计方案及顶层骨架中的 wire 声明

#### 5. 子模块说明（Submodule Descriptions）

针对每个子模块，提供精炼摘要：

- 用途（一段话）
- 端口表
- 核心功能行为

不要逐字照搬完整的模块文档——将其提炼至满足 IP 集成所需的详略程度即可。

#### 6. 集成指南（Integration Guide）

- 顶层模块的例化示例，连接所有端口
- 参数说明及推荐取值
- 确保正常工作的各类约束与要求（时钟频率、复位序列、接口协议）

#### 7. 综合结果（Synthesis Results） _（仅当 `./synth/<ip_name>_top/synth_report.md` 存在时包含）_

所有数值均直接取自 `synth/<ip_name>_top/synth_report.md`。严禁篡改或重新解读数据。

包含内容：

- **配置表（Configuration table）**：目标流程（FPGA / IC）、目标器件或工艺库（target part / library）、时钟约束、综合模式、日期
- **资源利用率 / 面积表（Resource utilization / Area table）**：FPGA 分支列出 LUT、FF、BRAM、DSP（已用 / 可用 / 占比 %）；IC 分支列出组合逻辑面积、时序逻辑面积、总单元面积与单元数
- **时序摘要表（Timing summary table）**：时钟周期、WNS、TNS、Fmax、PASS/FAIL 状态
- **功耗估算表（Power estimate table）**：动态功耗（Dynamic）、静态功耗（Static）、总功耗（Total）
- **综合警告（Synthesis warnings）**：列出值得关注的警告，或注明“无（None）”
- 在本节底部附上说明：`Full synthesis artifacts: synth/<ip_name>_top/`

如果综合报告不存在，则彻底省略本节——不要保留占位符，也不要注明其缺失。

### 编写规范

- 面向负责集成该 IP 的工程师编写，而非面向实现该 IP 的开发者
- 不要包含内部实现细节或底层 RTL 代码细节
- 保持子模块摘要简洁精炼——完整细节通过链接指向 `./doc/<module>.md`
- 所有架构框图必须使用 mermaid 格式
