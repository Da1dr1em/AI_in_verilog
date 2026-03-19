# Binary Conv Layer Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 实现一个单输入通道、纯组合、并行多核、外部扁平化权重输入的 `binary_conv_layer`，并通过 ModelSim 模块级测试验证多核映射、`weights_flat` 切片顺序和 `feature_valid` 透传语义。

**Architecture:** 该模块复用现有 `binary_conv_kernel` 作为单核计算原语，通过 `generate` 并行实例化多个 kernel，并将 `weights_flat` 按固定切片规则映射到 `feature_out[k]`。输出保持 0-cycle latency，`feature_valid` 直接透传 `window_valid`，本轮不引入 ROM、寄存器、多通道和位置信号。

**Tech Stack:** Verilog HDL, ModelSim/QuestaSim, 纯组合逻辑, 参数化 generate, TDD

---

## File Structure

### Files to Create
- `D:/Working/AI_in_verilog/binary_conv_layer.v`
  - `binary_conv_layer` 最小实现
  - 负责 `weights_flat` 切片、并行实例组织、`feature_out` 拼接和 `feature_valid` 透传
- `D:/Working/AI_in_verilog/tb/binary_conv_layer_tb.v`
  - `binary_conv_layer` 模块级 testbench
  - 验证多核并行输出、权重切片顺序、`feature_valid` 透传和参数化场景

### Files to Reference
- `D:/Working/AI_in_verilog/binary_conv_kernel.v`
  - 单核卷积原语，必须被复用
- `D:/Working/AI_in_verilog/docs/superpowers/specs/2026-03-18-binary-conv-layer-design.md`
  - 当前实现必须遵循的层级规格
- `D:/Working/AI_in_verilog/docs/superpowers/specs/2026-03-18-binary-conv-kernel-design.md`
  - 单核位序与阈值语义参考
- `D:/Working/AI_in_verilog/input_buffer.v`
  - 用于确认 `window_out` / `window_valid` 对接语义

### Required Directories
- `D:/Working/AI_in_verilog/tb`
  - 若不存在，执行前先创建

---

### Task 1: 建立 failing test 并锁定层接口

**Files:**
- Create: `D:/Working/AI_in_verilog/tb/binary_conv_layer_tb.v`
- Create: `D:/Working/AI_in_verilog/binary_conv_layer.v`
- Reference: `D:/Working/AI_in_verilog/docs/superpowers/specs/2026-03-18-binary-conv-layer-design.md`

- [ ] **Step 1: 编写最小 failing testbench**

```verilog
`timescale 1ns/1ps

module binary_conv_layer_tb;
    localparam KERNEL_SIZE = 3;
    localparam NUM_KERNELS = 4;
    localparam WINDOW_WIDTH = KERNEL_SIZE * KERNEL_SIZE;
    localparam WEIGHTS_WIDTH = NUM_KERNELS * WINDOW_WIDTH;

    reg  [WINDOW_WIDTH-1:0]  window_in;
    reg                      window_valid;
    reg  [WEIGHTS_WIDTH-1:0] weights_flat;
    wire [NUM_KERNELS-1:0]   feature_out;
    wire                     feature_valid;

    binary_conv_layer #(
        .KERNEL_SIZE(KERNEL_SIZE),
        .NUM_KERNELS(NUM_KERNELS)
    ) dut (
        .window_in(window_in),
        .window_valid(window_valid),
        .weights_flat(weights_flat),
        .feature_out(feature_out),
        .feature_valid(feature_valid)
    );

    initial begin
        window_in    = 9'b111111111;
        window_valid = 1'b1;
        weights_flat = {
            9'b000000000,
            9'b111100000,
            9'b111111111,
            9'b111111111
        };
        #1;

        if (feature_valid !== 1'b1) begin
            $display("FAIL: feature_valid should follow window_valid");
            $fatal(1);
        end

        if (feature_out !== 4'b0011) begin
            $display("FAIL: expected feature_out=0011, got %b", feature_out);
            $fatal(1);
        end

        $display("PASS: binary_conv_layer basic behavior");
        $finish;
    end
endmodule
```

说明：
- `feature_out[0]` 应对应最低位段权重 `9'b111111111`，输出 1
- `feature_out[1]` 应对应下一段权重 `9'b111111111`，输出 1
- `feature_out[2]` 权重 `9'b111100000`，阈值为 4，输出应为 0
- `feature_out[3]` 权重 `9'b000000000`，输出应为 0

- [ ] **Step 2: 运行仿真，确认当前失败**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/binary_conv_layer.v" "D:/Working/AI_in_verilog/tb/binary_conv_layer_tb.v" && vsim -c binary_conv_layer_tb -do "run -all; quit -f"
```

Expected:
- 若 `binary_conv_layer.v` 仍不存在或未定义，编译/链接失败
- 或存在占位实现时，行为检查失败
- 不要求固定失败形式，但必须处于红灯状态

- [ ] **Step 3: 写最小接口骨架**

```verilog
module binary_conv_layer #(
    parameter KERNEL_SIZE = 5,
    parameter NUM_KERNELS = 8
)(
    input  wire [KERNEL_SIZE*KERNEL_SIZE-1:0]              window_in,
    input  wire                                            window_valid,
    input  wire [NUM_KERNELS*KERNEL_SIZE*KERNEL_SIZE-1:0] weights_flat,
    output wire [NUM_KERNELS-1:0]                          feature_out,
    output wire                                            feature_valid
);
    assign feature_out   = {NUM_KERNELS{1'b0}};
    assign feature_valid = 1'b0;
endmodule
```

- [ ] **Step 4: 重新运行仿真，确认从“编译失败”变成“行为失败”**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/binary_conv_layer.v" "D:/Working/AI_in_verilog/tb/binary_conv_layer_tb.v" && vsim -c binary_conv_layer_tb -do "run -all; quit -f"
```

Expected:
- 编译通过
- testbench 在 `feature_valid` 或 `feature_out` 断言处失败

- [ ] **Step 5: 记录当前 failing 基线**

若当前目录已初始化为 git 仓库，则执行：

```bash
git add "D:/Working/AI_in_verilog/binary_conv_layer.v" "D:/Working/AI_in_verilog/tb/binary_conv_layer_tb.v"
git commit -m "test: add binary conv layer failing test"
```

若当前目录不是 git 仓库，则跳过提交，只在执行记录中注明“已完成 binary_conv_layer failing 基线建立”。

---

### Task 2: 实现最小多核并行逻辑

**Files:**
- Modify: `D:/Working/AI_in_verilog/binary_conv_layer.v`
- Test: `D:/Working/AI_in_verilog/tb/binary_conv_layer_tb.v`

- [ ] **Step 1: 在 testbench 中增加 `feature_valid=0` 用例**

```verilog
window_in    = 9'b111111111;
window_valid = 1'b0;
weights_flat = {
    9'b111111111,
    9'b111111111,
    9'b111111111,
    9'b111111111
};
#1;
if (feature_valid !== 1'b0) begin
    $display("FAIL: feature_valid should be 0 when window_valid is 0");
    $fatal(1);
end
```

目标：锁定 `feature_valid = window_valid` 的语义。

- [ ] **Step 2: 运行仿真，确认新增用例当前仍失败**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/binary_conv_layer.v" "D:/Working/AI_in_verilog/tb/binary_conv_layer_tb.v" && vsim -c binary_conv_layer_tb -do "run -all; quit -f"
```

Expected:
- 当前占位实现仍无法通过全部断言

- [ ] **Step 3: 写最小实现代码**

```verilog
module binary_conv_layer #(
    parameter KERNEL_SIZE = 5,
    parameter NUM_KERNELS = 8
)(
    input  wire [KERNEL_SIZE*KERNEL_SIZE-1:0]              window_in,
    input  wire                                            window_valid,
    input  wire [NUM_KERNELS*KERNEL_SIZE*KERNEL_SIZE-1:0] weights_flat,
    output wire [NUM_KERNELS-1:0]                          feature_out,
    output wire                                            feature_valid
);
    localparam integer KERNEL_BITS = KERNEL_SIZE * KERNEL_SIZE;

    genvar k;
    generate
        for (k = 0; k < NUM_KERNELS; k = k + 1) begin : kernel_array
            binary_conv_kernel #(
                .KERNEL_SIZE(KERNEL_SIZE)
            ) kernel_inst (
                .window_in(window_in),
                .weights(weights_flat[k*KERNEL_BITS +: KERNEL_BITS]),
                .conv_out(feature_out[k])
            );
        end
    endgenerate

    assign feature_valid = window_valid;
endmodule
```

实现要求：
- 必须复用 `binary_conv_kernel`
- 不重复实现 XNOR / popcount
- `feature_out[k]` 必须对应第 `k` 段权重
- 保持纯组合与单输入通道定位

- [ ] **Step 4: 运行仿真，确认基础场景通过**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/binary_conv_layer.v" "D:/Working/AI_in_verilog/tb/binary_conv_layer_tb.v" && vsim -c binary_conv_layer_tb -do "run -all; quit -f"
```

Expected:
- 输出 `PASS: binary_conv_layer basic behavior`
- 无 `FAIL:` 输出
- `feature_valid` 透传检查通过

- [ ] **Step 5: 记录最小可用实现**

若当前目录已初始化为 git 仓库，则执行：

```bash
git add "D:/Working/AI_in_verilog/binary_conv_layer.v" "D:/Working/AI_in_verilog/tb/binary_conv_layer_tb.v"
git commit -m "feat: implement binary conv layer"
```

若当前目录不是 git 仓库，则跳过提交，只在执行记录中注明“已完成 binary_conv_layer 最小可用实现”。

---

### Task 3: 补强切片顺序、参数化与 5x5 验证

**Files:**
- Modify: `D:/Working/AI_in_verilog/tb/binary_conv_layer_tb.v`
- Verify: `D:/Working/AI_in_verilog/binary_conv_layer.v`

- [ ] **Step 1: 增加显式切片顺序测试**

在 testbench 中加入一个专门用于验证 `weights_flat` 低位段/高位段映射的用例。要求：
- 第 0 段权重只让 `feature_out[0] = 1`
- 第 1 段权重只让 `feature_out[1] = 1`
- 其余位为 0
- 断言时明确检查位顺序，不只检查“有几个 1”

示例模式：

```verilog
window_in    = 9'b111111111;
window_valid = 1'b1;
weights_flat = {
    9'b000000000, // feature_out[3]
    9'b000000000, // feature_out[2]
    9'b111111111, // feature_out[1]
    9'b000000000  // feature_out[0]
};
#1;
if (feature_out !== 4'b0010) begin
    $display("FAIL: weights_flat slice ordering is incorrect, got %b", feature_out);
    $fatal(1);
end
```

- [ ] **Step 2: 增加非默认参数化测试实例**

在同一个 testbench 中新增第二个 DUT，验证非默认参数场景，例如：

```verilog
localparam NUM_KERNELS_ALT = 2;
```

并使用独立信号：

```verilog
reg  [NUM_KERNELS_ALT*WINDOW_WIDTH-1:0] weights_flat_alt;
reg                                     window_valid_alt;
wire [NUM_KERNELS_ALT-1:0]              feature_out_alt;
wire                                    feature_valid_alt;
```

至少验证：
- `NUM_KERNELS = 2` 时切片仍正确
- `feature_valid_alt` 仍透传 `window_valid_alt`

- [ ] **Step 3: 增加 `KERNEL_SIZE = 5` 测试实例**

在同一个 testbench 中新增第三个 DUT，显式覆盖规格要求的 `KERNEL_SIZE = 5` 场景。建议使用：

```verilog
localparam KERNEL_SIZE_5 = 5;
localparam NUM_KERNELS_5 = 2;
localparam WINDOW_WIDTH_5 = KERNEL_SIZE_5 * KERNEL_SIZE_5;
localparam WEIGHTS_WIDTH_5 = NUM_KERNELS_5 * WINDOW_WIDTH_5;

reg  [WINDOW_WIDTH_5-1:0]  window_in_5;
reg                        window_valid_5;
reg  [WEIGHTS_WIDTH_5-1:0] weights_flat_5;
wire [NUM_KERNELS_5-1:0]   feature_out_5;
wire                       feature_valid_5;
```

至少验证：
- `feature_out_5[0]` 对应 `weights_flat_5[24:0]`
- `feature_out_5[1]` 对应 `weights_flat_5[49:25]`
- `feature_valid_5 = window_valid_5`
- 至少一个 5x5 输出位在默认阈值 12 下输出 1
- 至少一个 5x5 输出位在默认阈值 12 下输出 0

- [ ] **Step 4: 运行完整模块级仿真**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/binary_conv_layer.v" "D:/Working/AI_in_verilog/tb/binary_conv_layer_tb.v" && vsim -c binary_conv_layer_tb -do "run -all; quit -f"
```

Expected:
- 所有断言通过
- 仅输出 PASS 类信息
- 无端口宽度、切片范围相关 warning
- 输出记录中至少包含 1 个 `KERNEL_SIZE = 5` 场景通过的检查

- [ ] **Step 5: 对照规格检查职责边界**

人工核对并记录：
- 是否仍为单输入通道层
- 是否仍为纯组合输出
- 是否未引入 ROM / `$readmemb`
- 是否未引入寄存器输出
- 是否未引入位置追踪
- 是否仍严格依赖 `binary_conv_kernel` 作为单核原语

- [ ] **Step 6: 记录验证增强结果**

若当前目录已初始化为 git 仓库，则执行：

```bash
git add "D:/Working/AI_in_verilog/binary_conv_layer.v" "D:/Working/AI_in_verilog/tb/binary_conv_layer_tb.v"
git commit -m "test: strengthen binary conv layer coverage"
```

若当前目录不是 git 仓库，则跳过提交，只在执行记录中注明“已完成 binary_conv_layer 切片顺序、参数化与 5x5 验证增强”。

---

## Done Criteria

该计划完成时，以下条件必须全部满足：
- `binary_conv_layer.v` 已存在并可编译
- 接口与规格一致，仅包含 `window_in`、`window_valid`、`weights_flat`、`feature_out`、`feature_valid`
- 通过 `generate` 并行复用 `binary_conv_kernel`
- `feature_out[k]` 与 `weights_flat` 第 `k` 段严格对应
- `feature_valid = window_valid`
- 保持 0-cycle latency 的纯组合输出
- 不引入 ROM、寄存器、多通道与位置信号
- ModelSim 模块级仿真通过
- testbench 覆盖基础行为、切片顺序、参数化场景与 `KERNEL_SIZE = 5` 场景
- 执行记录中明确包含至少 1 个 `KERNEL_SIZE = 5` 检查通过证据

## Notes for Executor

- 严格遵守规格文件，不要在本轮引入权重存储、输出寄存器或多通道卷积。
- `weights_flat` 的端序必须与规格一致：`k=0` 对应最低位段。
- `feature_out` 在 `feature_valid=0` 时可能仍有组合值，但不得被下游当作有效结果使用。
- 若后续需要更强时序收敛，应在下一版设计中讨论寄存器或流水线，而不是在本计划中提前加入。
