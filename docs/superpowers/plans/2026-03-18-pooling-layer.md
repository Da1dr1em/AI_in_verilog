# Pooling Layer Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 实现一个流式输入、时序型、2×2/stride=2、valid pooling 的 `pooling_layer`，对多通道二值特征执行按通道 OR 语义的 max pooling，并通过 ModelSim 模块级测试验证输出值、输出顺序与 `pooled_valid` 单拍脉冲语义。

**Architecture:** 该模块是 `binary_conv_layer` 下游的最小池化封装，输入为 row-major 顺序到来的逐点多通道特征流。实现采用“横向两点 OR + 跨行对应列块 OR”的最小状态结构，内部维护 `row_cnt`、`col_cnt`、左半窗口缓存和按池化列组织的上一行归约缓冲，仅在完整 2×2 窗口右下角样本到达的当拍输出 `pooled_out` 并拉高 `pooled_valid` 1 拍。

**Tech Stack:** Verilog HDL, ModelSim/QuestaSim, 时序逻辑, 参数化寄存器与数组缓冲, TDD

---

## File Structure

### Files to Create
- `D:/Working/AI_in_verilog/pooling_layer.v`
  - `pooling_layer` 最小时序实现
  - 负责行列计数、横向 OR 缓存、上一行列块缓冲、`pooled_out` / `pooled_valid` 输出
- `D:/Working/AI_in_verilog/tb/pooling_layer_tb.v`
  - `pooling_layer` 模块级 testbench
  - 验证 2×2 OR 语义、池化后 row-major 输出顺序、`pooled_valid` 单拍脉冲、`feature_valid=0` 时状态不前进、多通道独立性

### Files to Reference
- `D:/Working/AI_in_verilog/docs/superpowers/specs/2026-03-18-pooling-layer-design.md`
  - 当前实现必须严格遵循的规格
- `D:/Working/AI_in_verilog/binary_conv_layer.v`
  - 上游输出风格参考；确认 `feature_valid` 输入语义
- `D:/Working/AI_in_verilog/tb/binary_conv_layer_tb.v`
  - 参考当前项目 testbench 风格与断言写法
- `D:/Working/AI_in_verilog/input_buffer.v`
  - 参考已有流式/时序模块的计数与有效语义风格

### Required Directories
- `D:/Working/AI_in_verilog/tb`
  - 若不存在，执行前先创建
  - 建议在项目根目录 `D:/Working/AI_in_verilog` 下执行：

```bash
mkdir -p "D:/Working/AI_in_verilog/tb"
```

### Responsibility Boundaries
- `pooling_layer.v`
  - 只负责流式 2×2 valid pooling
  - 不负责 padding、坐标输出、ready/backpressure、全图缓存、多种池化模式
- `tb/pooling_layer_tb.v`
  - 只负责模块级功能与时序语义验证
  - 本轮不承担与 `binary_conv_layer` 的联测

---

### Task 1: 建立 failing test 并锁定接口与单拍 valid 语义

**Files:**
- Create: `D:/Working/AI_in_verilog/tb/pooling_layer_tb.v`
- Create: `D:/Working/AI_in_verilog/pooling_layer.v`
- Reference: `D:/Working/AI_in_verilog/docs/superpowers/specs/2026-03-18-pooling-layer-design.md`

- [ ] **Step 1: 编写最小 failing testbench，锁定接口与 4×4 基础场景**

```verilog
`timescale 1ns/1ps

module pooling_layer_tb;
    localparam NUM_CHANNELS = 2;
    localparam INPUT_WIDTH  = 4;
    localparam INPUT_HEIGHT = 4;

    reg                     clk;
    reg                     rst_n;
    reg  [NUM_CHANNELS-1:0] feature_in;
    reg                     feature_valid;
    wire [NUM_CHANNELS-1:0] pooled_out;
    wire                    pooled_valid;

    integer pooled_count;

    pooling_layer #(
        .NUM_CHANNELS(NUM_CHANNELS),
        .INPUT_WIDTH(INPUT_WIDTH),
        .INPUT_HEIGHT(INPUT_HEIGHT)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .feature_in(feature_in),
        .feature_valid(feature_valid),
        .pooled_out(pooled_out),
        .pooled_valid(pooled_valid)
    );

    always #5 clk = ~clk;

    task send_pixel(input [NUM_CHANNELS-1:0] pixel_bits);
    begin
        feature_in    = pixel_bits;
        feature_valid = 1'b1;
        @(posedge clk);
        #1;
        if (pooled_valid) begin
            case (pooled_count)
                0: begin
                    if (pooled_out !== 2'b11) $fatal(1, "output[0] mismatch, expected 2'b11, got %b", pooled_out);
                end
                1: begin
                    if (pooled_out !== 2'b10) $fatal(1, "output[1] mismatch, expected 2'b10, got %b", pooled_out);
                end
                2: begin
                    if (pooled_out !== 2'b01) $fatal(1, "output[2] mismatch, expected 2'b01, got %b", pooled_out);
                end
                3: begin
                    if (pooled_out !== 2'b11) $fatal(1, "output[3] mismatch, expected 2'b11, got %b", pooled_out);
                end
                default: $fatal(1, "unexpected extra pooled output: %b", pooled_out);
            endcase
            pooled_count = pooled_count + 1;
        end
    end
    endtask

    initial begin
        clk          = 1'b0;
        rst_n        = 1'b0;
        feature_in   = {NUM_CHANNELS{1'b0}};
        feature_valid= 1'b0;
        pooled_count = 0;

        repeat (2) @(posedge clk);
        rst_n = 1'b1;

        // 4x4 row-major input, expecting pooled outputs in pooled-map row-major order:
        // [0,0] -> 2'b11, [0,1] -> 2'b10, [1,0] -> 2'b01, [1,1] -> 2'b11
        send_pixel(2'b10); send_pixel(2'b01); send_pixel(2'b10); send_pixel(2'b00);
        send_pixel(2'b11); send_pixel(2'b00); send_pixel(2'b00); send_pixel(2'b10);
        send_pixel(2'b01); send_pixel(2'b00); send_pixel(2'b10); send_pixel(2'b11);
        send_pixel(2'b00); send_pixel(2'b01); send_pixel(2'b00); send_pixel(2'b10);

        if (pooled_count !== 4) begin
            $fatal(1, "expected 4 pooled outputs for 4x4 input, got %0d", pooled_count);
        end

        $display("PASS: pooling_layer basic 4x4 behavior");
        $finish;
    end
endmodule
```

说明：
- 该测试先锁定接口、基础 4×4 输入、池化后 row-major 输出顺序
- 4×4 输入应产生 2×2 共 4 个有效池化输出
- 每个输出值都是对应 2×2 区域按通道 OR 的结果
- 当前由于 `pooling_layer.v` 不存在或未实现，测试应处于红灯状态

- [ ] **Step 2: 运行仿真，确认当前失败**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/pooling_layer.v" "D:/Working/AI_in_verilog/tb/pooling_layer_tb.v" && vsim -c pooling_layer_tb -do "run -all; quit -f"
```

Expected:
- 若 `pooling_layer.v` 不存在或接口未定义，编译失败
- 或存在占位实现时，testbench 断言失败
- 不要求固定失败形式，但必须处于红灯状态

- [ ] **Step 3: 写最小接口骨架**

```verilog
module pooling_layer #(
    parameter NUM_CHANNELS = 8,
    parameter INPUT_WIDTH  = 24,
    parameter INPUT_HEIGHT = 24
)(
    input  wire                    clk,
    input  wire                    rst_n,
    input  wire [NUM_CHANNELS-1:0] feature_in,
    input  wire                    feature_valid,
    output reg  [NUM_CHANNELS-1:0] pooled_out,
    output reg                     pooled_valid
);
    always @(*) begin
        pooled_out   = {NUM_CHANNELS{1'b0}};
        pooled_valid = 1'b0;
    end
endmodule
```

说明：
- 这里只是临时骨架，用于把状态从“缺文件/缺接口”收敛到“行为失败”
- 下一任务会改成正确的时序实现

- [ ] **Step 4: 重新运行仿真，确认从“缺实现”变成“行为失败”**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/pooling_layer.v" "D:/Working/AI_in_verilog/tb/pooling_layer_tb.v" && vsim -c pooling_layer_tb -do "run -all; quit -f"
```

Expected:
- 编译通过
- 测试在输出计数或输出值断言处失败
- 说明 failing baseline 已锁定为功能红灯，而非接口红灯

- [ ] **Step 5: 记录当前 failing 基线**

若当前目录已初始化为 git 仓库，则执行：

```bash
git add "D:/Working/AI_in_verilog/pooling_layer.v" "D:/Working/AI_in_verilog/tb/pooling_layer_tb.v"
git commit -m "test: add pooling layer failing test"
```

若当前目录不是 git 仓库，则跳过提交，只在执行记录中注明“已完成 pooling_layer failing 基线建立”。

---

### Task 2: 实现最小 2×2 valid pooling 数据路径

**Files:**
- Modify: `D:/Working/AI_in_verilog/pooling_layer.v`
- Test: `D:/Working/AI_in_verilog/tb/pooling_layer_tb.v`
- Reference: `D:/Working/AI_in_verilog/docs/superpowers/specs/2026-03-18-pooling-layer-design.md`

- [ ] **Step 1: 先在 testbench 中锁定 `pooled_valid` 单拍输出时机**

在 `tb/pooling_layer_tb.v` 中增加两个明确检查：

```verilog
if (pooled_valid && pooled_count == 0 && pooled_out !== 2'b11) begin
    $fatal(1, "first pooled result should appear exactly when the first 2x2 window closes");
end

if (pooled_valid && (pooled_count > 3)) begin
    $fatal(1, "pooled_valid should not pulse more than 4 times for a 4x4 input");
end
```

另外，在所有非窗口闭合拍，显式要求 `pooled_valid == 1'b0`。建议在 `send_pixel` 中引入当前有效输入对应的 `(row, col)` 或 `expected_valid` 逻辑，而不是只依赖硬编码拍号。对于 4×4 基础场景，可用如下等价规则：
- 当且仅当 `(row[0] == 1'b1) && (col[0] == 1'b1)` 时，`expected_valid = 1'b1`
- 其余有效输入拍 `expected_valid = 1'b0`

示例检查：

```verilog
if (pooled_valid !== expected_valid) begin
    $fatal(1, "pooled_valid timing mismatch at row=%0d col=%0d", row_idx, col_idx);
end
```

目标：在写 RTL 之前，先把“单拍 valid + 正确输出时机”钉死。

- [ ] **Step 2: 运行仿真，确认新增时序约束当前仍失败**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/pooling_layer.v" "D:/Working/AI_in_verilog/tb/pooling_layer_tb.v" && vsim -c pooling_layer_tb -do "run -all; quit -f"
```

Expected:
- 当前占位实现无法通过 `pooled_valid` 时机断言
- 保持红灯状态

- [ ] **Step 3: 写最小可通过的时序实现**

```verilog
module pooling_layer #(
    parameter NUM_CHANNELS = 8,
    parameter INPUT_WIDTH  = 24,
    parameter INPUT_HEIGHT = 24
)(
    input  wire                    clk,
    input  wire                    rst_n,
    input  wire [NUM_CHANNELS-1:0] feature_in,
    input  wire                    feature_valid,
    output reg  [NUM_CHANNELS-1:0] pooled_out,
    output reg                     pooled_valid
);
    localparam integer POOL_COLS = INPUT_WIDTH / 2;
    localparam integer COL_CNT_W = (INPUT_WIDTH  <= 2) ? 1 : $clog2(INPUT_WIDTH);
    localparam integer ROW_CNT_W = (INPUT_HEIGHT <= 2) ? 1 : $clog2(INPUT_HEIGHT);
    localparam integer POOL_COL_W = (POOL_COLS <= 2) ? 1 : $clog2(POOL_COLS);

    reg [COL_CNT_W-1:0] col_cnt;
    reg [ROW_CNT_W-1:0] row_cnt;
    reg [NUM_CHANNELS-1:0] left_hold;
    reg [NUM_CHANNELS-1:0] prev_row_pair [0:POOL_COLS-1];

    integer idx;
    reg [NUM_CHANNELS-1:0] curr_row_pair;
    reg [POOL_COL_W-1:0] pool_col_idx;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            col_cnt       <= {COL_CNT_W{1'b0}};
            row_cnt       <= {ROW_CNT_W{1'b0}};
            left_hold     <= {NUM_CHANNELS{1'b0}};
            pooled_out    <= {NUM_CHANNELS{1'b0}};
            pooled_valid  <= 1'b0;
            for (idx = 0; idx < POOL_COLS; idx = idx + 1) begin
                prev_row_pair[idx] <= {NUM_CHANNELS{1'b0}};
            end
        end else begin
            pooled_valid <= 1'b0;

            if (feature_valid) begin
                if (!col_cnt[0]) begin
                    left_hold <= feature_in;
                end else begin
                    curr_row_pair = left_hold | feature_in;
                    pool_col_idx  = col_cnt >> 1;

                    if (!row_cnt[0]) begin
                        prev_row_pair[pool_col_idx] <= curr_row_pair;
                    end else begin
                        pooled_out   <= prev_row_pair[pool_col_idx] | curr_row_pair;
                        pooled_valid <= 1'b1;
                    end
                end

                if (col_cnt == INPUT_WIDTH - 1) begin
                    col_cnt <= {COL_CNT_W{1'b0}};
                    if (row_cnt == INPUT_HEIGHT - 1) begin
                        row_cnt <= {ROW_CNT_W{1'b0}};
                    end else begin
                        row_cnt <= row_cnt + 1'b1;
                    end
                end else begin
                    col_cnt <= col_cnt + 1'b1;
                end
            end
        end
    end
endmodule
```

实现要求：
- 必须保持时序模块属性，不得退回组合输出
- `pooled_valid` 必须只在窗口右下角到达当拍拉高 1 拍
- 只做 2×2 / stride=2 / valid pooling
- 对二值特征按通道执行 OR 语义 max pooling
- 输入与输出顺序都必须是 row-major
- 不引入 padding、ready/backpressure、坐标输出

- [ ] **Step 4: 运行仿真，确认基础 4×4 场景通过**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/pooling_layer.v" "D:/Working/AI_in_verilog/tb/pooling_layer_tb.v" && vsim -c pooling_layer_tb -do "run -all; quit -f"
```

Expected:
- 输出 `PASS: pooling_layer basic 4x4 behavior`
- 仅出现 4 次有效池化输出
- `pooled_valid` 时机检查通过
- 无 `$fatal` 触发

- [ ] **Step 5: 记录最小可用实现**

若当前目录已初始化为 git 仓库，则执行：

```bash
git add "D:/Working/AI_in_verilog/pooling_layer.v" "D:/Working/AI_in_verilog/tb/pooling_layer_tb.v"
git commit -m "feat: implement pooling layer"
```

若当前目录不是 git 仓库，则跳过提交，只在执行记录中注明“已完成 pooling_layer 最小可用实现”。

---

### Task 3: 补强 invalid、参数化与边界覆盖

**Files:**
- Modify: `D:/Working/AI_in_verilog/tb/pooling_layer_tb.v`
- Verify: `D:/Working/AI_in_verilog/pooling_layer.v`
- Reference: `D:/Working/AI_in_verilog/docs/superpowers/specs/2026-03-18-pooling-layer-design.md`

- [ ] **Step 1: 增加 `feature_valid = 0` 不推进状态的显式测试**

在 testbench 中增加一个独立场景：
- 先输入前 5 个有效样本
- 然后插入 2~3 个 `feature_valid = 0` 的空拍，同时改变 `feature_in`
- 再继续输入剩余样本

要求显式断言：

```verilog
if (pooled_valid !== 1'b0) begin
    $fatal(1, "pooled_valid must stay 0 during invalid cycles");
end
```

并验证最终输出数量和顺序仍然与无空拍版本一致。

- [ ] **Step 2: 增加非默认通道数参数化实例**

在同一个 testbench 中新增第二个 DUT，例如：

```verilog
localparam NUM_CHANNELS_P = 4;
localparam INPUT_WIDTH_P  = 4;
localparam INPUT_HEIGHT_P = 4;
```

使用独立信号：

```verilog
reg  [NUM_CHANNELS_P-1:0] feature_in_p;
reg                       feature_valid_p;
wire [NUM_CHANNELS_P-1:0] pooled_out_p;
wire                      pooled_valid_p;
```

至少验证：
- 多通道之间互不干扰
- `pooled_out_p[ch]` 只受该通道对应 2×2 区域影响
- `pooled_valid_p` 仍保持单拍语义

- [ ] **Step 3: 增加 odd-size valid pooling 覆盖**

在同一个 testbench 中新增第三个 DUT，覆盖 odd-size 场景，例如：

```verilog
localparam NUM_CHANNELS_O = 2;
localparam INPUT_WIDTH_O  = 5;
localparam INPUT_HEIGHT_O = 3;
```

要求验证：
- 只输出 `floor(5/2) * floor(3/2) = 2` 个池化结果
- 最后一列和最后一行的残缺区域被自然丢弃
- 输出顺序仍是池化后特征图 row-major

示例断言：

```verilog
if (pooled_count_o !== 2) begin
    $fatal(1, "odd-size valid pooling should produce exactly 2 outputs, got %0d", pooled_count_o);
end
```

- [ ] **Step 4: 增加中途复位测试**

在基础或独立场景中：
- 先输入部分有效样本
- 拉低 `rst_n`
- 释放复位后重新输入完整一帧

要求验证：
- `rst_n = 0` 期间 `pooled_valid` 必须保持为 0
- 复位后不会出现伪 `pooled_valid`
- 输出重新从池化后坐标 `(0,0)` 开始
- 不混入复位前半帧残留状态
- 可选增加 `pooled_out` 复位清零检查，以直接对齐规格复位语义

- [ ] **Step 5: 运行完整模块级仿真**

Run:

```bash
if [ ! -d work ]; then vlib work; fi && vlog "D:/Working/AI_in_verilog/pooling_layer.v" "D:/Working/AI_in_verilog/tb/pooling_layer_tb.v" && vsim -c pooling_layer_tb -do "run -all; quit -f"
```

Expected:
- 所有断言通过
- 仅输出 PASS 类信息
- 无数组越界、位宽不匹配相关 warning
- 输出记录中至少包含：
  - 基础 4×4 场景通过
  - invalid 场景通过
  - odd-size 场景通过
  - reset 场景通过

- [ ] **Step 6: 对照规格核对职责边界**

人工核对并记录：
- 是否仍然只实现 2×2 / stride=2 / valid pooling
- 是否仍为时序模块
- 是否未引入 padding
- 是否未引入坐标输出
- 是否未引入 ready/backpressure
- 是否保持输入与池化后输出均为 row-major 顺序

- [ ] **Step 7: 记录验证增强结果**

若当前目录已初始化为 git 仓库，则执行：

```bash
git add "D:/Working/AI_in_verilog/pooling_layer.v" "D:/Working/AI_in_verilog/tb/pooling_layer_tb.v"
git commit -m "test: strengthen pooling layer coverage"
```

若当前目录不是 git 仓库，则跳过提交，只在执行记录中注明“已完成 pooling_layer invalid、参数化、odd-size 与 reset 验证增强”。

---

## Done Criteria

该计划完成时，以下条件必须全部满足：
- `pooling_layer.v` 已存在并可编译
- 接口与规格一致，仅包含 `clk`、`rst_n`、`feature_in`、`feature_valid`、`pooled_out`、`pooled_valid`
- 模块为时序实现，使用异步低有效复位
- 仅实现 2×2 / stride=2 / valid pooling
- 对二值特征按通道执行 OR 语义 max pooling
- `pooled_valid` 仅在完整窗口形成当拍拉高 1 拍，其余拍为 0
- 输入特征按 row-major 消费，池化输出按池化后特征图 row-major 产生
- `feature_valid = 0` 时不推进状态，不产生 `pooled_valid`
- odd-size 输入时，自然丢弃残缺窗口，不输出残缺结果
- 不引入 padding、坐标输出、ready/backpressure、多模式池化
- ModelSim 模块级仿真通过
- testbench 覆盖基础 4×4、invalid、非默认通道数、odd-size、reset 场景

## Notes for Executor

- 严格遵守规格文件，不要把“推荐结构”扩展成更复杂的多模式架构。
- 计数推进必须只依赖 `feature_valid = 1` 的有效输入拍；不要在空拍上前进状态。
- `pooled_valid` 是强约束，不允许多拍有效、提前或延后。
- odd-size 场景只需要验证 valid pooling 的自然裁剪；不要在本轮加入 padding。
- 若实现中需要参数位宽，请优先使用显式 `localparam` 与 `$clog2`，避免依赖不透明整数宽度。
- 若后续需要与 `binary_conv_layer` 联测，应在下一阶段单独设计，不要在本计划中提前耦合。
