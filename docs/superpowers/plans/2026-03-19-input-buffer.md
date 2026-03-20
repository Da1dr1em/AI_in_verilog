# input_buffer Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 将现有 `input_buffer` 收敛为符合 valid-only 滑窗契约的稳定模块，并通过独立 testbench 验证窗口位序、暂停、reset、帧结束与参数化行为。

**Architecture:** 保持 `input_buffer.v` 的模块接口不变，先新增独立 `tb/input_buffer_tb.v`，用 判定性 tests 压现有实现，再根据失败证据最小修正或重构内部逻辑。验证风格沿用当前工程习惯：`negedge clk` 驱动输入、`posedge clk` 后 `#1` 采样断言，所有场景使用可手算的小尺寸参数与明确的 `ERROR: ...` 输出。

**Tech Stack:** Verilog HDL、ModelSim/QuestaSim（`vlog` / `vsim`）、Git、Superpowers TDD workflow

---

## File Structure

- Modify: `input_buffer.v`
  - 责任：实现 valid-only 滑窗缓存、窗口输出、暂停、reset 与帧结束语义
- Create: `tb/input_buffer_tb.v`
  - 责任：独立验证 `input_buffer` 的规格契约，不混入卷积层或更高层联测
- Reference: `docs/superpowers/specs/2026-03-19-input-buffer-design.md`
  - 责任：作为实现与断言的唯一规格来源
- Reference: `tb/fully_connected_layer_tb.v`
  - 责任：参考工程既有 testbench 风格（`negedge` 驱动、`posedge + #1` 采样、明确错误信息）

## Implementation Notes

- 接口保持现状，不新增 ready/backpressure，不调整端口列表。
- `window_valid=0` 时，testbench 不对 `window_out` 做值断言。
- 本轮合法参数范围以 spec 为准，尤其是 `IMAGE_WIDTH * IMAGE_HEIGHT <= 1024`。
- 先写 判定性 tests，再根据失败证据决定修正还是重构；不要先主观“清理”实现。
- 每个任务结束后运行对应最小验证命令，并创建一个小而原子的 commit。

### Task 1: 搭建独立 testbench 并固定基础窗口契约

**Files:**
- Create: `tb/input_buffer_tb.v`
- Reference: `docs/superpowers/specs/2026-03-19-input-buffer-design.md`
- Reference: `tb/fully_connected_layer_tb.v`

- [ ] **Step 1: 写基础 判定性 testbench 骨架**

```verilog
`timescale 1ns/1ps

module input_buffer_tb;
  localparam IMAGE_WIDTH = 3;
  localparam IMAGE_HEIGHT = 3;
  localparam KERNEL_SIZE = 2;

  reg clk;
  reg rst_n;
  reg pixel_in;
  reg pixel_valid;
  wire [KERNEL_SIZE*KERNEL_SIZE-1:0] window_out;
  wire window_valid;
  wire [9:0] pixel_cnt;
  wire image_done;

  input_buffer #(
    .IMAGE_WIDTH(IMAGE_WIDTH),
    .IMAGE_HEIGHT(IMAGE_HEIGHT),
    .KERNEL_SIZE(KERNEL_SIZE)
  ) dut (
    .clk(clk),
    .rst_n(rst_n),
    .pixel_in(pixel_in),
    .pixel_valid(pixel_valid),
    .window_out(window_out),
    .window_valid(window_valid),
    .pixel_cnt(pixel_cnt),
    .image_done(image_done)
  );

  always #5 clk = ~clk;
endmodule
```

- [ ] **Step 2: 增加基础窗口形成场景并固定首个有效窗口断言**

在 `3x3` 图像、`2x2` kernel 下，按行优先输入如下像素：

```text
1 0 1
0 1 1
1 0 0
```

为第一个完整窗口写出明确断言。第一个有效窗口应在采到 `(1,1)` 后出现，其 2x2 内容为：

```text
1 0
0 1
```

按行优先展开后应为：

```verilog
4'b1001
```

场景断言示例：

```verilog
@(posedge clk);
#1;
if (window_valid !== 1'b1) begin
  $display("ERROR: first complete window must assert window_valid");
  $fatal(1);
end
if (window_out !== 4'b1001) begin
  $display("ERROR: first complete window mismatch expected=1001 got=%b", window_out);
  $fatal(1);
end
```

- [ ] **Step 3: 运行 testbench，确认基础断言具备判定能力**

Run:
```bash
vlog "D:/Working/AI_in_verilog/input_buffer.v" "D:/Working/AI_in_verilog/tb/input_buffer_tb.v" && vsim -c input_buffer_tb -do "run -all; quit -f"
```

Expected:
- 若仿真失败或基础窗口断言失败，记录失败点并进入下一步扩展覆盖
- 若当前实现恰好通过该最小断言集，也继续进入下一步补充“连续窗口滑动”断言，以扩大规格覆盖面

- [ ] **Step 4: 补充连续窗口滑动断言并固定窗口位序**

继续在同一 `3x3`/`2x2` 场景下，对第二个、第三个、第四个完整窗口写出手算断言：

```text
窗口 2（采到 (1,2)）：
0 1
1 1
=> 4'b1110

窗口 3（采到 (2,1)）：
0 1
1 0
=> 4'b0110

窗口 4（采到 (2,2)）：
1 1
0 0
=> 4'b0011
```

每个窗口都要单独断言：
- `window_valid=1`
- `window_out` 与手算一致

- [ ] **Step 5: 重新运行 testbench，确认基础契约覆盖稳定**

Run:
```bash
vlog "D:/Working/AI_in_verilog/input_buffer.v" "D:/Working/AI_in_verilog/tb/input_buffer_tb.v" && vsim -c input_buffer_tb -do "run -all; quit -f"
```

Expected:
- 断言结果稳定、可复现
- 若有失败，失败信息能指向“窗口形成时机”或“窗口位序/内容”问题，而不是 testbench 自身歧义
- 若已通过，也能作为后续扩展场景的可靠基线

- [ ] **Step 6: Commit**

```bash
git add tb/input_buffer_tb.v
git commit -m "test: add input_buffer sliding window checks"
```

### Task 2: 让 input_buffer 满足基础 valid-only 滑窗语义

**Files:**
- Modify: `input_buffer.v`
- Test: `tb/input_buffer_tb.v`
- Reference: `docs/superpowers/specs/2026-03-19-input-buffer-design.md`

- [ ] **Step 1: 根据判定性证据判断现有实现是否存在规格偏差**

重点检查以下位置是否与规格冲突：
- `window_valid` 形成条件
- `window_out` 的位映射方向
- 当前采样像素是否位于窗口右下角
- 行缓存/当前行移位是否在 `posedge + #1` 观察点满足窗口内容预期

若发现偏差，把判断记录到 `tb/input_buffer_tb.v` 对应场景上方的行内注释中，格式固定为：

```verilog
// Root cause note: current implementation reverses row-major bit ordering.
```

或：

```verilog
// Root cause note: current implementation asserts window_valid before a full window exists.
```

若当前基础场景未发现偏差，则记录：

```verilog
// Root cause note: no deviation observed in current basic window scenarios.
```

- [ ] **Step 2: 仅在发现规格偏差时做最小实现修正**

若 Step 1 发现偏差，则按规格实现以下逻辑：

```verilog
window_valid <= pixel_valid && (row >= KERNEL_SIZE-1) && (col >= KERNEL_SIZE-1);
```

并确保在有效窗口拍：

```verilog
window_out[r*KERNEL_SIZE + c]
```

严格对应窗口左上到右下的行优先展开。

如果现有内部结构难以保持语义清晰，可直接重构 `input_buffer.v` 内部数据组织，但：
- 端口列表不变
- 不引入额外功能
- 不把卷积/系统行为混进来

若 Step 1 未发现偏差，则本步骤跳过，不主动修改 RTL。

- [ ] **Step 3: 运行基础 testbench，确认窗口形成与位序通过**

Run:
```bash
vlog "D:/Working/AI_in_verilog/input_buffer.v" "D:/Working/AI_in_verilog/tb/input_buffer_tb.v" && vsim -c input_buffer_tb -do "run -all; quit -f"
```

Expected:
- 基础窗口形成与连续滑动断言通过
- 不再出现首个有效窗口时机错误、位序错误或窗口内容错位

- [ ] **Step 4: 把测试中暴露但尚未覆盖的基础行为补成断言**

在 `tb/input_buffer_tb.v` 中增加以下基础断言：
- 在首个完整窗口形成前，`window_valid` 必须始终为 `0`
- `window_valid=0` 的拍不对 `window_out` 做值断言
- 仅在完整窗口拍对 `window_out` 检查

示例：

```verilog
if (window_valid !== 1'b0) begin
  $display("ERROR: window_valid must stay low before first complete window");
  $fatal(1);
end
```

- [ ] **Step 5: 再次运行 testbench，确认基础语义闭环**

Run:
```bash
vlog "D:/Working/AI_in_verilog/input_buffer.v" "D:/Working/AI_in_verilog/tb/input_buffer_tb.v" && vsim -c input_buffer_tb -do "run -all; quit -f"
```

Expected:
- 所有基础窗口相关场景 PASS
- 输出日志中无新的时序歧义或 testbench 假设不一致问题

- [ ] **Step 6: Commit**

```bash
git add input_buffer.v tb/input_buffer_tb.v
git commit -m "fix: align input_buffer with valid-only window contract"
```

### Task 3: 补齐暂停、image_done、reset 与边界参数场景

**Files:**
- Modify: `tb/input_buffer_tb.v`
- Modify: `input_buffer.v` (only if test evidence requires)
- Reference: `docs/superpowers/specs/2026-03-19-input-buffer-design.md`

- [ ] **Step 1: 写暂停拍 判定性 场景**

在已输入部分像素后插入若干 `pixel_valid=0` 拍，并断言：

```verilog
if (window_valid !== 1'b0) begin
  $display("ERROR: pause cycle must not assert window_valid");
  $fatal(1);
end
if (image_done !== 1'b0) begin
  $display("ERROR: pause cycle must not assert image_done");
  $fatal(1);
end
```

同时记录暂停前后下一个有效窗口仍应对应正确几何位置。

- [ ] **Step 2: 写 `image_done` 判定性 场景**

对 `3x3` 基础图像的最后一个像素拍写断言：

```verilog
if (image_done !== 1'b1) begin
  $display("ERROR: image_done must assert on final pixel");
  $fatal(1);
end
```

并在下一拍断言：

```verilog
if (image_done !== 1'b0) begin
  $display("ERROR: image_done must deassert after one cycle");
  $fatal(1);
end
```

- [ ] **Step 3: 写 reset 判定性 场景**

在窗口形成前或形成过程中拉低 `rst_n`，断言：
- reset 期间 `window_valid=0`
- reset 期间 `image_done=0`
- reset 后重新输入时，旧历史不会污染新窗口

示例：

```verilog
rst_n = 1'b0;
#1;
if (window_valid !== 1'b0 || image_done !== 1'b0) begin
  $display("ERROR: outputs must stay low during reset");
  $fatal(1);
end
```

- [ ] **Step 4: 增加参数边界场景**

在同一个 testbench 中再实例化至少一组边界参数：

```verilog
localparam IMAGE_WIDTH_P = 1;
localparam IMAGE_HEIGHT_P = 1;
localparam KERNEL_SIZE_P = 1;
```

或：

```verilog
localparam IMAGE_WIDTH_P = 4;
localparam IMAGE_HEIGHT_P = 3;
localparam KERNEL_SIZE_P = 3;
```

至少覆盖：
- `KERNEL_SIZE=1`：每个有效像素拍都应产生 `1x1` 窗口
- `IMAGE_WIDTH == KERNEL_SIZE` 或 `IMAGE_HEIGHT == KERNEL_SIZE`：验证首个完整窗口时机

- [ ] **Step 5: 增加连续两帧无 reset 场景**

在第一帧 `image_done` 后直接开始第二帧输入，验证：
- 第二帧从起点重新建立窗口
- 第一帧历史不会污染第二帧第一个有效窗口

手算一个第二帧首个有效窗口并写死断言。

- [ ] **Step 6: 运行完整 testbench，确认所有场景通过**

Run:
```bash
vlog "D:/Working/AI_in_verilog/input_buffer.v" "D:/Working/AI_in_verilog/tb/input_buffer_tb.v" && vsim -c input_buffer_tb -do "run -all; quit -f"
```

Expected:
- 输出统一 PASS 标记
- 基础窗口、暂停、`image_done`、reset、参数边界、两帧连续输入全部通过

- [ ] **Step 7: 仅在测试证明需要时修正 RTL**

如果上述任一场景失败，只做与失败直接相关的最小修正，例如：
- 暂停拍仍重复产生 `window_valid`
- `image_done` 提前/延后/多拍
- reset 后残留旧窗口上下文
- 边界参数下窗口时机错误

修正后立即重跑完整验证，不捆绑无关重构。

- [ ] **Step 8: 再次运行完整 testbench，确认修正后全绿**

Run:
```bash
vlog "D:/Working/AI_in_verilog/input_buffer.v" "D:/Working/AI_in_verilog/tb/input_buffer_tb.v" && vsim -c input_buffer_tb -do "run -all; quit -f"
```

Expected:
- 完整场景全通过
- 不引入对 Task 2 基础窗口语义的回归破坏

- [ ] **Step 9: Commit**

```bash
git add input_buffer.v tb/input_buffer_tb.v
git commit -m "test: cover input_buffer pause reset and frame boundaries"
```

### Task 4: 做最终验证并整理交付状态

**Files:**
- Verify: `input_buffer.v`
- Verify: `tb/input_buffer_tb.v`
- Reference: `docs/superpowers/specs/2026-03-19-input-buffer-design.md`

- [ ] **Step 1: 运行最终完整仿真验证**

Run:
```bash
vlog "D:/Working/AI_in_verilog/input_buffer.v" "D:/Working/AI_in_verilog/tb/input_buffer_tb.v" && vsim -c input_buffer_tb -do "run -all; quit -f"
```

Expected:
- 退出码正常
- testbench 输出统一 PASS 标记
- 无 `ERROR:` 信息

- [ ] **Step 2: 对照规格做逐条核对**

按 `docs/superpowers/specs/2026-03-19-input-buffer-design.md` 检查以下条目已被测试或实现覆盖：
- valid-only 语义
- 当前像素位于窗口右下角
- 行优先位展开
- 暂停拍 `window_valid=0`
- 最后一像素拍 `image_done=1`
- reset 不泄漏旧上下文
- 合法边界参数场景

把未覆盖项显式记录出来；若无遗漏，再进入下一步。

- [ ] **Step 3: 如有必要，补最小缺口测试并重跑**

如果步骤 2 发现某个规格条目没有对应断言，则补一条最小断言，再运行：

```bash
vlog "D:/Working/AI_in_verilog/input_buffer.v" "D:/Working/AI_in_verilog/tb/input_buffer_tb.v" && vsim -c input_buffer_tb -do "run -all; quit -f"
```

Expected:
- 新增断言通过
- 不破坏已有场景

- [ ] **Step 4: Commit**

```bash
git add input_buffer.v tb/input_buffer_tb.v
git commit -m "test: finalize input_buffer spec coverage"
```
