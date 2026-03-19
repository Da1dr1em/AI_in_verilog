# Fully Connected Layer Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 实现一个最小可复用的时序 `fully_connected_layer`，对整帧二值特征向量与外部二值权重执行 `XNOR + popcount + bias` 计分，并在固定延迟后一次性输出所有类别分数与单拍 `scores_valid`。

**Architecture:** 该模块采用“输入锁存 + 逐类别时序计算 + 单拍结果提交”的三段式结构：空闲态采样 `features_flat`，运行态每拍完成一个类别的 `XNOR + popcount + bias`，输出态统一提交 `scores_flat` 并拉高 `scores_valid`。实现必须保持扁平总线切片语义、固定事务延迟 `NUM_CLASSES + 1` 拍、忙碌期忽略新输入和异步低有效复位语义，不引入 ROM、`$readmemb`、ready/backpressure、流式分数输出或 argmax。

**Tech Stack:** Verilog HDL, ModelSim/QuestaSim, 参数化时序逻辑, 扁平总线切片, XNOR/popcount, TDD

---

## File Structure

### Files to Create
- `D:/Working/AI_in_verilog/fully_connected_layer.v`
  - `fully_connected_layer` 最小时序实现
  - 负责输入锁存、逐类别 `XNOR + popcount + bias` 计分、结果缓存与 `scores_flat` / `scores_valid` 输出
- `D:/Working/AI_in_verilog/tb/fully_connected_layer_tb.v`
  - `fully_connected_layer` 模块级 testbench
  - 验证基础计分、位段切片、固定延迟、忙碌期忽略输入、reset 与非默认参数
- `D:/Working/AI_in_verilog/tb/fully_connected_layer_invalid_params_tb.v`
  - 非法参数配置负向检查
  - 用于验证 `INPUT_SIZE < 1`、`NUM_CLASSES < 2`、`ACC_WIDTH` 过小不会静默通过

### Files to Reference
- `D:/Working/AI_in_verilog/docs/superpowers/specs/2026-03-19-fully-connected-layer-design.md`
  - 当前实现必须严格遵循的规格
- `D:/Working/AI_in_verilog/output_classifier.v`
  - 参考当前项目时序类输出风格与扁平总线接口风格
- `D:/Working/AI_in_verilog/tb/output_classifier_tb.v`
  - 参考当前项目时序 testbench 的断言结构与 valid 脉冲检查方式
- `D:/Working/AI_in_verilog/tb/pooling_layer_tb.v`
  - 参考 reset / 时序场景测试风格

### Required Directories
- `D:/Working/AI_in_verilog/tb`
  - 若不存在，执行前先创建
  - 建议在项目根目录 `D:/Working/AI_in_verilog` 下执行：

```bash
mkdir -p "D:/Working/AI_in_verilog/tb"
```

### Responsibility Boundaries
- `fully_connected_layer.v`
  - 只负责把一帧输入特征、每类权重与偏置转换成类别分数
  - 只输出 `scores_flat` 与 `scores_valid`
  - 不负责 ROM、权重加载、argmax、top-k、最大分数单独输出、ready/backpressure 或输入排队
- `tb/fully_connected_layer_tb.v`
  - 只负责模块级功能与事务时序验证
  - 本轮不承担与 `output_classifier` 的联测
- `tb/fully_connected_layer_invalid_params_tb.v`
  - 只负责验证参数防呆是否拒绝静默通过

---

### Task 1: 建立 failing test 并锁定接口、切片映射与固定延迟语义

**Files:**
- Create: `D:/Working/AI_in_verilog/tb/fully_connected_layer_tb.v`
- Create (after first red test): `D:/Working/AI_in_verilog/fully_connected_layer.v`
- Reference: `D:/Working/AI_in_verilog/docs/superpowers/specs/2026-03-19-fully-connected-layer-design.md`

- [ ] **Step 1: 编写最小 failing testbench，锁定默认参数基础场景**

```verilog
`timescale 1ns/1ps

module fully_connected_layer_tb;
    localparam INPUT_SIZE  = 4;
    localparam NUM_CLASSES = 3;
    localparam ACC_WIDTH   = 4;
    localparam SCORE_LATENCY = NUM_CLASSES + 1;

    reg                              clk;
    reg                              rst_n;
    reg  [INPUT_SIZE-1:0]            features_flat;
    reg                              features_valid;
    reg  [NUM_CLASSES*INPUT_SIZE-1:0] weights_flat;
    reg  [NUM_CLASSES*ACC_WIDTH-1:0]  bias_flat;
    wire [NUM_CLASSES*ACC_WIDTH-1:0]  scores_flat;
    wire                             scores_valid;

    fully_connected_layer #(
        .INPUT_SIZE(INPUT_SIZE),
        .NUM_CLASSES(NUM_CLASSES),
        .ACC_WIDTH(ACC_WIDTH)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .features_flat(features_flat),
        .features_valid(features_valid),
        .weights_flat(weights_flat),
        .bias_flat(bias_flat),
        .scores_flat(scores_flat),
        .scores_valid(scores_valid)
    );

    always #5 clk = ~clk;

    initial begin
        clk            = 1'b0;
        rst_n          = 1'b0;
        features_flat  = {INPUT_SIZE{1'b0}};
        features_valid = 1'b0;
        weights_flat   = {4'b0000, 4'b1100, 4'b1010};
        bias_flat      = {4'd2, 4'd1, 4'd0};

        repeat (2) @(posedge clk);
        rst_n = 1'b1;

        // features = 1010
        // class0 weights = 1010 => popcount=4, score=4
        // class1 weights = 1100 => match_bits=1001 => popcount=2, score=3
        // class2 weights = 0000 => match_bits=0101 => popcount=2, score=4
        features_flat  = 4'b1010;
        features_valid = 1'b1;
        @(posedge clk);
        #1;

        if (scores_valid !== 1'b0) begin
            $fatal(1, "scores_valid must not assert in the input sample cycle");
        end

        features_valid = 1'b0;
        repeat (SCORE_LATENCY-1) begin
            @(posedge clk);
            #1;
            if (scores_valid !== 1'b0) begin
                $fatal(1, "scores_valid asserted too early before fixed latency expires");
            end
        end

        @(posedge clk);
        #1;
        if (scores_valid !== 1'b1) begin
            $fatal(1, "scores_valid should assert exactly after fixed latency");
        end
        if (scores_flat[ACC_WIDTH-1:0] !== 4'd4) begin
            $fatal(1, "expected class0 score=4, got %0d", scores_flat[ACC_WIDTH-1:0]);
        end
        if (scores_flat[2*ACC_WIDTH-1:ACC_WIDTH] !== 4'd3) begin
            $fatal(1, "expected class1 score=3, got %0d", scores_flat[2*ACC_WIDTH-1:ACC_WIDTH]);
        end
        if (scores_flat[3*ACC_WIDTH-1:2*ACC_WIDTH] !== 4'd4) begin
            $fatal(1, "expected class2 score=4, got %0d", scores_flat[3*ACC_WIDTH-1:2*ACC_WIDTH]);
        end

        @(posedge clk);
        #1;
        if (scores_valid !== 1'b0) begin
            $fatal(1, "scores_valid should return to 0 after one pulse");
        end

        $display("PASS: fully_connected_layer basic behavior");
        $finish;
    end
endmodule
```

说明：
- 该测试先锁定接口、默认参数、基础计分行为和固定延迟语义
- 同时初步锁定 `weights_flat`、`bias_flat`、`scores_flat` 的位段映射方向
- Task 1 采用两段红灯路径：先只建立 testbench，接受“缺模块导致编译失败”；再补最小骨架，把红灯收敛为“编译通过但行为失败”

- [ ] **Step 2: 运行仿真，确认当前失败**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/fully_connected_layer.v" "D:/Working/AI_in_verilog/tb/fully_connected_layer_tb.v" && vsim -c fully_connected_layer_tb -do "run -all; quit -f"
```

Expected:
- 若 `fully_connected_layer.v` 不存在或接口未定义，编译失败
- 或存在占位实现时，testbench 断言失败
- 不要求固定失败形式，但必须处于红灯状态

- [ ] **Step 3: 写最小接口骨架**

```verilog
module fully_connected_layer #(
    parameter INPUT_SIZE  = 1,
    parameter NUM_CLASSES = 10,
    parameter ACC_WIDTH   = 16
)(
    input  wire                              clk,
    input  wire                              rst_n,
    input  wire [INPUT_SIZE-1:0]             features_flat,
    input  wire                              features_valid,
    input  wire [NUM_CLASSES*INPUT_SIZE-1:0] weights_flat,
    input  wire [NUM_CLASSES*ACC_WIDTH-1:0]  bias_flat,
    output reg  [NUM_CLASSES*ACC_WIDTH-1:0]  scores_flat,
    output reg                               scores_valid
);
    always @(*) begin
        scores_flat  = {NUM_CLASSES*ACC_WIDTH{1'b0}};
        scores_valid = 1'b0;
    end
endmodule
```

说明：
- 这里只是临时骨架，用于把状态从“缺文件/缺接口”收敛到“行为失败”
- 下一任务会改成正确的时序实现

- [ ] **Step 4: 重新运行仿真，确认从“缺实现”变成“行为失败”**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/fully_connected_layer.v" "D:/Working/AI_in_verilog/tb/fully_connected_layer_tb.v" && vsim -c fully_connected_layer_tb -do "run -all; quit -f"
```

Expected:
- 编译通过
- 测试在 `scores_valid` 或分数断言处失败
- 说明 failing baseline 已锁定为功能红灯，而非接口红灯

- [ ] **Step 5: 记录当前 failing 基线**

若当前目录已初始化为 git 仓库，则执行：

```bash
git add "D:/Working/AI_in_verilog/fully_connected_layer.v" "D:/Working/AI_in_verilog/tb/fully_connected_layer_tb.v"
git commit -m "test: add fully connected layer failing test"
```

若当前目录不是 git 仓库，则跳过提交，只在执行记录中注明“已完成 fully_connected_layer failing 基线建立”。

---

### Task 2: 实现最小时序计分逻辑

**Files:**
- Modify: `D:/Working/AI_in_verilog/fully_connected_layer.v`
- Test: `D:/Working/AI_in_verilog/tb/fully_connected_layer_tb.v`
- Reference: `D:/Working/AI_in_verilog/docs/superpowers/specs/2026-03-19-fully-connected-layer-design.md`

- [ ] **Step 1: 先在 testbench 中锁定切片映射与 fixed-latency 细节**

在 `tb/fully_connected_layer_tb.v` 中增加两个专项场景：

1. **权重 / 偏置切片顺序场景**
```verilog
// 只让 class0 拿到最高分，显式验证最低位段对应 class0
features_flat = 4'b1111;
weights_flat  = {4'b0000, 4'b0011, 4'b1111};
bias_flat     = {4'd0, 4'd0, 4'd0};
```
要求断言：
- `scores_flat[ACC_WIDTH-1:0] == 4`
- 其余分数小于 4

2. **偏置叠加场景**
```verilog
// 让两个类别 popcount 相同，但通过 bias 拉开结果
// 最低位段 class0=4'd1，中间位段 class1=4'd0，最高位段 class2=4'd3
features_flat = 4'b0101;
weights_flat  = {4'b0101, 4'b1010, 4'b0101};
bias_flat     = {4'd3, 4'd0, 4'd1};
```
要求断言：
- `class0 score = 4 + 1`
- `class2 score = 4 + 3`
- 由此锁定 bias 是按 `bias_flat[c*ACC_WIDTH +: ACC_WIDTH]` 做无符号加法

目标：先把切片映射与 bias 语义锁定，再写 RTL。

- [ ] **Step 2: 运行仿真，确认新增约束当前仍失败**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/fully_connected_layer.v" "D:/Working/AI_in_verilog/tb/fully_connected_layer_tb.v" && vsim -c fully_connected_layer_tb -do "run -all; quit -f"
```

Expected:
- 当前占位实现仍无法通过 fixed latency / 切片 / bias 断言
- 保持红灯状态

- [ ] **Step 3: 写最小可通过的时序实现**

```verilog
module fully_connected_layer #(
    parameter INPUT_SIZE  = 1,
    parameter NUM_CLASSES = 10,
    parameter ACC_WIDTH   = 16
)(
    input  wire                              clk,
    input  wire                              rst_n,
    input  wire [INPUT_SIZE-1:0]             features_flat,
    input  wire                              features_valid,
    input  wire [NUM_CLASSES*INPUT_SIZE-1:0] weights_flat,
    input  wire [NUM_CLASSES*ACC_WIDTH-1:0]  bias_flat,
    output reg  [NUM_CLASSES*ACC_WIDTH-1:0]  scores_flat,
    output reg                               scores_valid
);
    localparam integer STATE_IDLE   = 0;
    localparam integer STATE_RUN    = 1;
    localparam integer STATE_OUTPUT = 2;
    localparam integer POPCOUNT_W   = $clog2(INPUT_SIZE + 1);
    localparam integer CLASS_IDX_W  = (NUM_CLASSES <= 2) ? 1 : $clog2(NUM_CLASSES);

    integer i;
    reg [1:0] state;
    reg [INPUT_SIZE-1:0] features_reg;
    reg [CLASS_IDX_W-1:0] class_idx;
    reg [NUM_CLASSES*ACC_WIDTH-1:0] scores_buf;
    reg [INPUT_SIZE-1:0] class_weights;
    reg [INPUT_SIZE-1:0] match_bits;
    reg [POPCOUNT_W-1:0] popcount;
    reg [ACC_WIDTH-1:0] score_cur;

    always @(*) begin
        class_weights = weights_flat[class_idx*INPUT_SIZE +: INPUT_SIZE];
        match_bits    = ~(features_reg ^ class_weights);
        popcount      = {POPCOUNT_W{1'b0}};
        for (i = 0; i < INPUT_SIZE; i = i + 1) begin
            popcount = popcount + match_bits[i];
        end
        score_cur = bias_flat[class_idx*ACC_WIDTH +: ACC_WIDTH] + popcount;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state       <= STATE_IDLE;
            features_reg <= {INPUT_SIZE{1'b0}};
            class_idx   <= {CLASS_IDX_W{1'b0}};
            scores_buf  <= {NUM_CLASSES*ACC_WIDTH{1'b0}};
            scores_flat <= {NUM_CLASSES*ACC_WIDTH{1'b0}};
            scores_valid <= 1'b0;
        end else begin
            scores_valid <= 1'b0;
            case (state)
                STATE_IDLE: begin
                    if (features_valid) begin
                        features_reg <= features_flat;
                        class_idx    <= {CLASS_IDX_W{1'b0}};
                        scores_buf   <= {NUM_CLASSES*ACC_WIDTH{1'b0}};
                        state        <= STATE_RUN;
                    end
                end
                STATE_RUN: begin
                    scores_buf[class_idx*ACC_WIDTH +: ACC_WIDTH] <= score_cur;
                    if (class_idx == NUM_CLASSES-1) begin
                        state <= STATE_OUTPUT;
                    end else begin
                        class_idx <= class_idx + 1'b1;
                    end
                end
                STATE_OUTPUT: begin
                    scores_flat  <= scores_buf;
                    scores_valid <= 1'b1;
                    state        <= STATE_IDLE;
                end
            endcase
        end
    end
endmodule
```

实现要求：
- 必须保持时序模块属性，使用异步低有效复位
- 必须在 `features_valid=1` 且空闲时采样输入事务
- 必须每拍只计算一个类别，并在固定输出拍提交结果
- `weights_flat[c*INPUT_SIZE +: INPUT_SIZE]`、`bias_flat[c*ACC_WIDTH +: ACC_WIDTH]`、`scores_flat[c*ACC_WIDTH +: ACC_WIDTH]` 必须严格对应 `class c`
- `scores_valid` 必须是固定延迟后的单拍脉冲，不得提前
- 忙碌期间新输入必须被忽略，不得覆盖当前事务
- 不引入 ROM、`$readmemb`、ready/backpressure、流式分数输出或 argmax

- [ ] **Step 4: 运行仿真，确认基础 / 切片 / bias / 固定延迟场景通过**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/fully_connected_layer.v" "D:/Working/AI_in_verilog/tb/fully_connected_layer_tb.v" && vsim -c fully_connected_layer_tb -do "run -all; quit -f"
```

Expected:
- 输出 `PASS: fully_connected_layer basic behavior`
- 切片顺序场景通过
- bias 场景通过
- 无 `$fatal` 触发

- [ ] **Step 5: 记录最小可用实现**

若当前目录已初始化为 git 仓库，则执行：

```bash
git add "D:/Working/AI_in_verilog/fully_connected_layer.v" "D:/Working/AI_in_verilog/tb/fully_connected_layer_tb.v"
git commit -m "feat: implement fully connected layer"
```

若当前目录不是 git 仓库，则跳过提交，只在执行记录中注明“已完成 fully_connected_layer 最小可用实现”。

---

### Task 3: 补强忙碌期输入、reset、参数化与非法参数覆盖

**Files:**
- Modify: `D:/Working/AI_in_verilog/tb/fully_connected_layer_tb.v`
- Create: `D:/Working/AI_in_verilog/tb/fully_connected_layer_invalid_params_tb.v`
- Verify: `D:/Working/AI_in_verilog/fully_connected_layer.v`
- Reference: `D:/Working/AI_in_verilog/docs/superpowers/specs/2026-03-19-fully-connected-layer-design.md`

- [ ] **Step 1: 增加忙碌期忽略新输入场景**

在 testbench 中新增场景：
- 先送入事务 A
- 在 `RUN` 期间再次送入事务 B
- 让 A、B 的预期结果明显不同

示例：
```verilog
// txn A -> class scores {4,3,4}
// txn B -> class scores {0,4,1}
```

要求显式验证：
- 首次 `scores_valid` 只对应事务 A
- 不得输出事务 B 的结果
- 说明忙碌期间新输入被忽略而不是覆盖当前事务

- [ ] **Step 2: 增加 reset 场景**

在 testbench 中增加中途复位用例，并至少锁定以下两类边界：
- **场景 A：输入事务已采样，但结果尚未输出时复位**
  - 先送入一个 `features_valid=1` 的输入事务
  - 在其预期输出拍到来前拉低 `rst_n`
  - 必须断言该旧事务的结果**不得**在复位后冒出
- **场景 B：复位释放后重新开始新事务**
  - 释放复位后重新送入新输入事务
  - 必须断言首个有效输出只对应复位后的新事务，而不混入复位前状态

还必须验证：
- `rst_n=0` 期间 `scores_valid==0`
- 复位后 `scores_flat` 清零

示例断言：
```verilog
if (scores_valid !== 1'b0) begin
    $fatal(1, "scores_valid must stay 0 during reset");
end
if (scores_flat !== {(NUM_CLASSES*ACC_WIDTH){1'b0}}) begin
    $fatal(1, "scores_flat should reset to 0");
end
```

- [ ] **Step 3: 增加非默认参数实例**

在同一个 testbench 中新增第二个 DUT，例如：

```verilog
localparam INPUT_SIZE_P  = 5;
localparam NUM_CLASSES_P = 4;
localparam ACC_WIDTH_P   = 5;
```

使用独立信号：

```verilog
reg  [INPUT_SIZE_P-1:0]               features_flat_p;
reg                                   features_valid_p;
reg  [NUM_CLASSES_P*INPUT_SIZE_P-1:0] weights_flat_p;
reg  [NUM_CLASSES_P*ACC_WIDTH_P-1:0]  bias_flat_p;
wire [NUM_CLASSES_P*ACC_WIDTH_P-1:0]  scores_flat_p;
wire                                  scores_valid_p;
```

至少验证：
- 非默认输入维度、类别数与分数宽度下仍可正确计分
- `scores_flat_p` 位段顺序正确
- `scores_valid_p` 仍保持固定延迟 `NUM_CLASSES_P + 1`

- [ ] **Step 4: 增加非法参数配置检查**

新增一个单独的负向检查文件：
- `D:/Working/AI_in_verilog/tb/fully_connected_layer_invalid_params_tb.v`

至少覆盖：
- `INPUT_SIZE = 0`
- `NUM_CLASSES = 1`
- `ACC_WIDTH = 1` 且 `INPUT_SIZE = 4`，使其不满足 `ACC_WIDTH >= $clog2(INPUT_SIZE + 1)`

示例：
```verilog
fully_connected_layer #(
    .INPUT_SIZE(4),
    .NUM_CLASSES(1),
    .ACC_WIDTH(3)
) dut_invalid_num_classes (...);
```

要求：
- 非法参数配置必须在仿真/展开阶段报错，而不是静默编译通过
- 执行记录中必须明确保留失败证据
- RTL 中应通过 `initial` + `$fatal` 或等效防呆拒绝静默通过

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/fully_connected_layer.v" "D:/Working/AI_in_verilog/tb/fully_connected_layer_invalid_params_tb.v" && vsim -c fully_connected_layer_invalid_params_tb -do "run -all; quit -f"
```

Expected:
- 对非法参数场景，编译失败、展开失败，或在仿真启动后由 RTL 内显式检查触发 `$fatal`
- 执行日志中必须能看到失败证据
- 不允许“编译通过且静默运行”

- [ ] **Step 5: 运行完整模块级仿真**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/fully_connected_layer.v" "D:/Working/AI_in_verilog/tb/fully_connected_layer_tb.v" && vsim -c fully_connected_layer_tb -do "run -all; quit -f"
```

Expected:
- 所有断言通过
- 仅输出 PASS 类信息
- 无切片范围、参数位宽或固定延迟相关 warning
- 输出记录中至少包含：
  - 基础场景通过
  - busy 期间忽略输入场景通过
  - reset 场景通过
  - 非默认参数场景通过

- [ ] **Step 6: 对照规格核对职责边界**

人工核对并记录：
- 是否仍然只输出 `scores_flat` 与 `scores_valid`
- 是否仍保持 `XNOR + popcount + bias` 无符号计分
- 是否仍为多周期时序模块，固定延迟为 `NUM_CLASSES + 1`
- 是否仍保持忙碌期忽略新输入
- 是否未引入 ROM / `$readmemb`
- 是否未引入 ready/backpressure
- 是否未引入 argmax / top-k / 最大分数单独输出
- 是否未引入 signed bias / signed score

- [ ] **Step 7: 记录验证增强结果**

若当前目录已初始化为 git 仓库，则执行：

```bash
git add "D:/Working/AI_in_verilog/fully_connected_layer.v" "D:/Working/AI_in_verilog/tb/fully_connected_layer_tb.v" "D:/Working/AI_in_verilog/tb/fully_connected_layer_invalid_params_tb.v"
git commit -m "test: strengthen fully connected layer coverage"
```

若当前目录不是 git 仓库，则跳过提交，只在执行记录中注明“已完成 fully_connected_layer 忙碌期、reset、参数化与非法参数验证增强”。

---

## Done Criteria

该计划完成时，以下条件必须全部满足：
- `fully_connected_layer.v` 已存在并可编译
- 接口与规格一致，仅包含 `clk`、`rst_n`、`features_flat`、`features_valid`、`weights_flat`、`bias_flat`、`scores_flat`、`scores_valid`
- 模块为时序实现，使用异步低有效复位
- `weights_flat[c*INPUT_SIZE +: INPUT_SIZE]`、`bias_flat[c*ACC_WIDTH +: ACC_WIDTH]`、`scores_flat[c*ACC_WIDTH +: ACC_WIDTH]` 严格对应 `class c`
- 计分严格遵循 `XNOR + popcount + bias`
- `popcount` 对完整 `INPUT_SIZE` 位匹配结果计数
- bias 按无符号数解释并参与加法
- 输入事务仅在空闲时被采样，忙碌期间新输入被忽略
- 输入采样到结果有效的固定延迟为 `NUM_CLASSES + 1` 拍
- `scores_valid` 为单拍有效，不提前、不拖尾
- reset 时清零输出并阻断旧事务残留
- 非法参数配置（至少 `INPUT_SIZE < 1`、`NUM_CLASSES < 2`、`ACC_WIDTH` 过小）不会静默通过，必须在仿真/展开阶段报错
- 不引入 ROM、`$readmemb`、argmax、top-k、最大分数输出、signed 扩展、ready/backpressure
- ModelSim 模块级仿真通过
- testbench 覆盖基础场景、切片映射、bias、固定延迟、忙碌期忽略输入、reset、非默认参数与非法参数场景

## Notes for Executor

- 严格遵守规格文件，不要把最小打分器扩展成更复杂的分类/存储模块。
- `class 0` 必须对应最低位段；所有扁平总线切片都必须与规格一致。
- 固定延迟必须是确定的 `NUM_CLASSES + 1` 拍；不要把最后一类计算拍和输出拍混在一起。
- 忙碌期输入语义是“忽略”，不是覆盖，也不是排队。
- 若实现中需要参数位宽，请优先使用显式 `localparam` 与 `$clog2`，避免依赖不透明整数宽度。
- 对非法参数必须显式防呆，不允许静默通过；至少覆盖 `INPUT_SIZE < 1`、`NUM_CLASSES < 2` 与 `ACC_WIDTH` 下界约束。
- `scores_flat` 在 `scores_valid=0` 时可以保持旧值；testbench 必须只在 `scores_valid=1` 时采样有效结果。
- 若后续需要 signed bias、ROM 权重或与 `output_classifier` 联测，应在下一版规格中单独讨论，不要在本计划中提前加入。
