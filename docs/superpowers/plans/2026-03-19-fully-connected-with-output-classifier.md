# fully_connected_layer + output_classifier Integration Test Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 新增一个独立联测 testbench，验证 `fully_connected_layer` 与 `output_classifier` 串联后的端到端分类结果、固定总延迟、busy-ignore、reset 不泄漏和非默认参数场景。

**Architecture:** 保持现有两个 RTL 模块不改动，仅新增 `tb/fully_connected_with_output_classifier_tb.v` 作为双模块串联验证入口。testbench 直接直连 `scores_flat/scores_valid`，沿用现有工程的 `negedge` 驱动、`posedge #1` 检查风格，并把端到端总延迟严格锁定为 `NUM_CLASSES + 3` 拍。

**Tech Stack:** Verilog HDL、ModelSim/QuestaSim（`vlog` / `vsim`）、现有 `fully_connected_layer.v`、现有 `output_classifier.v`

---

## File Structure

- Create: `tb/fully_connected_with_output_classifier_tb.v`
  - 职责：实例化 `fully_connected_layer` 与 `output_classifier`，完成中间接口直连，覆盖基础分类、tie-break、busy-ignore、reset、非默认参数五类端到端场景。
- Reference only: `fully_connected_layer.v`
  - 职责：上游打分模块；本计划不应修改。
- Reference only: `output_classifier.v`
  - 职责：下游 argmax 分类模块；本计划不应修改。
- Reference only: `tb/fully_connected_layer_tb.v`
  - 职责：复用现有时钟/驱动/断言风格，不直接修改。
- Reference only: `tb/output_classifier_tb.v`
  - 职责：复用 classifier 的 tie-break 与 valid 时序断言风格，不直接修改。
- Reference only: `docs/superpowers/specs/2026-03-19-fully-connected-with-output-classifier-design.md`
  - 职责：联测规格唯一实现依据。

## Implementation Notes

- 严格遵循 @superpowers:test-driven-development：先写 failing test，再写最小实现，再扩充覆盖。
- 本计划默认不改 RTL；若发现 testbench 暴露真实 RTL 缺陷，先停下并复核规格，不要擅自扩 scope。
- 端到端总延迟起点是“`features_valid=1` 且 FC 真正接收事务”的采样拍，不是 busy 期间被忽略的拍。
- 由于 `scores_valid` 来自上游寄存器输出，classifier 会在后续一个时钟沿真正采到该脉冲，因此端到端最终 `result_valid` 总延迟是 `NUM_CLASSES + 3`，不是 `NUM_CLASSES + 2`。
- 所有 `result_valid` 的严格时序断言都要带 reset 保护：当 `rst_n = 0` 时跳过该类时序断言，不得因为 reset 打断事务而把该场景判为失败。
- 由于当前目录不是 git 仓库，如果执行环境仍无 git，则跳过 commit 步骤，并以仿真输出日志/终端结果作为阶段性完成证据；若后续在 git worktree 中执行，再补提交。

### Task 1: 建立联测骨架与基础 failing 场景

**Files:**
- Create: `tb/fully_connected_with_output_classifier_tb.v`
- Reference: `fully_connected_layer.v`
- Reference: `output_classifier.v`
- Reference: `docs/superpowers/specs/2026-03-19-fully-connected-with-output-classifier-design.md`

- [ ] **Step 1: 写基础 failing testbench 骨架**

```verilog
`timescale 1ns/1ps

module fully_connected_with_output_classifier_tb;
  localparam INPUT_SIZE = 4;
  localparam NUM_CLASSES = 3;
  localparam ACC_WIDTH = 4;
  localparam TOTAL_LATENCY = NUM_CLASSES + 3;

  reg clk;
  reg rst_n;
  reg [INPUT_SIZE-1:0] features_flat;
  reg features_valid;
  reg [NUM_CLASSES*INPUT_SIZE-1:0] weights_flat;
  reg [NUM_CLASSES*ACC_WIDTH-1:0] bias_flat;

  wire [NUM_CLASSES*ACC_WIDTH-1:0] scores_flat;
  wire scores_valid;
  wire [$clog2(NUM_CLASSES)-1:0] digit_out;
  wire result_valid;

  fully_connected_layer #(
    .INPUT_SIZE(INPUT_SIZE),
    .NUM_CLASSES(NUM_CLASSES),
    .ACC_WIDTH(ACC_WIDTH)
  ) u_fc (
    .clk(clk),
    .rst_n(rst_n),
    .features_flat(features_flat),
    .features_valid(features_valid),
    .weights_flat(weights_flat),
    .bias_flat(bias_flat),
    .scores_flat(scores_flat),
    .scores_valid(scores_valid)
  );

  output_classifier #(
    .NUM_CLASSES(NUM_CLASSES),
    .SCORE_WIDTH(ACC_WIDTH)
  ) u_classifier (
    .clk(clk),
    .rst_n(rst_n),
    .scores_flat(scores_flat),
    .scores_valid(scores_valid),
    .digit_out(digit_out),
    .result_valid(result_valid)
  );

  always #5 clk = ~clk;
endmodule
```

- [ ] **Step 2: 在骨架中加入基础 failing 场景与延迟检查**

```verilog
  integer i;
  integer result_count;

  task run_and_check_total_latency;
    input [$clog2(NUM_CLASSES)-1:0] expected_digit;
    begin
      @(posedge clk);
      #1;
      if (scores_valid !== 1'b0) begin
        $display("ERROR: scores_valid asserted on input sample cycle");
        $fatal(1);
      end
      if (result_valid !== 1'b0) begin
        $display("ERROR: result_valid asserted on input sample cycle");
        $fatal(1);
      end

      @(negedge clk);
      features_valid = 1'b0;

      for (i = 0; i < NUM_CLASSES; i = i + 1) begin
        @(posedge clk);
        #1;
        if (scores_valid !== 1'b0) begin
          $display("ERROR: scores_valid asserted during FC run at cycle %0d", i);
          $fatal(1);
        end
        if (result_valid !== 1'b0) begin
          $display("ERROR: result_valid asserted before FC output at cycle %0d", i);
          $fatal(1);
        end
      end

      @(posedge clk);
      #1;
      if (scores_valid !== 1'b1) begin
        $display("ERROR: scores_valid not asserted at expected FC output cycle");
        $fatal(1);
      end
      if (result_valid !== 1'b0) begin
        $display("ERROR: result_valid asserted on same cycle as scores_valid");
        $fatal(1);
      end

      @(posedge clk);
      #1;
      if (scores_valid !== 1'b0 || result_valid !== 1'b0) begin
        $display("ERROR: classifier sampling bridge cycle must keep scores_valid=0/result_valid=0");
        $fatal(1);
      end

      @(posedge clk);
      #1;
      if (rst_n) begin
        if (scores_valid !== 1'b0) begin
          $display("ERROR: scores_valid extended beyond one cycle");
          $fatal(1);
        end
        if (result_valid !== 1'b1) begin
          $display("ERROR: result_valid not asserted two cycles after scores_valid");
          $fatal(1);
        end
        if (digit_out !== expected_digit) begin
          $display("ERROR: digit_out mismatch, got %0d expected %0d", digit_out, expected_digit);
          $fatal(1);
        end
      end

      @(posedge clk);
      #1;
      if (result_valid !== 1'b0) begin
        $display("ERROR: result_valid did not deassert after one cycle");
        $fatal(1);
      end
    end
  endtask
```

- [ ] **Step 3: 先故意写错预期类别，确保测试真实失败**

```verilog
  initial begin
    clk = 0;
    rst_n = 0;
    features_flat = 0;
    features_valid = 0;
    weights_flat = 0;
    bias_flat = 0;

    #12;
    rst_n = 1;

    @(negedge clk);
    features_flat = 4'b1010;
    weights_flat = {4'b0000, 4'b1100, 4'b1010};
    bias_flat = {4'd2, 4'd1, 4'd0};
    features_valid = 1'b1;
    run_and_check_total_latency(2'd1);

    $display("ERROR: failing baseline should not pass");
    $fatal(1);
  end
```

- [ ] **Step 4: 运行 test，确认它按预期失败**

Run:
```bash
vlog "D:/Working/AI_in_verilog/fully_connected_layer.v" "D:/Working/AI_in_verilog/output_classifier.v" "D:/Working/AI_in_verilog/tb/fully_connected_with_output_classifier_tb.v" && vsim -c fully_connected_with_output_classifier_tb -do "run -all; quit -f"
```

Expected:
- 编译通过
- 仿真 FAIL
- 失败信息包含 `digit_out mismatch`

- [ ] **Step 5: 修正最小实现，使基础场景通过**

把基础场景预期类别改为真正正确值：

```verilog
    run_and_check_total_latency(2'd0);
```

理由：
- `features_flat = 4'b1010`
- `weights_flat = {4'b0000, 4'b1100, 4'b1010}`
- `bias_flat = {4'd2, 4'd1, 4'd0}`
- FC 输出分数应为 `class0=4, class1=3, class2=4`
- classifier 采用严格 `>` 比较，因此并列最大 `class0/class2` 时取最小索引 `class0`

- [ ] **Step 6: 重新运行 test，确认基础场景通过**

Run:
```bash
vlog "D:/Working/AI_in_verilog/fully_connected_layer.v" "D:/Working/AI_in_verilog/output_classifier.v" "D:/Working/AI_in_verilog/tb/fully_connected_with_output_classifier_tb.v" && vsim -c fully_connected_with_output_classifier_tb -do "run -all; quit -f"
```

Expected:
- 基础场景 PASS
- 暂无最终统一 PASS 标记（后续任务会继续扩充场景）

- [ ] **Step 7: 记录阶段结果**

如果当前执行环境是 git worktree 且仓库可用：
```bash
git add "tb/fully_connected_with_output_classifier_tb.v"
git commit -m "test: add fc-classifier integration baseline"
```

如果当前执行环境不是 git 仓库：
- 记录“非 git 环境，跳过提交”

### Task 2: 扩充 tie-break 与中间 valid 级联断言

**Files:**
- Modify: `tb/fully_connected_with_output_classifier_tb.v`
- Reference: `output_classifier.v:29-57`
- Reference: `docs/superpowers/specs/2026-03-19-fully-connected-with-output-classifier-design.md:146-190`

- [ ] **Step 1: 写 tie-break failing 场景**

在 `initial` 中基础场景后追加：

```verilog
    @(negedge clk);
    features_flat = 4'b1111;
    weights_flat = {4'b0000, 4'b1111, 4'b1111};
    bias_flat = {4'd0, 4'd0, 4'd0};
    features_valid = 1'b1;
    run_and_check_total_latency(2'd2);
```

这个预期值是故意错误的。真实最高分应为 `class0=4`、`class1=4`、`class2=0`，tie-break 后应选 `class0`。

- [ ] **Step 2: 把 `scores_valid -> result_valid` 两拍级联断言并入主检查任务**

不要单独新增一个语义重复的 task，而是直接把 `run_and_check_total_latency` 改成下面的固定检查顺序：

1. 输入采样拍：`scores_valid=0`、`result_valid=0`
2. 后续连续 `NUM_CLASSES` 个 FC 计算拍：`scores_valid=0`、`result_valid=0`
3. 再下一拍（FC 输出拍）：`scores_valid=1`、`result_valid=0`
4. 再下一拍（classifier 采样过渡拍）：`scores_valid=0`、`result_valid=0`
5. 再下一拍（classifier 输出拍）：若 `rst_n=1`，则 `scores_valid=0`、`result_valid=1` 且 `digit_out==expected_digit`
6. 再下一拍：`result_valid=0`

可直接采用下面的任务体：

```verilog
  task run_and_check_total_latency;
    input [$clog2(NUM_CLASSES)-1:0] expected_digit;
    begin
      @(posedge clk);
      #1;
      if (scores_valid !== 1'b0 || result_valid !== 1'b0) begin
        $display("ERROR: valid asserted on input sample cycle");
        $fatal(1);
      end

      @(negedge clk);
      features_valid = 1'b0;

      for (i = 0; i < NUM_CLASSES; i = i + 1) begin
        @(posedge clk);
        #1;
        if (scores_valid !== 1'b0 || result_valid !== 1'b0) begin
          $display("ERROR: valid asserted too early at FC run cycle %0d", i);
          $fatal(1);
        end
      end

      @(posedge clk);
      #1;
      if (scores_valid !== 1'b1 || result_valid !== 1'b0) begin
        $display("ERROR: invalid FC output/classifier pipeline boundary");
        $fatal(1);
      end

      @(posedge clk);
      #1;
      if (scores_valid !== 1'b0 || result_valid !== 1'b0) begin
        $display("ERROR: classifier sampling bridge cycle must keep scores_valid=0/result_valid=0");
        $fatal(1);
      end

      @(posedge clk);
      #1;
      if (rst_n) begin
        if (scores_valid !== 1'b0 || result_valid !== 1'b1) begin
          $display("ERROR: classifier result not asserted two cycles after scores_valid");
          $fatal(1);
        end
        if (digit_out !== expected_digit) begin
          $display("ERROR: digit_out mismatch, got %0d expected %0d", digit_out, expected_digit);
          $fatal(1);
        end
      end

      @(posedge clk);
      #1;
      if (result_valid !== 1'b0) begin
        $display("ERROR: result_valid did not deassert after one cycle");
        $fatal(1);
      end
    end
  endtask
```

这样可以把检查窗口、拍点和 reset 保护一次固定，避免实现分叉。

- [ ] **Step 3: 运行 test，确认 tie-break 场景失败**

Run:
```bash
vlog "D:/Working/AI_in_verilog/fully_connected_layer.v" "D:/Working/AI_in_verilog/output_classifier.v" "D:/Working/AI_in_verilog/tb/fully_connected_with_output_classifier_tb.v" && vsim -c fully_connected_with_output_classifier_tb -do "run -all; quit -f"
```

Expected:
- FAIL
- 失败信息包含 `digit_out mismatch`

- [ ] **Step 4: 修正 tie-break 预期为真实值**

把错误预期改为：

```verilog
    run_and_check_total_latency(2'd0);
```

- [ ] **Step 5: 再加一个偏置驱动的非并列分类场景，防止只测 tie-break**

```verilog
    @(negedge clk);
    features_flat = 4'b0101;
    weights_flat = {4'b0101, 4'b1010, 4'b0101};
    bias_flat = {4'd3, 4'd0, 4'd1};
    features_valid = 1'b1;
    run_and_check_total_latency(2'd2);
```

手算：
- `class0 = 4 + 1 = 5`
- `class1 = 0 + 0 = 0`
- `class2 = 4 + 3 = 7`
- 最终应输出 `class2`

- [ ] **Step 6: 重新运行 test，确认当前所有场景通过**

Run:
```bash
vlog "D:/Working/AI_in_verilog/fully_connected_layer.v" "D:/Working/AI_in_verilog/output_classifier.v" "D:/Working/AI_in_verilog/tb/fully_connected_with_output_classifier_tb.v" && vsim -c fully_connected_with_output_classifier_tb -do "run -all; quit -f"
```

Expected:
- 当前基础/ tie-break / 偏置驱动场景全部 PASS
- `scores_valid` 与 `result_valid` 两拍级联断言全部 PASS

- [ ] **Step 7: 记录阶段结果**

如果当前执行环境是 git worktree 且仓库可用：
```bash
git add "tb/fully_connected_with_output_classifier_tb.v"
git commit -m "test: cover fc-classifier tie cases"
```

如果当前执行环境不是 git 仓库：
- 记录“非 git 环境，跳过提交”

### Task 3: 覆盖 busy-ignore、reset 与非默认参数联测

**Files:**
- Modify: `tb/fully_connected_with_output_classifier_tb.v`
- Reference: `fully_connected_layer.v:65-109`
- Reference: `tb/fully_connected_layer_tb.v:229-387`
- Reference: `docs/superpowers/specs/2026-03-19-fully-connected-with-output-classifier-design.md:191-318`

- [ ] **Step 1: 写 busy-ignore failing 场景**

加入“事务 A 合法、事务 B 在 busy 期间被忽略”的观察窗口测试，先故意写错断言。

注意：`result_count` 必须放在模块级声明区，与 `integer i;` 同级，不要放在 `initial` 或场景代码块内部，以保持 Verilog 兼容性。

```verilog
    @(negedge clk);
    features_flat = 4'b1010;
    weights_flat = {4'b0000, 4'b1100, 4'b1010};
    bias_flat = {4'd2, 4'd1, 4'd0};
    features_valid = 1'b1;

    @(posedge clk);
    #1;
    if (result_valid !== 1'b0) begin
      $display("ERROR: busy scenario result_valid asserted on sample cycle");
      $fatal(1);
    end

    @(negedge clk);
    features_flat = 4'b0000;
    weights_flat = {4'b1111, 4'b1111, 4'b1111};
    bias_flat = {4'd2, 4'd1, 4'd0};
    features_valid = 1'b1;

    @(negedge clk);
    features_valid = 1'b0;

    result_count = 0;
    for (i = 0; i < TOTAL_LATENCY + 3; i = i + 1) begin
      @(posedge clk);
      #1;
      if (result_valid === 1'b1) begin
        result_count = result_count + 1;
      end
    end
    if (result_count !== 2) begin
      $display("ERROR: busy failing baseline expected two outputs, got %0d", result_count);
      $fatal(1);
    end
```

- [ ] **Step 2: 运行 test，确认 busy-ignore 场景失败**

Run:
```bash
vlog "D:/Working/AI_in_verilog/fully_connected_layer.v" "D:/Working/AI_in_verilog/output_classifier.v" "D:/Working/AI_in_verilog/tb/fully_connected_with_output_classifier_tb.v" && vsim -c fully_connected_with_output_classifier_tb -do "run -all; quit -f"
```

Expected:
- FAIL
- 失败信息包含 `busy failing baseline expected two outputs`

- [ ] **Step 3: 修正 busy-ignore 断言为真实规格**

把 busy 场景修正为：

```verilog
    if (result_count !== 1) begin
      $display("ERROR: busy scenario expected exactly one output, got %0d", result_count);
      $fatal(1);
    end
```

并在第一次 `result_valid` 出现时同时检查“结果值正确”和“延迟拍点正确”：

```verilog
        if (i !== TOTAL_LATENCY-1) begin
          $display("ERROR: busy scenario result arrived at wrong cycle %0d", i);
          $fatal(1);
        end
        if (digit_out !== 2'd0) begin
          $display("ERROR: busy scenario output is not transaction A result: %0d", digit_out);
          $fatal(1);
        end
```

- [ ] **Step 4: 加入 reset 截断旧事务场景**

```verilog
    @(negedge clk);
    features_flat = 4'b1111;
    weights_flat = {4'b1111, 4'b1111, 4'b1111};
    bias_flat = {4'd0, 4'd0, 4'd0};
    features_valid = 1'b1;

    @(posedge clk);
    #1;
    if (result_valid !== 1'b0) begin
      $display("ERROR: reset scenario result_valid asserted on sample cycle");
      $fatal(1);
    end

    @(negedge clk);
    features_valid = 1'b0;
    #1;
    rst_n = 1'b0;

    repeat (2) begin
      @(posedge clk);
      #1;
      if (scores_valid !== 1'b0 || result_valid !== 1'b0) begin
        $display("ERROR: reset-low valid leakage detected");
        $fatal(1);
      end
    end

    @(negedge clk);
    rst_n = 1'b1;

    for (i = 0; i < TOTAL_LATENCY + 1; i = i + 1) begin
      @(posedge clk);
      #1;
      if (scores_valid !== 1'b0 || result_valid !== 1'b0) begin
        $display("ERROR: stale pre-reset transaction leaked at cycle %0d", i);
        $fatal(1);
      end
    end
```

- [ ] **Step 5: 加入 reset 后新事务恢复场景**

```verilog
    @(negedge clk);
    features_flat = 4'b0011;
    weights_flat = {4'b0000, 4'b0101, 4'b0011};
    bias_flat = {4'd2, 4'd0, 4'd1};
    features_valid = 1'b1;
    run_and_check_total_latency(2'd0);
```

手算（按 `weights_flat[c*INPUT_SIZE +: INPUT_SIZE]`，class0 取最低位段）：
- `class0 = 4 + 1 = 5`
- `class1 = 2 + 0 = 2`
- `class2 = 2 + 2 = 4`
- 最终应为 `class0`

- [ ] **Step 6: 新增非默认参数实例与对应联测场景**

在同一 testbench 中新增第二套实例：

```verilog
  localparam INPUT_SIZE_P = 5;
  localparam NUM_CLASSES_P = 4;
  localparam ACC_WIDTH_P = 5;
  localparam TOTAL_LATENCY_P = NUM_CLASSES_P + 2;

  reg rst_n_p;
  reg [INPUT_SIZE_P-1:0] features_flat_p;
  reg features_valid_p;
  reg [NUM_CLASSES_P*INPUT_SIZE_P-1:0] weights_flat_p;
  reg [NUM_CLASSES_P*ACC_WIDTH_P-1:0] bias_flat_p;
  wire [NUM_CLASSES_P*ACC_WIDTH_P-1:0] scores_flat_p;
  wire scores_valid_p;
  wire [$clog2(NUM_CLASSES_P)-1:0] digit_out_p;
  wire result_valid_p;
```

连接第二套 DUT，并新增任务：

```verilog
  task run_and_check_total_latency_p;
    input [$clog2(NUM_CLASSES_P)-1:0] expected_digit;
    begin
      @(posedge clk);
      #1;
      if (scores_valid_p !== 1'b0 || result_valid_p !== 1'b0) begin
        $display("ERROR: valid_p asserted on input sample cycle");
        $fatal(1);
      end

      @(negedge clk);
      features_valid_p = 1'b0;

      for (i = 0; i < NUM_CLASSES_P; i = i + 1) begin
        @(posedge clk);
        #1;
        if (scores_valid_p !== 1'b0 || result_valid_p !== 1'b0) begin
          $display("ERROR: valid_p asserted too early at FC run cycle %0d", i);
          $fatal(1);
        end
      end

      @(posedge clk);
      #1;
      if (scores_valid_p !== 1'b1 || result_valid_p !== 1'b0) begin
        $display("ERROR: invalid FC_p output/classifier_p pipeline boundary");
        $fatal(1);
      end

      @(posedge clk);
      #1;
      if (scores_valid_p !== 1'b0 || result_valid_p !== 1'b0) begin
        $display("ERROR: classifier_p sampling bridge cycle must keep scores_valid_p=0/result_valid_p=0");
        $fatal(1);
      end

      @(posedge clk);
      #1;
      if (scores_valid_p !== 1'b0 || result_valid_p !== 1'b1) begin
        $display("ERROR: classifier_p result not asserted two cycles after scores_valid_p");
        $fatal(1);
      end
      if (digit_out_p !== expected_digit) begin
        $display("ERROR: digit_out_p mismatch, got %0d expected %0d", digit_out_p, expected_digit);
        $fatal(1);
      end

      @(posedge clk);
      #1;
      if (result_valid_p !== 1'b0) begin
        $display("ERROR: result_valid_p did not deassert after one cycle");
        $fatal(1);
      end
    end
  endtask
```

非默认参数场景使用：

```verilog
    rst_n_p = 0;
    features_flat_p = 0;
    features_valid_p = 0;
    weights_flat_p = 0;
    bias_flat_p = 0;

    #12;
    rst_n_p = 1;

    @(negedge clk);
    features_flat_p = 5'b10101;
    weights_flat_p = {5'b11010, 5'b11111, 5'b01010, 5'b10101};
    bias_flat_p = {5'd0, 5'd4, 5'd2, 5'd0};
    features_valid_p = 1'b1;
    run_and_check_total_latency_p(2'd2);
```

手算：
- `class0 = 5`
- `class1 = 2`
- `class2 = 7`
- `class3 = 1`
- 最终应为 `class2`

- [ ] **Step 7: 运行完整回归并补最终 PASS 标记**

在 `initial` 末尾添加：

```verilog
    $display("PASS: fully_connected_layer + output_classifier integration scenarios");
    $finish;
```

Run:
```bash
vlog "D:/Working/AI_in_verilog/fully_connected_layer.v" "D:/Working/AI_in_verilog/output_classifier.v" "D:/Working/AI_in_verilog/tb/fully_connected_with_output_classifier_tb.v" && vsim -c fully_connected_with_output_classifier_tb -do "run -all; quit -f"
```

Expected:
- 所有联测场景 PASS
- 控制台出现 `PASS: fully_connected_layer + output_classifier integration scenarios`
- 不出现任何 `ERROR:` / `$fatal`

- [ ] **Step 8: 记录阶段结果**

如果当前执行环境是 git worktree 且仓库可用：
```bash
git add "tb/fully_connected_with_output_classifier_tb.v"
git commit -m "test: add fc-classifier integration coverage"
```

如果当前执行环境不是 git 仓库：
- 记录“非 git 环境，跳过提交”

## Verification Checklist

- [ ] `tb/fully_connected_with_output_classifier_tb.v` 独立存在，未污染单模块 testbench
- [ ] 基础端到端分类场景通过
- [ ] tie-break 端到端继承场景通过
- [ ] `scores_valid -> result_valid` 两拍级联断言通过
- [ ] busy-ignore 场景只产生一次最终结果
- [ ] reset 截断旧事务，且 reset 后新事务恢复正常
- [ ] 非默认参数实例联测通过
- [ ] 最终 PASS 标记输出正确

## Execution Notes for Subagents

- 先跑 Task 1，确认骨架和总延迟断言成立，再做 Task 2/3；不要一口气把所有场景堆进去。
- 如需复用已有 testbench 风格，可参考 `tb/fully_connected_layer_tb.v` 中的 busy/reset 组织方式，但不要复制无关逻辑。
- 若任何场景失败，优先检查预期值和观察窗口定义是否与规格一致，再怀疑 RTL。
- 除非规格明确要求，否则不要修改 `fully_connected_layer.v` 或 `output_classifier.v`。