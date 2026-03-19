# output_classifier 设计规格

日期：2026-03-19

## 1. 目标

实现一个最小可复用的 `output_classifier`，用于对输入的一组类别原始分数执行 argmax 分类，并在 `scores_valid` 到来后的下一拍输出分类结果。

该模块作为后续 `fully_connected_layer` 与顶层输出之间的最小分类终端，优先稳定输入分数映射、argmax 规则、tie-break 语义和输出 valid 时序，不在本轮引入 top-k、调试分数输出、signed 比较扩展或 ready/backpressure 握手。

## 2. 设计范围

本模块负责：
- 接收扁平化类别分数输入 `scores_flat`
- 在 `scores_valid=1` 时对所有类别分数做 argmax
- 在并列最大值时选择**最小索引**类别
- 在下一拍输出 `digit_out`
- 在结果输出拍拉高 `result_valid`

本模块不负责：
- 生成分类分数
- softmax / 归一化
- top-k 输出
- 最大分数值输出
- tie 异常上报
- ready/backpressure 握手
- 与 `fully_connected_layer` 的联测协议扩展

## 3. 接口定义

```verilog
module output_classifier #(
    parameter NUM_CLASSES = 10,
    parameter SCORE_WIDTH = 16
)(
    input  wire                                  clk,
    input  wire                                  rst_n,
    input  wire [NUM_CLASSES*SCORE_WIDTH-1:0]    scores_flat,
    input  wire                                  scores_valid,
    output reg  [$clog2(NUM_CLASSES)-1:0]        digit_out,
    output reg                                   result_valid
);
```

## 4. 输入与输出语义

### 4.1 输入分数语义

`scores_flat` 表示所有类别的原始分数扁平化拼接结果。

位段映射必须满足：
- `scores_flat[SCORE_WIDTH-1:0]` 对应 `class 0`
- `scores_flat[2*SCORE_WIDTH-1:SCORE_WIDTH]` 对应 `class 1`
- 一般化表达为：`scores_flat[k*SCORE_WIDTH +: SCORE_WIDTH]` 对应 `class k`

本轮所有分数按**无符号数**解释并比较。

### 4.2 输出语义

`digit_out` 表示 argmax 选出的类别索引。

仅当 `result_valid = 1` 时，`digit_out` 才是当前输入分数对应的有效分类结果。

当 `result_valid = 0` 时：
- `digit_out` 可以保持上一次值
- 下游模块不得将其当作当前拍有效结果使用

## 5. Argmax 规则

### 5.1 最大值选择

模块必须遍历全部 `NUM_CLASSES` 个分数，选择数值最大的类别索引。

逻辑等价于：

```verilog
best_score = score[0];
best_index = 0;
for (i = 1; i < NUM_CLASSES; i = i + 1) begin
    if (score[i] > best_score) begin
        best_score = score[i];
        best_index = i;
    end
end
```

### 5.2 Tie-break 规则

当多个类别分数并列最大时，必须选择**最小索引**类别。

因此比较条件必须采用严格大于：

```verilog
if (score[i] > best_score)
```

不得使用 `>=`，否则会把 tie-break 语义变成“并列最大取最大索引”。

示例：
- `class 2 = 20`
- `class 5 = 20`
- 且这是全局最大值

则输出必须为：
- `digit_out = 2`

## 6. 时序与复位语义

### 6.1 模块性质

本模块为**时序模块**：
- 当前拍组合计算 argmax 结果
- 当某一拍 `scores_valid=1` 时，该拍的 `scores_flat` 被视为一个有效输入事务并在时钟上升沿被采样
- 与该输入事务一一对应的分类结果必须在**下一拍**输出到 `digit_out`
- 同时拉高 `result_valid`
- 当 `scores_valid=0` 时，该拍 `scores_flat` 不构成有效事务，其数值可被忽略

### 6.2 Valid 时序约束

本轮的输出时序语义是**强约束**：
- 当某一拍 `scores_valid = 1` 时，当前拍 `result_valid` **不得提前拉高**
- 与该拍输入事务对应的结果在下一拍 `result_valid` **必须**拉高 1 拍
- 若某几拍 `scores_valid` 连续为 1，则 `result_valid` 也必须在后续对应拍连续为 1，并保持**每拍输入对应下一拍输出**的一一映射关系
- 若某拍之前不存在对应的有效输入事务，则该拍 `result_valid` **必须**为 0
- 不允许把同一结果维持多拍有效
- 不允许提前或延后输出结果

### 6.3 复位行为

采用与当前工程一致的异步低有效复位：

```verilog
always @(posedge clk or negedge rst_n)
```

复位时应清零：
- `digit_out`
- `result_valid`

## 7. 参数约束

### 7.1 NUM_CLASSES

`NUM_CLASSES` 必须为正整数，且应至少为 2。

默认值为 10，对应数字分类场景。

若 `NUM_CLASSES < 2`，则视为非法参数配置。实现阶段应将其视为配置错误，并在仿真/展开阶段拒绝静默通过。

### 7.2 SCORE_WIDTH

`SCORE_WIDTH` 必须为正整数。

默认值为 16。

本轮分数宽度只影响无符号比较的位宽，不引入符号位解释。

## 8. 内部实现建议

### 8.1 组合比较器 + 输出寄存器

推荐使用两部分结构：
1. 组合逻辑：从 `scores_flat` 解出各类别分数并求 `best_index`
2. 时序逻辑：在 `posedge clk` 根据 `scores_valid` 更新 `digit_out/result_valid`

### 8.2 扁平总线切片

推荐直接使用：

```verilog
scores_flat[i*SCORE_WIDTH +: SCORE_WIDTH]
```

避免额外数组转换，以保持实现最小化和可读性。

## 9. 测试策略

本轮仅做**模块级最小验证**，不做与 `fully_connected_layer` 的联测。

测试必须覆盖：
1. 基础 argmax 正确性
2. tie-break 场景（并列最大取最小索引）
3. 扁平总线切片顺序正确
4. `scores_valid` 到 `result_valid` 的 1 拍时序关系
5. reset 行为正确

### 9.1 推荐测试重点

应至少验证以下场景：
- 默认参数下基础最大值选择场景
- 至少一个并列最大场景，确认输出最小索引
- 全部类别分数相等时，输出必须为 `class 0`
- 至少一个“首尾索引并列最大”的场景，确认仍取最小索引
- 至少一个专门用于验证 `scores_flat` 位段映射的场景
- `scores_valid` 当拍不提前输出、下一拍有效、再下一拍回到无效
- 至少一个 `scores_valid` 连续多拍为 1 的场景，验证每拍输入对应下一拍输出
- reset 后重新输入分数可正常得到结果

### 9.2 暂不纳入本轮测试

本轮不要求：
- signed score 比较
- top-k 输出
- 最大分数值透出
- 与 `fully_connected_layer` 联测
- ready/backpressure
- 随机大规模回归

## 10. 设计原则

### 10.1 KISS

优先实现“扁平化分数输入 + 无符号 argmax + tie 取最小索引 + 下一拍输出”的最小分类器。

### 10.2 YAGNI

当前不增加：
- signed 比较
- top-k
- 调试分数输出
- 异常 tie 处理模式
- ready/backpressure

### 10.3 单一职责

`output_classifier` 仅负责对输入分数做分类决策；分数生成与更复杂的数据流控制应由其它模块负责。

## 11. 风险与后续演进

### 11.1 已知风险

- 若后续 `fully_connected_layer` 输出需要 signed score，则本模块需要明确 signed 比较语义
- 若后续需要输出最大分数值或 top-k，本模块接口需要扩展

### 11.2 后续处理方向

若后续集成时发现需要更强分类输出能力，可在下一版中增加：
- `max_score_out`
- signed score 支持
- top-k 输出
- tie 策略可配置化

但这些均不属于本轮最小实现范围。

## 12. 后续实现顺序建议

1. 实现 `output_classifier.v` 最小模块
2. 编写 `tb/output_classifier_tb.v` 模块级测试
3. 验证 argmax、tie-break、切片顺序与 1 拍 valid 时序
4. 在下一阶段再决定是否加入 signed 支持、调试输出或联测
