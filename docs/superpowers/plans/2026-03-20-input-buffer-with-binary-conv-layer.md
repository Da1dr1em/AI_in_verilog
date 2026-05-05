# input_buffer + binary_conv_layer Integration Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 新增 `input_buffer -> binary_conv_layer` 的最小直连联测，验证 valid-only 滑窗能够被单卷积核配置正确消费，并在 4 个有效窗口事件上输出与黄金表一致的二值卷积结果。

**Architecture:** 保持 `input_buffer.v` 与 `binary_conv_layer.v` 接口不变，只新增一个独立联测 testbench。testbench 固定 `3x3` 图像、`2x2` kernel、`NUM_KERNELS=1`，直接连接 `window_out/window_valid` 到卷积层输入，并在 `posedge + #1` 上按有效窗口事件计数检查 `feature_valid/feature_out[0]`。

**Tech Stack:** Verilog HDL、ModelSim/QuestaSim（`vlog` / `vsim`）、Git、Superpowers TDD workflow

---

## File Structure

- Create: `tb/input_buffer_with_binary_conv_layer_tb.v`
  - 责任：独立完成 `input_buffer` 与 `binary_conv_layer` 的最小直连联测，不混入 pooling 或更高层链路
- Reference: `input_buffer.v`
  - 责任：提供 valid-only 滑窗输出
- Reference: `binary_conv_layer.v`
  - 责任：消费窗口并输出单卷积核二值结果
- Reference: `binary_conv_kernel.v`
  - 责任：提供卷积核数学语义依据（XNOR 匹配数与阈值比较）
- Reference: `docs/superpowers/specs/2026-03-20-input-buffer-with-binary-conv-layer-design.md`
  - 责任：作为联测契约、黄金结果表与时序口径的唯一规范来源
- Reference: `tb/input_buffer_tb.v`
  - 责任：参考 `input_buffer` 当前 testbench 风格（`negedge` 驱动、`posedge + #1` 检查）

## Implementation Notes

- 不修改 `input_buffer.v` 或 `binary_conv_layer.v`，除非联测证据直接证明规格偏差。
- 本轮固定参数：`IMAGE_WIDTH=3`、`IMAGE_HEIGHT=3`、`KERNEL_SIZE=2`、`NUM_KERNELS=1`。
- 本轮固定卷积核：

```verilog
weights_flat = 4'b1101
```

- 本轮黄金结果序列固定为：

```text
window #1 -> feature_out[0] = 1
window #2 -> feature_out[0] = 0
window #3 -> feature_out[0] = 0
window #4 -> feature_out[0] = 0
```

- 仅在 `window_valid=1` / `feature_valid=1` 的有效窗口事件上检查 `feature_out[0]`。
- `window_valid=0` 时不对 `feature_out[0]` 做值断言。
- 本轮不扩展 pause/reset/参数化增强联测。

### Task 1: 搭建最小直连联测 testbench

**Files:**
- Create: `tb/input_buffer_with_binary_conv_layer_tb.v`
- Reference: `input_buffer.v`
- Reference: `binary_conv_layer.v`
- Reference: `binary_conv_kernel.v`
- Reference: `docs/superpowers/specs/2026-03-20-input-buffer-with-binary-conv-layer-design.md`
- Reference: `tb/input_buffer_tb.v`

- [ ] **Step 1: 写 testbench 骨架与直连实例**

创建独立 testbench，固定参数：

```verilog
`timescale 1ns/1ps

module input_buffer_with_binary_conv_layer_tb;
  localparam IMAGE_WIDTH = 3;
  localparam IMAGE_HEIGHT = 3;
  localparam KERNEL_SIZE = 2;
  localparam NUM_KERNELS = 1;

  reg clk;
  reg rst_n;
  reg pixel_in;
  reg pixel_valid;
  wire [KERNEL_SIZE*KERNEL_SIZE-1:0] window_out;
  wire window_valid;
  wire [9:0] pixel_cnt;
  wire image_done;
  reg [NUM_KERNELS*KERNEL_SIZE*KERNEL_SIZE-1:0] weights_flat;
  wire [NUM_KERNELS-1:0] feature_out;
  wire feature_valid;
```

实例化并直接连接：

```verilog
input_buffer #(... ) input_buffer_dut (...);
binary_conv_layer #(... ) conv_dut (
  .window_in(window_out),
  .window_valid(window_valid),
  .weights_flat(weights_flat),
  .feature_out(feature_out),
  .feature_valid(feature_valid)
);
```

- [ ] **Step 2: 固定输入图像、卷积核与黄金结果**

在 testbench 中写死：

```verilog
weights_flat = 4'b1101;
```

并用注释固定 3x3 图像与黄金结果序列：

```text
image:
1 0 1
0 1 1
1 0 0

golden:
window #1 -> 1
window #2 -> 0
window #3 -> 0
window #4 -> 0
```

- [ ] **Step 3: 写基础驱动任务与有效窗口计数器**

新增驱动任务，沿用工程风格：
- `negedge clk` 驱动 `pixel_in/pixel_valid`
- `posedge clk + #1` 检查输出

同时新增：

```verilog
integer window_count;
integer next_window_count;
```

并固定事件顺序为：

```verilog
if (window_valid) begin
  next_window_count = window_count + 1;
  window_count = next_window_count;
end
```

后续断言必须按 **更新后的 `next_window_count` / `window_count`** 识别第 1~4 个有效窗口事件，避免出现先 case 后加 1 的 off-by-one 错位。

- [ ] **Step 4: 写无效窗口拍的基础断言**

在窗口尚未形成的拍上，只断言：

```verilog
if (window_valid !== 1'b0) begin
  $display("ERROR: window_valid must stay low before first full window");
  $fatal(1);
end
if (feature_valid !== 1'b0) begin
  $display("ERROR: feature_valid must stay low when window_valid is 0");
  $fatal(1);
end
```

不要在这些拍上检查 `feature_out[0]`。

- [ ] **Step 5: 运行 testbench，确认基础断言具备判定能力**

Run:
```bash
vlog "D:/Working/AI_in_verilog/input_buffer.v" "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/binary_conv_layer.v" "D:/Working/AI_in_verilog/tb/input_buffer_with_binary_conv_layer_tb.v" && vsim -c input_buffer_with_binary_conv_layer_tb -do "run -all; quit -f"
```

Expected:
- 若仿真失败或断言失败，记录失败点并进入下一步补完整窗口事件断言
- 若最小断言已通过，也继续补完整窗口与黄金结果检查
- 这一轮的目标不是强行制造失败，而是先建立可判定的 RED/ GREEN 门：后续黄金断言一旦写入，必须先运行一次并记录其首轮结果，再决定是否修正实现

- [ ] **Step 6: Commit**

```bash
git add tb/input_buffer_with_binary_conv_layer_tb.v
git commit -m "test: add input_buffer and binary_conv_layer integration skeleton"
```

### Task 2: 固定 4 个有效窗口事件与黄金结果断言

**Files:**
- Modify: `tb/input_buffer_with_binary_conv_layer_tb.v`
- Reference: `docs/superpowers/specs/2026-03-20-input-buffer-with-binary-conv-layer-design.md`

- [ ] **Step 1: 写 4 个有效窗口事件断言**

按照黄金表，为每个有效窗口事件写出固定断言：

```verilog
case (window_count)
  1: expected_feature = 1'b1;
  2: expected_feature = 1'b0;
  3: expected_feature = 1'b0;
  4: expected_feature = 1'b0;
  default: begin
    $display("ERROR: unexpected extra valid window #%0d", window_count);
    $fatal(1);
  end
endcase
```

- [ ] **Step 2: 在有效窗口拍同时检查 feature_valid 与 feature_out[0]**

在 `window_valid=1` 的检查点上断言：

```verilog
if (feature_valid !== 1'b1) begin
  $display("ERROR: feature_valid must assert with window_valid at window #%0d", window_count);
  $fatal(1);
end
if (feature_out[0] !== expected_feature) begin
  $display("ERROR: feature_out mismatch at window #%0d expected=%0b got=%0b", window_count, expected_feature, feature_out[0]);
  $fatal(1);
end
```

- [ ] **Step 3: 显式检查有效窗口总数必须为 4**

在图像输入结束后，增加最终断言：

```verilog
if (window_count !== 4) begin
  $display("ERROR: expected 4 valid windows, got %0d", window_count);
  $fatal(1);
end
```

- [ ] **Step 4: 运行 testbench，建立黄金断言的 RED / GREEN 结果**

Run:
```bash
vlog "D:/Working/AI_in_verilog/input_buffer.v" "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/binary_conv_layer.v" "D:/Working/AI_in_verilog/tb/input_buffer_with_binary_conv_layer_tb.v" && vsim -c input_buffer_with_binary_conv_layer_tb -do "run -all; quit -f"
```

Expected:
- 若联测失败，失败信息能定位到第几个有效窗口事件出错；该结果作为后续最小修正的 RED 证据
- 若联测直接通过，也要把该次结果作为 GREEN 基线记录下来，再进入下一任务决定是否需要任何修正

- [ ] **Step 5: Commit**

```bash
git add tb/input_buffer_with_binary_conv_layer_tb.v
git commit -m "test: add golden checks for input-buffer conv integration"
```

### Task 3: 对失败点做最小修正并收敛联测契约

**Files:**
- Modify: `tb/input_buffer_with_binary_conv_layer_tb.v`
- Modify: `input_buffer.v` (only if test evidence requires)
- Modify: `binary_conv_layer.v` (only if test evidence requires)
- Modify: `binary_conv_kernel.v` (only if test evidence requires)
- Reference: `docs/superpowers/specs/2026-03-20-input-buffer-with-binary-conv-layer-design.md`

- [ ] **Step 1: 根据失败证据判断问题归属**

按规格中的优先顺序定位：
1. testbench 手算错误
2. `input_buffer.window_out` 位序与假设不一致
3. `binary_conv_layer` 对 `window_in` 的位解释与假设不同
4. `feature_valid/feature_out` 拍点口径不一致

把判断记录到 testbench 对应断言上方的行内注释中，例如：

```verilog
// Root cause note: binary_conv_layer consumes window bits in a different order than the integration spec assumes.
```

若当前联测已无偏差，则记录：

```verilog
// Root cause note: no deviation observed in direct-connect integration scenarios.
```

- [ ] **Step 2: 仅在发现规格偏差时做最小修正**

若 Step 1 发现偏差，优先按最小原则修正：
- 若手算错误，只修改 testbench 黄金结果或注释
- 若位序假设错误，只修改与证据直接相关的模块或断言
- 若 `feature_valid` / `feature_out` 拍点不符，修正契约实现或 testbench 假设，但不得引入模糊过渡写法

不允许：
- 顺手扩大到 pause/reset 联测
- 引入额外寄存桥接
- 修改无关模块

- [ ] **Step 3: 重跑联测，确认修正后通过**

Run:
```bash
vlog "D:/Working/AI_in_verilog/input_buffer.v" "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/binary_conv_layer.v" "D:/Working/AI_in_verilog/tb/input_buffer_with_binary_conv_layer_tb.v" && vsim -c input_buffer_with_binary_conv_layer_tb -do "run -all; quit -f"
```

Expected:
- 4 个有效窗口事件全部通过
- `feature_valid` 与 `window_valid` 同拍对齐
- `feature_out[0]` 与黄金表一致

- [ ] **Step 4: 增加统一 PASS 标记**

在 testbench 末尾输出：

```verilog
$display("PASS: input_buffer + binary_conv_layer integration scenarios");
$finish;
```

- [ ] **Step 5: 再次运行完整联测，确认 PASS 标记出现**

Run:
```bash
vlog "D:/Working/AI_in_verilog/input_buffer.v" "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/binary_conv_layer.v" "D:/Working/AI_in_verilog/tb/input_buffer_with_binary_conv_layer_tb.v" && vsim -c input_buffer_with_binary_conv_layer_tb -do "run -all; quit -f"
```

Expected:
- 编译通过
- 仿真输出 `PASS: input_buffer + binary_conv_layer integration scenarios`
- 无 `ERROR:` 输出

- [ ] **Step 6: Commit**

```bash
git add tb/input_buffer_with_binary_conv_layer_tb.v
# 仅当联测证据直接证明需要修改模块时，再额外添加对应文件：
# git add input_buffer.v
# git add binary_conv_layer.v
# git add binary_conv_kernel.v
git commit -m "test: add input-buffer conv integration coverage"
```

### Task 4: 做最终验证并核对规格覆盖

**Files:**
- Verify: `tb/input_buffer_with_binary_conv_layer_tb.v`
- Verify: `input_buffer.v`
- Verify: `binary_conv_layer.v`
- Verify: `binary_conv_kernel.v`
- Reference: `docs/superpowers/specs/2026-03-20-input-buffer-with-binary-conv-layer-design.md`

- [ ] **Step 1: 运行最终完整联测**

Run:
```bash
vlog "D:/Working/AI_in_verilog/input_buffer.v" "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/binary_conv_layer.v" "D:/Working/AI_in_verilog/tb/input_buffer_with_binary_conv_layer_tb.v" && vsim -c input_buffer_with_binary_conv_layer_tb -do "run -all; quit -f"
```

Expected:
- 编译无错误
- 仿真 PASS
- 无 `ERROR:` 输出

- [ ] **Step 2: 对照规格逐条核对覆盖**

按规格检查以下条目已被实现或测试覆盖：
- `NUM_KERNELS=1` 固定单核联测
- `weights_flat = 4'b1101`
- 黄金结果序列 `1,0,0,0`
- `feature_valid` 与 `window_valid` 同拍对齐
- 仅在有效窗口事件上检查 `feature_out[0]`
- 有效窗口总数固定为 4
- 输出顺序与窗口顺序一致

如有缺口，先记录再进入下一步。

- [ ] **Step 3: 如有必要，补一条最小断言并重跑**

若步骤 2 发现某条规格没有明确断言，则补一条最小断言，例如：

```verilog
if (feature_valid !== window_valid) begin
  $display("ERROR: feature_valid must track window_valid");
  $fatal(1);
end
```

然后重新运行：

```bash
vlog "D:/Working/AI_in_verilog/input_buffer.v" "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/binary_conv_layer.v" "D:/Working/AI_in_verilog/tb/input_buffer_with_binary_conv_layer_tb.v" && vsim -c input_buffer_with_binary_conv_layer_tb -do "run -all; quit -f"
```

Expected:
- 新增断言通过
- 不引入回归

- [ ] **Step 4: Commit**

```bash
git add tb/input_buffer_with_binary_conv_layer_tb.v
# 仅当本任务中确实修改了模块文件时，再显式添加对应文件：
# git add input_buffer.v
# git add binary_conv_layer.v
# git add binary_conv_kernel.v
git commit -m "test: finalize input-buffer conv integration coverage"
```
