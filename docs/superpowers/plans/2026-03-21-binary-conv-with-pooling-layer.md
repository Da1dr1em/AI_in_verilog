# binary_conv_layer + pooling_layer Integration Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 新增一个最小独立联测 testbench，验证 `binary_conv_layer` 的单通道输出能被 `pooling_layer` 在固定参数下直接消费，并在第 4 个有效特征事件上产生唯一正确的池化结果。

**Architecture:** testbench 直接驱动 `binary_conv_layer.window_in/window_valid`，并将 `feature_out/feature_valid` 1:1 连接到 `pooling_layer.feature_in/feature_valid`。联测严格固定为 `KERNEL_SIZE=2`、`NUM_KERNELS=1`、`NUM_CHANNELS=1`、`INPUT_WIDTH=2`、`INPUT_HEIGHT=2`，通过 4 个有效卷积输入事件构造单通道 `2x2` 特征图，并按 `posedge + #1` 口径验证卷积黄金序列 `1,0,1,0` 与最终池化输出 `1`；testbench 必须在 PASS 路径调用 `$finish`，确保 `run -all` 可结束。

**Tech Stack:** Verilog HDL、ModelSim/QuestaSim（`vlog`、`vsim`）、独立 testbench、固定黄金断言

---

## 文件结构

- Create: `tb/binary_conv_with_pooling_layer_tb.v`
  - 单一职责：承载本轮 `binary_conv_layer -> pooling_layer` 的最小直连联测。
  - 内容范围：时钟/复位、固定参数、两模块实例化、固定权重与窗口激励、有效事件计数、黄金断言、统一 PASS 标记、显式 `$finish` 终止仿真。
- Read for reference: `docs/superpowers/specs/2026-03-21-binary-conv-with-pooling-layer-design.md`
  - 规格基线：固定参数、bit 映射、4 个窗口字面量、黄金结果与完成判定。
- Read for pattern only: `tb/binary_conv_layer_tb.v`
  - 参考卷积层现有窗口/权重字面量风格，不复用多场景结构。
- Read for pattern only: `tb/pooling_layer_tb.v`
  - 参考 `posedge + #1` 检查与 `pooled_valid` 时序风格，不引入额外 reset/invalid 场景。

> 本轮不修改 `binary_conv_layer.v`、`binary_conv_kernel.v`、`pooling_layer.v`。本计划默认且预期只新增 `tb/binary_conv_with_pooling_layer_tb.v`；若出现联测失败，应先把失败归因记录清楚，但本轮仍不得通过修改 RTL 来收口。

### Task 1: 搭建最小直连联测骨架

**Files:**
- Create: `tb/binary_conv_with_pooling_layer_tb.v`
- Read: `docs/superpowers/specs/2026-03-21-binary-conv-with-pooling-layer-design.md`
- Read: `tb/binary_conv_layer_tb.v`
- Read: `tb/pooling_layer_tb.v`

- [ ] **Step 1: 写最小 testbench 骨架与固定参数**

```verilog
`timescale 1ns/1ps

module binary_conv_with_pooling_layer_tb;
  localparam KERNEL_SIZE  = 2;
  localparam NUM_KERNELS  = 1;
  localparam NUM_CHANNELS = 1;
  localparam INPUT_WIDTH  = 2;
  localparam INPUT_HEIGHT = 2;
```

要求：
- 建立 `clk`、`rst_n`、`window_in`、`window_valid`、`weights_flat`
- 建立 `feature_out`、`feature_valid`、`pooled_out`、`pooled_valid`
- 建立 `always #5 clk = ~clk;`

- [ ] **Step 2: 按规格完成两模块实例化与直连**

```verilog
binary_conv_layer #(
  .KERNEL_SIZE(KERNEL_SIZE),
  .NUM_KERNELS(NUM_KERNELS)
) u_binary_conv_layer (...);

pooling_layer #(
  .NUM_CHANNELS(NUM_CHANNELS),
  .INPUT_WIDTH(INPUT_WIDTH),
  .INPUT_HEIGHT(INPUT_HEIGHT)
) u_pooling_layer (...);
```

要求：
- `feature_out -> feature_in`
- `feature_valid -> feature_valid`
- 位宽必须由显式参数保证一致，不允许隐式扩展/截断

- [ ] **Step 3: 固定权重与初始值**

```verilog
initial begin
  clk          = 1'b0;
  rst_n        = 1'b0;
  window_in    = 4'b0000;
  window_valid = 1'b0;
  weights_flat = 4'b1101;
end
```

要求：
- 明确本轮唯一卷积核权重为 `4'b1101`
- 初始值保持最小，不引入额外数组/多场景状态
- 复位至少保持到 2 个 `posedge clk` 之后，再在一个 `negedge clk` 释放

- [ ] **Step 4: 写独立编译命令并确认骨架可编译**

Run:
```bash
vlog "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/binary_conv_layer.v" "D:/Working/AI_in_verilog/pooling_layer.v" "D:/Working/AI_in_verilog/tb/binary_conv_with_pooling_layer_tb.v"
```

Expected:
- 编译成功
- 0 error
- 若失败，只修 testbench 骨架或端口连接，不扩展范围

- [ ] **Step 5: 提交骨架（仅当 Step 4 通过后）**

```bash
git add tb/binary_conv_with_pooling_layer_tb.v
git commit -m "test: add binary conv pooling integration skeleton"
```

### Task 2: 补齐 4 个有效卷积事件与黄金断言

**Files:**
- Modify: `tb/binary_conv_with_pooling_layer_tb.v`
- Read: `docs/superpowers/specs/2026-03-21-binary-conv-with-pooling-layer-design.md`

- [ ] **Step 1: 写有效事件计数器与黄金函数**

```verilog
integer feature_count;
integer next_feature_count;

function expected_feature_by_index;
  input integer feature_index;
  begin
    case (feature_index)
      1: expected_feature_by_index = 1'b1;
      2: expected_feature_by_index = 1'b0;
      3: expected_feature_by_index = 1'b1;
      4: expected_feature_by_index = 1'b0;
      default: expected_feature_by_index = 1'bx;
    endcase
  end
endfunction
```

要求：
- 黄金序列必须固定为 `1,0,1,0`
- 不引入参数化黄金生成器，保持最小手算形式

- [ ] **Step 2: 写驱动 task，强制使用 `negedge` 施加输入**

```verilog
task drive_window;
  input [KERNEL_SIZE*KERNEL_SIZE-1:0] window_bits;
  begin
    @(negedge clk);
    window_in    = window_bits;
    window_valid = 1'b1;
  end
endtask
```

要求：
- 严格符合 spec：在目标采样 `posedge` 前一个 `negedge` 施加
- 不允许在 `posedge` 当拍改 stimulus
- 4 个事件可以连续保持 `window_valid=1` 形成连续有效流；在第 4 个事件检查完成后，必须于下一个 `negedge clk` 把 `window_valid` 拉回 `0`

- [ ] **Step 3: 写“非输出拍”检查 task（事件 1~3）**

```verilog
task check_non_output_event;
  input [KERNEL_SIZE*KERNEL_SIZE-1:0] expected_window;
  begin
    @(posedge clk);
    #1;
    next_feature_count = feature_count + 1;
    if (feature_valid !== 1'b1) $fatal(1);
    if (window_in !== expected_window) $fatal(1);
    if (feature_out[0] !== expected_feature_by_index(next_feature_count)) $fatal(1);
    if (pooled_valid !== 1'b0) $fatal(1);
    feature_count = next_feature_count;
  end
endtask
```

要求：
- 前 3 个有效事件都必须检查 `feature_valid=1`
- 前 3 个有效事件都必须检查 `pooled_valid=0`
- 断言必须和“第几个有效事件”绑定，防 off-by-one

- [ ] **Step 4: 写“输出拍”检查 task（事件 4）**

```verilog
task check_output_event;
  input [KERNEL_SIZE*KERNEL_SIZE-1:0] expected_window;
  begin
    @(posedge clk);
    #1;
    next_feature_count = feature_count + 1;
    if (feature_valid !== 1'b1) $fatal(1);
    if (window_in !== expected_window) $fatal(1);
    if (feature_out[0] !== expected_feature_by_index(next_feature_count)) $fatal(1);
    if (pooled_valid !== 1'b1) $fatal(1);
    if (pooled_out[0] !== 1'b1) $fatal(1);
    feature_count = next_feature_count;
  end
endtask
```

要求：
- 第 4 个有效事件必须是唯一输出拍
- 池化黄金值固定为 `1`

- [ ] **Step 5: 按规格写入 4 个窗口字面量并串起主流程**

```verilog
// window #1 -> 4'b1001
// window #2 -> 4'b1110
// window #3 -> 4'b1101
// window #4 -> 4'b0100
```

主流程要求：
- 复位释放后依次驱动 4 个有效窗口
- 事件 1~3 用 `check_non_output_event`
- 事件 4 用 `check_output_event`
- 第 4 个事件检查完成后，于下一个 `negedge clk` 将 `window_valid=0`、`window_in=0`
- 完成后断言 `feature_count == 4`
- 统一 PASS 标记后必须调用 `$finish`

- [ ] **Step 6: 先跑一次联测，记录 RED/GREEN 结果**

Run:
```bash
vlog "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/binary_conv_layer.v" "D:/Working/AI_in_verilog/pooling_layer.v" "D:/Working/AI_in_verilog/tb/binary_conv_with_pooling_layer_tb.v" && vsim -c binary_conv_with_pooling_layer_tb -do "run -all; quit -f"
```

Expected:
- 该步骤是本轮 TDD 闸口：必须先执行一次完整联测并记录首轮结果
- 若首轮失败：保留失败证据，进入 Task 3
- 若首轮通过：也要明确记录“首轮即 GREEN”，再进入 Task 3，对契约与输出口径做最小收敛

- [ ] **Step 7: 提交黄金断言版本（仅当联测命令已执行）**

```bash
git add tb/binary_conv_with_pooling_layer_tb.v
git commit -m "test: add binary conv pooling golden checks"
```

### Task 3: 按证据做最小修正并收敛联测契约

**Files:**
- Modify: `tb/binary_conv_with_pooling_layer_tb.v`
- Read: `docs/superpowers/specs/2026-03-21-binary-conv-with-pooling-layer-design.md`

- [ ] **Step 1: 判断失败归属，只允许按证据修正**

检查顺序：
1. `window_in` 字面量是否与 spec 编码一致
2. `feature_out[0]` 黄金序列是否真为 `1,0,1,0`
3. `pooling_layer` 是否在第 4 个有效事件输出 `pooled_valid=1`
4. 是否存在 TB 自身 off-by-one

要求：
- 只允许修 testbench
- 若证据显示 RTL 与预期不一致，本轮只记录失败归因，不通过改 RTL 收口

- [ ] **Step 2: 若没有 RTL 偏差，仅补 root cause note 与统一 PASS 标记**

```verilog
// Root cause note: no deviation observed in direct-connect conv-to-pooling integration scenarios.
$display("PASS: binary_conv_layer + pooling_layer integration scenarios");
```

要求：
- root cause note 放在关键断言附近
- PASS 标记统一且语义明确

- [ ] **Step 3: 重跑完整联测，确认修正后通过**

Run:
```bash
vlog "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/binary_conv_layer.v" "D:/Working/AI_in_verilog/pooling_layer.v" "D:/Working/AI_in_verilog/tb/binary_conv_with_pooling_layer_tb.v" && vsim -c binary_conv_with_pooling_layer_tb -do "run -all; quit -f"
```

Expected:
- 输出统一 PASS 标记
- 无 `ERROR` / 无 `$fatal`

- [ ] **Step 4: 提交最小修正版（仅提交联测相关文件）**

```bash
git add tb/binary_conv_with_pooling_layer_tb.v
git commit -m "test: finalize binary conv pooling integration"
```

### Task 4: 最终验证与规格核对

**Files:**
- Read: `tb/binary_conv_with_pooling_layer_tb.v`
- Read: `docs/superpowers/specs/2026-03-21-binary-conv-with-pooling-layer-design.md`

- [ ] **Step 1: 运行最终完整联测**

Run:
```bash
vlog "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/binary_conv_layer.v" "D:/Working/AI_in_verilog/pooling_layer.v" "D:/Working/AI_in_verilog/tb/binary_conv_with_pooling_layer_tb.v" && vsim -c binary_conv_with_pooling_layer_tb -do "run -all; quit -f"
```

Expected:
- PASS: `binary_conv_layer + pooling_layer integration scenarios`
- 编译/仿真无 error

- [ ] **Step 2: 按规格逐条核对覆盖**

检查清单：
- `KERNEL_SIZE=2`
- `NUM_KERNELS=1`
- `NUM_CHANNELS=1`
- `INPUT_WIDTH=2`
- `INPUT_HEIGHT=2`
- `weights_flat = 4'b1101`
- 4 个窗口编码分别为 `4'b1001`、`4'b1110`、`4'b1101`、`4'b0100`
- 卷积黄金序列为 `1,0,1,0`
- 前 3 个事件 `pooled_valid=0`
- 第 4 个事件 `pooled_valid=1`
- 第 4 个事件 `pooled_out[0]=1`
- 统一 PASS 标记存在

- [ ] **Step 3: 若有缺口，只补最小断言，不扩范围**

要求：
- 只允许补当前规格内缺少的最小断言
- 不新增 reset、invalid、多通道、多窗口额外场景

- [ ] **Step 4: 做最终代码审查并准备收尾**

审查目标：
- 仅新增 testbench
- 无 scope creep
- 与 spec 一致
- 无未解释的多余逻辑

完成条件：
- Task 1~4 证据完整
- 可进入分支收尾流程
