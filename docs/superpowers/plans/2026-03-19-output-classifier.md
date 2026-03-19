# Output Classifier Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 实现一个最小可复用的时序 `output_classifier`，对扁平化无符号类别分数执行 argmax，并在 `scores_valid` 对应输入事务后的下一拍输出 `digit_out` 与单拍 `result_valid`。

**Architecture:** 该模块采用“组合 argmax + 时序输出寄存器”的两段式结构：组合逻辑遍历 `scores_flat[k*SCORE_WIDTH +: SCORE_WIDTH]` 找到最大分数及其最小索引；时序逻辑在 `posedge clk` 上对 `scores_valid` 对应输入事务进行结果寄存。实现必须保持无符号比较、tie-break 取最小索引、1 拍延迟输出和单拍 `result_valid` 语义，不引入 top-k、调试分数输出或 ready/backpressure。

**Tech Stack:** Verilog HDL, ModelSim/QuestaSim, 时序逻辑, 参数化扁平总线切片, TDD

---

## File Structure

### Files to Create
- `D:/Working/AI_in_verilog/output_classifier.v`
  - `output_classifier` 最小时序实现
  - 负责扁平分数切片、组合 argmax、tie-break 最小索引规则、`digit_out` / `result_valid` 寄存输出
- `D:/Working/AI_in_verilog/tb/output_classifier_tb.v`
  - `output_classifier` 模块级 testbench
  - 验证 argmax、tie-break、位段映射、1 拍 valid 时序、连续有效输入与 reset 语义
- `D:/Working/AI_in_verilog/tb/output_classifier_invalid_params_tb.v`
  - 非法参数配置检查用例
  - 用于验证 `NUM_CLASSES < 2` 或其它非法参数不会静默通过

### Files to Reference
- `D:/Working/AI_in_verilog/docs/superpowers/specs/2026-03-19-output-classifier-design.md`
  - 当前实现必须严格遵循的规格
- `D:/Working/AI_in_verilog/tb/binary_conv_layer_tb.v`
  - 参考当前项目 testbench 风格与断言写法
- `D:/Working/AI_in_verilog/tb/pooling_layer_tb.v`
  - 参考当前项目时序类 testbench 的 valid 脉冲检查方式

### Required Directories
- `D:/Working/AI_in_verilog/tb`
  - 若不存在，执行前先创建
  - 建议在项目根目录 `D:/Working/AI_in_verilog` 下执行：

```bash
mkdir -p "D:/Working/AI_in_verilog/tb"
```

### Responsibility Boundaries
- `output_classifier.v`
  - 只负责无符号 argmax 分类
  - 只输出类别索引和 `result_valid`
  - 不负责分数生成、最大分数透出、top-k、signed 扩展、ready/backpressure
- `tb/output_classifier_tb.v`
  - 只负责模块级功能与时序语义验证
  - 本轮不承担与 `fully_connected_layer` 的联测

---

### Task 1: 建立 failing test 并锁定接口、切片映射与 1 拍 valid 语义

**Files:**
- Create: `D:/Working/AI_in_verilog/tb/output_classifier_tb.v`
- Create (after first red test): `D:/Working/AI_in_verilog/output_classifier.v`
- Reference: `D:/Working/AI_in_verilog/docs/superpowers/specs/2026-03-19-output-classifier-design.md`

- [ ] **Step 1: 编写最小 failing testbench，锁定默认参数基础场景**

```verilog
`timescale 1ns/1ps

module output_classifier_tb;
    localparam NUM_CLASSES = 10;
    localparam SCORE_WIDTH = 16;

    reg                                 clk;
    reg                                 rst_n;
    reg  [NUM_CLASSES*SCORE_WIDTH-1:0]  scores_flat;
    reg                                 scores_valid;
    wire [$clog2(NUM_CLASSES)-1:0]      digit_out;
    wire                                result_valid;

    output_classifier #(
        .NUM_CLASSES(NUM_CLASSES),
        .SCORE_WIDTH(SCORE_WIDTH)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .scores_flat(scores_flat),
        .scores_valid(scores_valid),
        .digit_out(digit_out),
        .result_valid(result_valid)
    );

    always #5 clk = ~clk;

    initial begin
        clk          = 1'b0;
        rst_n        = 1'b0;
        scores_flat  = {(NUM_CLASSES*SCORE_WIDTH){1'b0}};
        scores_valid = 1'b0;

        repeat (2) @(posedge clk);
        rst_n = 1'b1;

        // class2 should win: [0]=3, [1]=7, [2]=15, [3]=2, remaining classes=0
        scores_flat = {
            16'd0, 16'd0, 16'd0, 16'd0, 16'd0,
            16'd0, 16'd2, 16'd15, 16'd7, 16'd3
        };
        scores_valid = 1'b1;
        @(posedge clk);
        #1;

        if (result_valid !== 1'b0) begin
            $fatal(1, "result_valid must not assert in the same cycle as scores_valid");
        end

        scores_valid = 1'b0;
        @(posedge clk);
        #1;

        if (result_valid !== 1'b1) begin
            $fatal(1, "result_valid should assert one cycle after a valid input");
        end
        if (digit_out !== 4'd2) begin
            $fatal(1, "expected digit_out=2, got %0d", digit_out);
        end

        @(posedge clk);
        #1;
        if (result_valid !== 1'b0) begin
            $fatal(1, "result_valid should return to 0 after one pulse");
        end

        $display("PASS: output_classifier basic behavior");
        $finish;
    end
endmodule
```

说明：
- 该测试先锁定接口、默认参数、基础 argmax 行为和 1 拍 valid 延迟
- 同时通过扁平总线构造初步锁定 `scores_flat` 的位段映射方向
- Task 1 采用两段红灯路径：先只建立 testbench，接受“缺模块导致编译失败”；再补最小骨架，把红灯收敛为“编译通过但行为失败”

- [ ] **Step 2: 运行仿真，确认当前失败**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/output_classifier.v" "D:/Working/AI_in_verilog/tb/output_classifier_tb.v" && vsim -c output_classifier_tb -do "run -all; quit -f"
```

Expected:
- 若 `output_classifier.v` 不存在或接口未定义，编译失败
- 或存在占位实现时，testbench 断言失败
- 不要求固定失败形式，但必须处于红灯状态

- [ ] **Step 3: 写最小接口骨架**

```verilog
module output_classifier #(
    parameter NUM_CLASSES = 10,
    parameter SCORE_WIDTH = 16
)(
    input  wire                               clk,
    input  wire                               rst_n,
    input  wire [NUM_CLASSES*SCORE_WIDTH-1:0] scores_flat,
    input  wire                               scores_valid,
    output reg  [$clog2(NUM_CLASSES)-1:0]     digit_out,
    output reg                                result_valid
);
    always @(*) begin
        digit_out    = {$clog2(NUM_CLASSES){1'b0}};
        result_valid = 1'b0;
    end
endmodule
```

说明：
- 这里只是临时骨架，用于把状态从“缺文件/缺接口”收敛到“行为失败”
- 下一任务会改成正确的时序实现

- [ ] **Step 4: 重新运行仿真，确认从“缺实现”变成“行为失败”**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/output_classifier.v" "D:/Working/AI_in_verilog/tb/output_classifier_tb.v" && vsim -c output_classifier_tb -do "run -all; quit -f"
```

Expected:
- 编译通过
- 测试在 `result_valid` 或 `digit_out` 断言处失败
- 说明 failing baseline 已锁定为功能红灯，而非接口红灯

- [ ] **Step 5: 记录当前 failing 基线**

若当前目录已初始化为 git 仓库，则执行：

```bash
git add "D:/Working/AI_in_verilog/output_classifier.v" "D:/Working/AI_in_verilog/tb/output_classifier_tb.v"
git commit -m "test: add output classifier failing test"
```

若当前目录不是 git 仓库，则跳过提交，只在执行记录中注明“已完成 output_classifier failing 基线建立”。

---

### Task 2: 实现最小 argmax 时序输出逻辑

**Files:**
- Modify: `D:/Working/AI_in_verilog/output_classifier.v`
- Test: `D:/Working/AI_in_verilog/tb/output_classifier_tb.v`
- Reference: `D:/Working/AI_in_verilog/docs/superpowers/specs/2026-03-19-output-classifier-design.md`

- [ ] **Step 1: 先在 testbench 中锁定 tie-break 和切片顺序语义**

在 `tb/output_classifier_tb.v` 中增加两个专项场景：

1. **Tie-break 场景**
```verilog
// class 2 == class 5 == 20, expect class 2
scores_flat = {
    16'd0, 16'd0, 16'd0, 16'd0, 16'd20,
    16'd0, 16'd0, 16'd20, 16'd0, 16'd0
};
```
要求断言输出为 `digit_out == 4'd2`。

2. **切片顺序场景**
```verilog
// Only class 0 has the largest score
scores_flat = {
    16'd0, 16'd0, 16'd0, 16'd0, 16'd0,
    16'd0, 16'd0, 16'd0, 16'd0, 16'd31
};
```
要求断言输出为 `digit_out == 4'd0`，从而明确最低位段对应 class 0。

目标：先把 tie-break 最小索引规则与位段映射锁定，再写 RTL。

- [ ] **Step 2: 运行仿真，确认新增约束当前仍失败**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/output_classifier.v" "D:/Working/AI_in_verilog/tb/output_classifier_tb.v" && vsim -c output_classifier_tb -do "run -all; quit -f"
```

Expected:
- 当前占位实现仍无法通过 tie-break / 切片 / valid 时序断言
- 保持红灯状态

- [ ] **Step 3: 写最小可通过的时序实现**

```verilog
module output_classifier #(
    parameter NUM_CLASSES = 10,
    parameter SCORE_WIDTH = 16
)(
    input  wire                               clk,
    input  wire                               rst_n,
    input  wire [NUM_CLASSES*SCORE_WIDTH-1:0] scores_flat,
    input  wire                               scores_valid,
    output reg  [$clog2(NUM_CLASSES)-1:0]     digit_out,
    output reg                                result_valid
);
    localparam integer CLASS_IDX_W = $clog2(NUM_CLASSES);

    integer i;
    reg [SCORE_WIDTH-1:0]                 best_score;
    reg [CLASS_IDX_W-1:0]                 best_index;

    always @(*) begin
        best_score = scores_flat[SCORE_WIDTH-1:0];
        best_index = {CLASS_IDX_W{1'b0}};
        for (i = 1; i < NUM_CLASSES; i = i + 1) begin
            if (scores_flat[i*SCORE_WIDTH +: SCORE_WIDTH] > best_score) begin
                best_score = scores_flat[i*SCORE_WIDTH +: SCORE_WIDTH];
                best_index = i[CLASS_IDX_W-1:0];
            end
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            digit_out    <= {CLASS_IDX_W{1'b0}};
            result_valid <= 1'b0;
        end else begin
            result_valid <= scores_valid;
            if (scores_valid) begin
                digit_out <= best_index;
            end
        end
    end
endmodule
```

实现要求：
- 必须保持时序模块属性，使用异步低有效复位
- 当前轮只做无符号比较
- 比较条件必须使用 `>`，确保 tie-break 取最小索引
- `scores_flat[k*SCORE_WIDTH +: SCORE_WIDTH]` 必须对应 `class k`
- `result_valid` 必须是一拍延迟后的一拍脉冲，不得提前
- 不引入 `max_score_out`、top-k、signed 支持或 ready/backpressure

- [ ] **Step 4: 运行仿真，确认基础 / tie-break / 切片顺序场景通过**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/output_classifier.v" "D:/Working/AI_in_verilog/tb/output_classifier_tb.v" && vsim -c output_classifier_tb -do "run -all; quit -f"
```

Expected:
- 输出 `PASS: output_classifier basic behavior`
- tie-break 场景通过
- 切片顺序场景通过
- 无 `$fatal` 触发

- [ ] **Step 5: 记录最小可用实现**

若当前目录已初始化为 git 仓库，则执行：

```bash
git add "D:/Working/AI_in_verilog/output_classifier.v" "D:/Working/AI_in_verilog/tb/output_classifier_tb.v"
git commit -m "feat: implement output classifier"
```

若当前目录不是 git 仓库，则跳过提交，只在执行记录中注明“已完成 output_classifier 最小可用实现”。

---

### Task 3: 补强 back-to-back、reset 与边界覆盖

**Files:**
- Modify: `D:/Working/AI_in_verilog/tb/output_classifier_tb.v`
- Verify: `D:/Working/AI_in_verilog/output_classifier.v`
- Reference: `D:/Working/AI_in_verilog/docs/superpowers/specs/2026-03-19-output-classifier-design.md`

- [ ] **Step 1: 增加全部类别分数相等场景**

在 testbench 中加入一个专项用例，例如所有类别都为 `16'd9`：

```verilog
scores_flat = {
    16'd9, 16'd9, 16'd9, 16'd9, 16'd9,
    16'd9, 16'd9, 16'd9, 16'd9, 16'd9
};
```

要求断言：
- 输出必须为 `digit_out == 4'd0`
- 以显式验证“全部相等时取最小索引”

- [ ] **Step 2: 增加首尾索引并列最大场景**

在 testbench 中增加：
- `class 0 == class 9 == 25`
- 其余类别更小

要求断言：
- 输出必须为 `digit_out == 4'd0`
- 显式锁定“首尾并列时仍取最小索引”

- [ ] **Step 3: 增加 back-to-back valid 场景**

在 testbench 中新增连续两拍或三拍 `scores_valid=1` 的输入事务，例如：

```verilog
// txn A -> expect class 3
// txn B -> expect class 7
// txn C -> expect class 1
```

要求显式验证：
- 第 N 拍输入事务对应第 N+1 拍输出事务
- 当连续输入多拍有效时，`result_valid` 也连续多拍为 1
- 每一拍 `digit_out` 都与前一拍输入一一对应

- [ ] **Step 4: 增加 reset 场景**

在 testbench 中增加中途复位用例，并至少锁定以下两类边界：
- **场景 A：输入事务已采样，但结果尚未输出时复位**
  - 先送入一个 `scores_valid=1` 的输入事务
  - 在其预期输出拍到来前拉低 `rst_n`
  - 必须断言该旧事务的结果**不得**在复位后冒出
- **场景 B：复位释放后重新开始新事务**
  - 释放复位后重新送入新输入事务
  - 必须断言首个有效输出只对应复位后的新事务，而不混入复位前状态

还必须验证：
- `rst_n=0` 期间 `result_valid==0`
- 复位后 `digit_out` 回到 0

示例断言：
```verilog
if (result_valid !== 1'b0) begin
    $fatal(1, "result_valid must stay 0 during reset");
end
if (digit_out !== 0) begin
    $fatal(1, "digit_out should reset to 0");
end
```

- [ ] **Step 5: 增加非默认参数实例**

在同一个 testbench 中新增第二个 DUT，例如：

```verilog
localparam NUM_CLASSES_P = 6;
localparam SCORE_WIDTH_P = 8;
```

使用独立信号：

```verilog
reg  [NUM_CLASSES_P*SCORE_WIDTH_P-1:0] scores_flat_p;
reg                                     scores_valid_p;
wire [$clog2(NUM_CLASSES_P)-1:0]        digit_out_p;
wire                                    result_valid_p;
```

至少验证：
- 非默认类别数与分数宽度下仍可正确 argmax
- `digit_out_p` 位宽与数值行为正确
- `result_valid_p` 仍保持 1 拍延迟语义

- [ ] **Step 5.5: 增加非法参数配置检查**

新增一个单独的负向检查文件，例如：
- `D:/Working/AI_in_verilog/tb/output_classifier_invalid_params_tb.v`

至少覆盖：
- `NUM_CLASSES = 1`
- `SCORE_WIDTH = 0`（若工具/语法不便直接写 0 宽端口，可退而检查文档中约定的最小非法替代写法，核心目标是验证 RTL 不会静默通过非法参数）

要求：
- 非法参数配置必须在仿真/展开阶段报错，而不是静默编译通过
- 执行记录中必须明确保留失败证据

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/output_classifier.v" "D:/Working/AI_in_verilog/tb/output_classifier_invalid_params_tb.v"
```

Expected:
- 对非法参数场景，编译/展开失败，或由 RTL 内显式检查触发报错
- 不允许“编译通过且静默运行”

- [ ] **Step 6: 运行完整模块级仿真**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/output_classifier.v" "D:/Working/AI_in_verilog/tb/output_classifier_tb.v" && vsim -c output_classifier_tb -do "run -all; quit -f"
```

Expected:
- 所有断言通过
- 仅输出 PASS 类信息
- 无位宽不匹配、切片范围或参数相关 warning
- 输出记录中至少包含：
  - 基础场景通过
  - tie-break 边界场景通过
  - back-to-back 场景通过
  - reset 场景通过
  - 非默认参数场景通过

- [ ] **Step 7: 对照规格核对职责边界**

人工核对并记录：
- 是否仍然只做无符号 argmax 分类
- 是否仍保持 tie-break 取最小索引
- 是否仍为时序模块、下一拍输出
- 是否未引入 top-k
- 是否未引入最大分数输出
- 是否未引入 signed 扩展
- 是否未引入 ready/backpressure

- [ ] **Step 8: 记录验证增强结果**

若当前目录已初始化为 git 仓库，则执行：

```bash
git add "D:/Working/AI_in_verilog/output_classifier.v" "D:/Working/AI_in_verilog/tb/output_classifier_tb.v" "D:/Working/AI_in_verilog/tb/output_classifier_invalid_params_tb.v"
git commit -m "test: strengthen output classifier coverage"
```

若当前目录不是 git 仓库，则跳过提交，只在执行记录中注明“已完成 output_classifier back-to-back、reset、边界与参数化验证增强”。

---

## Done Criteria

该计划完成时，以下条件必须全部满足：
- `output_classifier.v` 已存在并可编译
- 接口与规格一致，仅包含 `clk`、`rst_n`、`scores_flat`、`scores_valid`、`digit_out`、`result_valid`
- 模块为时序实现，使用异步低有效复位
- `scores_flat[k*SCORE_WIDTH +: SCORE_WIDTH]` 严格对应 `class k`
- 分数按无符号比较
- argmax 行为正确
- tie-break 明确为并列最大取最小索引
- `scores_valid` 对应事务在下一拍输出结果
- `result_valid` 为单拍有效，且 back-to-back 输入时保持一一对应连续输出
- reset 时清零输出并阻断旧事务残留
- 非法参数配置（至少 `NUM_CLASSES < 2`，以及 `SCORE_WIDTH` 非法配置）不会静默通过，必须在仿真/展开阶段报错
- 不引入 top-k、最大分数输出、signed 扩展、ready/backpressure
- ModelSim 模块级仿真通过
- testbench 覆盖基础场景、切片映射、tie-break、全相等、首尾并列、back-to-back、reset、非默认参数场景

## Notes for Executor

- 严格遵守规格文件，不要把最小分类器扩展成更复杂的分类后处理模块。
- `scores_flat` 端序必须与规格一致：`class 0` 对应最低位段。
- tie-break 语义依赖严格大于 `>`，不要误写成 `>=`。
- `scores_valid` 是输入事务的采样条件；testbench 必须验证连续输入事务与连续输出事务的一一对应关系。
- 若实现中需要参数位宽，请优先使用显式 `localparam` 与 `$clog2`，避免依赖不透明整数宽度。
- 对非法参数必须显式防呆，不允许静默通过；至少覆盖 `NUM_CLASSES < 2`，并结合工具能力处理 `SCORE_WIDTH` 非法场景。
- 若后续需要 signed score 或 `max_score_out`，应在下一版规格中单独讨论，不要在本计划中提前加入。
