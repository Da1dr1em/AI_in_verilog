# Binary Conv Kernel Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 实现一个纯组合、单输入通道的 `binary_conv_kernel` 模块，完成 XNOR、popcount 与阈值比较，并通过最小化模块级仿真验证其位序、阈值与输出行为。

**Architecture:** 该实现保持 `binary_conv_kernel` 为纯组合基础原语，不引入时钟、复位或握手信号。测试采用独立 testbench 驱动固定输入向量，在 ModelSim 中验证匹配位数与二值输出规则，确保后续 `binary_conv_layer` 可以直接复用该模块。

**Tech Stack:** Verilog HDL, ModelSim/QuestaSim, 纯组合逻辑, TDD

---

## File Structure

### Files to Create
- `D:/Working/AI_in_verilog/tb/binary_conv_kernel_tb.v`
  - `binary_conv_kernel` 的最小模块级测试台
  - 覆盖 3×3 位序、阈值比较和全匹配/全不匹配场景

### Required Directories
- `D:/Working/AI_in_verilog/tb`
  - 若不存在，执行计划前先创建

### Files to Modify
- `D:/Working/AI_in_verilog/binary_conv_kernel.v`
  - 实现参数化纯组合单核卷积原语

### Files to Reference
- `D:/Working/AI_in_verilog/docs/superpowers/specs/2026-03-18-binary-conv-kernel-design.md`
  - 当前实现必须遵循的设计规格
- `D:/Working/AI_in_verilog/input_buffer.v`
  - 对齐窗口展平位序约定

---

### Task 1: 搭建 failing test 并锁定接口

**Files:**
- Create: `D:/Working/AI_in_verilog/tb/binary_conv_kernel_tb.v`
- Modify: `D:/Working/AI_in_verilog/binary_conv_kernel.v`
- Reference: `D:/Working/AI_in_verilog/docs/superpowers/specs/2026-03-18-binary-conv-kernel-design.md`

- [ ] **Step 1: 编写最小 failing testbench**

```verilog
`timescale 1ns/1ps

module binary_conv_kernel_tb;
    localparam KERNEL_SIZE = 3;
    localparam WIDTH = KERNEL_SIZE * KERNEL_SIZE;

    reg  [WIDTH-1:0] window_in;
    reg  [WIDTH-1:0] weights;
    wire             conv_out;

    binary_conv_kernel #(
        .KERNEL_SIZE(KERNEL_SIZE),
        .THRESHOLD(4)
    ) dut (
        .window_in(window_in),
        .weights(weights),
        .conv_out(conv_out)
    );

    initial begin
        window_in = 9'b101_010_111;
        weights   = 9'b101_010_111;
        #1;
        if (conv_out !== 1'b1) begin
            $display("FAIL: full match should assert conv_out");
            $finish;
        end

        window_in = 9'b101_010_111;
        weights   = 9'b010_101_000;
        #1;
        if (conv_out !== 1'b0) begin
            $display("FAIL: low match count should deassert conv_out");
            $finish;
        end

        $display("PASS: binary_conv_kernel basic behavior");
        $finish;
    end
endmodule
```

- [ ] **Step 2: 运行仿真，确认当前失败**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/tb/binary_conv_kernel_tb.v" && vsim -c binary_conv_kernel_tb -do "run -all; quit -f"
```

Expected:
- 若 `binary_conv_kernel.v` 仍为空或未实现，编译失败或链接失败
- 或编译通过但行为检查失败
- 不要求固定失败形式，但必须处于“红灯”状态

- [ ] **Step 3: 仅写入最小接口骨架**

```verilog
module binary_conv_kernel #(
    parameter KERNEL_SIZE = 5,
    parameter THRESHOLD   = (KERNEL_SIZE * KERNEL_SIZE) / 2
)(
    input  wire [KERNEL_SIZE*KERNEL_SIZE-1:0] window_in,
    input  wire [KERNEL_SIZE*KERNEL_SIZE-1:0] weights,
    output wire                               conv_out
);

    assign conv_out = 1'b0;

endmodule
```

- [ ] **Step 4: 重新运行仿真，确认从“编译失败”变成“行为失败”**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/tb/binary_conv_kernel_tb.v" && vsim -c binary_conv_kernel_tb -do "run -all; quit -f"
```

Expected:
- 编译通过
- 仿真输出 `FAIL: full match should assert conv_out`

- [ ] **Step 5: 记录当前基线**

若当前目录已初始化为 git 仓库，则执行：

```bash
git add "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/tb/binary_conv_kernel_tb.v"
git commit -m "test: add binary conv kernel failing test"
```

若当前目录不是 git 仓库，则跳过提交，只在执行记录中注明“已完成 failing test 基线建立”。

---

### Task 2: 实现最小可通过逻辑

**Files:**
- Modify: `D:/Working/AI_in_verilog/binary_conv_kernel.v`
- Test: `D:/Working/AI_in_verilog/tb/binary_conv_kernel_tb.v`

- [ ] **Step 1: 在 testbench 中补充阈值边界用例**

```verilog
// 恰好 4 位匹配，验证使用的是 > 而不是 >=
window_in = 9'b000_011_111;
weights   = 9'b000_111_001;
#1;
if (conv_out !== 1'b0) begin
    $display("FAIL: equal threshold should deassert conv_out");
    $finish;
end
```

目标：锁定规格中的 `match_count > THRESHOLD` 规则，而不是 `>=`。

- [ ] **Step 2: 运行仿真，确认新用例也失败**

Run:

```bash
vlog "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/tb/binary_conv_kernel_tb.v" && vsim -c binary_conv_kernel_tb -do "run -all; quit -f"
```

Expected:
- 仍然在功能检查处失败

- [ ] **Step 3: 写最小实现代码**

```verilog
module binary_conv_kernel #(
    parameter KERNEL_SIZE = 5,
    parameter THRESHOLD   = (KERNEL_SIZE * KERNEL_SIZE) / 2
)(
    input  wire [KERNEL_SIZE*KERNEL_SIZE-1:0] window_in,
    input  wire [KERNEL_SIZE*KERNEL_SIZE-1:0] weights,
    output wire                               conv_out
);
    localparam WINDOW_WIDTH = KERNEL_SIZE * KERNEL_SIZE;
    localparam COUNT_WIDTH  = KERNEL_SIZE + 1;

    wire [WINDOW_WIDTH-1:0] xnor_result;
    reg  [COUNT_WIDTH-1:0]  match_count;
    integer i;

    assign xnor_result = window_in ~^ weights;

    always @(*) begin
        match_count = {COUNT_WIDTH{1'b0}};
        for (i = 0; i < WINDOW_WIDTH; i = i + 1)
            match_count = match_count + xnor_result[i];
    end

    assign conv_out = (match_count > THRESHOLD);
endmodule
```

实现要求：
- 保持纯组合
- 不引入 `clk/rst_n/valid`
- 不增加 `score_out`
- 与规格里的 `{0,1}` 匹配计数语义一致

- [ ] **Step 4: 运行仿真，确认全部通过**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/tb/binary_conv_kernel_tb.v" && vsim -c binary_conv_kernel_tb -do "run -all; quit -f"
```

Expected:
- 输出 `PASS: binary_conv_kernel basic behavior`
- 无 `FAIL:` 输出

- [ ] **Step 5: 记录最小可用实现**

若当前目录已初始化为 git 仓库，则执行：

```bash
git add "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/tb/binary_conv_kernel_tb.v"
git commit -m "feat: implement binary conv kernel"
```

若当前目录不是 git 仓库，则跳过提交，只在执行记录中注明“已完成最小可用实现”。

---

### Task 3: 补强位序与参数化验证

**Files:**
- Modify: `D:/Working/AI_in_verilog/tb/binary_conv_kernel_tb.v`
- Verify: `D:/Working/AI_in_verilog/binary_conv_kernel.v`

- [ ] **Step 1: 增加位序对齐测试用例**

在 testbench 中加入两个专门用于验证 row-major 位序的用例，要求注释明确：

```verilog
// row-major: bit[0]=左上, bit[1]=上中, ..., bit[8]=右下
// 单点匹配用例：bit[0] 置 1，对应左上
window_in = 9'b000_000_001;
weights   = 9'b000_000_001;
#1;
if (conv_out !== 1'b0) begin
    $display("FAIL: single top-left match should remain below threshold");
    $finish;
end

// 非对称多点匹配：用于排除镜像、转置、列优先等误实现
window_in = 9'b101_010_001;
weights   = 9'b101_010_001;
#1;
if (conv_out !== 1'b1) begin
    $display("FAIL: row-major asymmetric pattern should match");
    $finish;
end
```

并再增加一组“故意镜像后不应等价”的向量，确保测试不仅覆盖单点，还能排除错误位序解释。

- [ ] **Step 2: 增加 5×5 参数实例测试**

在同一个 testbench 中新增第二个 DUT，使用独立信号，避免与 3×3 激励互相干扰：

```verilog
localparam KERNEL_SIZE_5 = 5;
localparam WIDTH_5 = 25;

reg  [WIDTH_5-1:0] window_in_5;
reg  [WIDTH_5-1:0] weights_5;
wire               conv_out_5;

binary_conv_kernel #(
    .KERNEL_SIZE(KERNEL_SIZE_5),
    .THRESHOLD(12)
) dut_5x5 (
    .window_in(window_in_5),
    .weights(weights_5),
    .conv_out(conv_out_5)
);
```

至少验证：
- 全匹配时输出 1
- 低匹配数时输出 0
- 恰等于阈值时输出 0
- 5×5 检查放在 3×3 检查之后执行，并共用统一 PASS/FAIL 退出路径

- [ ] **Step 3: 运行完整模块级仿真**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/tb/binary_conv_kernel_tb.v" && vsim -c binary_conv_kernel_tb -do "run -all; quit -f"
```

Expected:
- 所有检查通过
- 结束时只出现 PASS/INFO 类输出
- 无编译 warning 中与端口宽度、参数位宽相关的异常

- [ ] **Step 4: 检查代码与规格一致性**

人工核对并记录：
- 接口是否仍为单通道纯组合原语
- 是否没有引入多余端口
- 是否仍采用 `match_count > THRESHOLD`
- testbench 是否明确覆盖以下可观测规则：
  - full match
  - low match
  - equal threshold
  - row-major ordering
  - KERNEL_SIZE=5
- 是否与 `docs/superpowers/specs/2026-03-18-binary-conv-kernel-design.md` 一致

- [ ] **Step 5: 记录验证增强结果**

若当前目录已初始化为 git 仓库，则执行：

```bash
git add "D:/Working/AI_in_verilog/binary_conv_kernel.v" "D:/Working/AI_in_verilog/tb/binary_conv_kernel_tb.v"
git commit -m "test: strengthen binary conv kernel coverage"
```

若当前目录不是 git 仓库，则跳过提交，只在执行记录中注明“已完成位序与参数化验证增强”。

---

## Done Criteria

该计划完成时，以下条件必须全部满足：
- `binary_conv_kernel.v` 不再为空，且实现为纯组合模块
- 接口与规格一致，仅包含 `window_in`、`weights`、`conv_out`
- 支持 `KERNEL_SIZE=3` 与 `KERNEL_SIZE=5`
- 二值语义固定为 `{0,1}` 匹配计数
- 比较规则固定为 `match_count > THRESHOLD`
- ModelSim 命令可重复执行并完成编译与仿真
- 存在最小 testbench，覆盖基础功能、阈值边界、row-major 位序和参数化场景
- 验证记录中明确说明当前目录若非 git 仓库，则提交步骤已按计划跳过

## Notes for Executor

- 严格遵守规格文件，不要在本轮引入 `score_out`、流水线寄存器或 `valid` 信号。
- `window_valid` 的传播与无效周期屏蔽属于后续 `binary_conv_layer` 的职责，不在本轮实现。
- 若仿真工具对某些 SystemVerilog 语法支持不一致，优先使用更保守的 Verilog 写法，避免无关复杂度。
