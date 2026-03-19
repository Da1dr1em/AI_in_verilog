# fully_connected_layer + output_classifier 联测设计规格

日期：2026-03-19

## 1. 目标

实现一个最小、确定、可复用的串联联测场景，用于验证 `fully_connected_layer` 与 `output_classifier` 直连后的端到端分类语义。

本轮联测的核心目标不是增加新功能，而是验证以下接口契约在串联后仍然成立：
- `fully_connected_layer` 产生的 `scores_flat` 与 `scores_valid` 能被 `output_classifier` 正确消费
- 端到端分类结果正确
- 固定事务延迟可预测且可断言
- busy 期间被上游忽略的事务不会在下游产生伪结果
- reset 不会导致旧事务跨模块泄漏

本轮优先稳定模块拼接语义、有效脉冲时序、端到端延迟与 reset 一致性，不引入更高层系统联测、ready/backpressure、随机回归或额外分类输出功能。

## 2. 设计范围

本轮联测负责：
- 在 testbench 中实例化 `fully_connected_layer` 与 `output_classifier`
- 将 `fully_connected_layer.scores_flat` 直连到 `output_classifier.scores_flat`
- 将 `fully_connected_layer.scores_valid` 直连到 `output_classifier.scores_valid`
- 从输入特征事务验证最终 `digit_out/result_valid` 的端到端行为
- 验证固定总延迟
- 验证 tie-break 语义在串联后正确继承
- 验证 busy-ignore 语义在系统输出侧仍成立
- 验证 reset 截断旧事务且 reset 后新事务可正常工作
- 验证至少一个非默认参数化联测场景

本轮联测不负责：
- 修改 `fully_connected_layer` 或 `output_classifier` 的既有功能定义
- 顶层系统集成验证
- ready/backpressure 握手
- 流水化吞吐扩展
- 权重 ROM / `$readmemb`
- signed score / signed bias 扩展
- top-k、最大分数透出或 softmax
- 随机大规模回归

## 3. 参与模块与接口关系

### 3.1 上游打分模块

`fully_connected_layer` 接口语义沿用既有规格：

```verilog
module fully_connected_layer #(
    parameter INPUT_SIZE = 1,
    parameter NUM_CLASSES = 10,
    parameter ACC_WIDTH = 16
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
```

### 3.2 下游分类模块

`output_classifier` 接口语义沿用既有规格：

```verilog
module output_classifier #(
    parameter NUM_CLASSES = 10,
    parameter SCORE_WIDTH = 16
)(
    input  wire                                clk,
    input  wire                                rst_n,
    input  wire [NUM_CLASSES*SCORE_WIDTH-1:0]  scores_flat,
    input  wire                                scores_valid,
    output reg  [(NUM_CLASSES > 1 ? $clog2(NUM_CLASSES) : 1)-1:0] digit_out,
    output reg                                                      result_valid
);
```

### 3.3 直连关系

联测中两模块按下列方式固定直连：

```verilog
fc_scores_flat  -> classifier_scores_flat
fc_scores_valid -> classifier_scores_valid
```

其中参数必须满足：
- `fully_connected_layer.NUM_CLASSES == output_classifier.NUM_CLASSES`
- `fully_connected_layer.ACC_WIDTH == output_classifier.SCORE_WIDTH`

否则分数总线位宽与类别解释将不一致，不属于本轮联测保证范围。

## 4. 联测输入与输出语义

### 4.1 输入事务语义

联测的外部输入事务由以下信号组成：
- `features_flat`
- `features_valid`
- `weights_flat`
- `bias_flat`

当某拍 `features_valid = 1` 且 `fully_connected_layer` 处于空闲态时，该拍输入被视为一笔有效事务。

该事务在本轮联测中的观察目标不是中间分数本身，而是：
- 中间 `scores_flat/scores_valid` 的协议是否正确
- 最终 `digit_out/result_valid` 是否与预期分类一致

### 4.2 中间分数语义

`fully_connected_layer` 输出的 `scores_flat` 表示一组类别原始分数，位段映射继续遵循：

```verilog
scores_flat[c*ACC_WIDTH +: ACC_WIDTH]
```

仅当 `scores_valid = 1` 时，该组分数才被视为当前事务的有效输出。

### 4.3 最终分类输出语义

`output_classifier` 输出：
- `digit_out`：最终类别索引
- `result_valid`：最终结果有效脉冲

仅当 `result_valid = 1` 时，`digit_out` 才表示当前端到端事务对应的合法分类结果。

## 5. 端到端功能语义

### 5.1 上游计分语义继承

对每个类别 `c`，`fully_connected_layer` 必须继续遵循既有规则：

```verilog
class_weights = weights_flat[c*INPUT_SIZE +: INPUT_SIZE];
match_bits    = ~(features_reg ^ class_weights);
popcount      = count_ones(match_bits);
score[c]      = popcount + bias_flat[c*ACC_WIDTH +: ACC_WIDTH];
```

联测不重新定义该算法，而是验证这些分数被下游正确消费。

### 5.2 下游分类语义继承

`output_classifier` 必须继续对整组 `scores_flat` 做无符号 argmax，并沿用如下 tie-break 规则：
- 若多个类别并列最大，则选择最小索引类别
- 比较条件必须为严格大于 `>`

联测必须验证该规则在串联后仍正确体现在最终 `digit_out` 上。

### 5.3 端到端分类定义

对一笔合法输入事务，本轮联测的端到端分类语义定义为：
1. `fully_connected_layer` 接收并锁存输入事务
2. `fully_connected_layer` 完成全部类别分数计算
3. `fully_connected_layer` 给出一拍有效的 `scores_valid`
4. 由于 `scores_valid` 来自上游寄存器输出，`output_classifier` 会在后续一个时钟沿真正采到该有效脉冲
5. `output_classifier` 再下一拍输出对应 `digit_out`
6. 同时 `result_valid` 拉高 1 拍

若最终 `digit_out` 与手工预期类别一致，则该事务端到端分类正确。

## 6. 时序与事务语义

### 6.1 固定总延迟

本轮联测将端到端延迟定义为强约束。

已知：
- `fully_connected_layer` 从输入采样到 `scores_valid` 的事务延迟为 `NUM_CLASSES + 1` 拍
- `scores_valid` 是上游寄存器输出，因此 `output_classifier` 会在后续一个时钟沿真正采到该有效脉冲
- `output_classifier` 在采到该有效脉冲后的下一拍输出 `result_valid`

因此从输入事务采样拍到最终 `result_valid` 有效拍的总延迟必须为：

- **`NUM_CLASSES + 3` 拍**

其中“输入事务采样拍”特指 `features_valid = 1` 且事务被 `fully_connected_layer` 真正接收的那个拍，不包括 busy 期间虽然 `features_valid = 1` 但未被接收的拍。

testbench 应对该延迟写出确定性断言，不允许模糊处理。

### 6.2 Valid 脉冲约束

本轮联测中，以下时序是强约束：
- 输入采样拍不得提前出现 `scores_valid`
- `fully_connected_layer` 计算期间 `scores_valid` 必须保持为 `0`
- `scores_valid` 必须只拉高 1 拍
- 在**无 reset 干预**前提下，FC 输出拍之后的第一拍应为 classifier 的采样过渡拍，此拍 `result_valid` 仍必须为 `0`
- 在**无 reset 干预**前提下，`result_valid` 必须在 `scores_valid` 拉高后的第二拍拉高 1 拍
- 在**无 reset 干预**前提下，`result_valid` 不得提前、不允许延后、不允许维持多拍
- 若没有对应完成事务，则 `result_valid` 必须为 `0`

### 6.3 busy 期间忽略输入

联测必须继承 `fully_connected_layer` 的输入接受语义：
- 模块仅在空闲态接收新事务
- busy 期间新的 `features_valid=1` 会被忽略
- 被忽略事务不会排队

跨模块联测中还必须进一步满足：
- busy 期间送入的被忽略事务，不得在 `output_classifier` 侧生成额外分类结果
- 在**仅注入事务 A（合法）与事务 B（busy 期间被忽略），且后续不再注入新的合法事务**的观察窗口内，最终只能观察到一次 `result_valid`
- 不得出现第二次 `result_valid` 或与被忽略事务对应的伪 `digit_out`

### 6.4 reset 跨模块语义

联测中的 reset 采用与工程一致的异步低有效复位：

```verilog
always @(posedge clk or negedge rst_n)
```

复位语义必须满足：
- reset 拉低后，`scores_valid = 0`
- reset 拉低后，`result_valid = 0`
- reset 期间不得出现旧事务残留输出
- reset 前已采样但尚未完成的事务，在 reset 后不得泄漏到 `scores_valid` 或 `result_valid`
- reset 释放后，新事务必须能重新开始并得到正确分类结果

## 7. 参数与联测约束

### 7.1 参数一致性约束

联测实例中的参数必须满足：

```verilog
FC_NUM_CLASSES == CLS_NUM_CLASSES
FC_ACC_WIDTH   == CLS_SCORE_WIDTH
```

推荐在联测 testbench 中显式使用同一组局部参数驱动两个实例，以避免位宽和类别含义失配。

### 7.2 既有参数合法性继承

联测不额外定义新参数规则，而是继承两个模块已有参数约束，包括但不限于：
- `fully_connected_layer.INPUT_SIZE >= 1`
- `fully_connected_layer.NUM_CLASSES >= 2`
- `fully_connected_layer.ACC_WIDTH >= $clog2(INPUT_SIZE + 1)`
- `output_classifier.NUM_CLASSES >= 2`
- `output_classifier.SCORE_WIDTH >= 1`

## 8. 推荐 testbench 结构

### 8.1 文件建议

建议新增独立联测 testbench：

- `tb/fully_connected_with_output_classifier_tb.v`

### 8.2 单一职责

该 testbench 仅负责：
- 实例化两个 DUT
- 完成中间接口直连
- 生成时钟与复位
- 送入端到端测试事务
- 对总延迟、valid 脉冲和最终分类结果进行断言

不应把联测逻辑混入已有单模块 testbench，以避免职责混杂。

### 8.3 验证风格

建议沿用当前工程已建立的风格：
- 在 `negedge clk` 驱动输入
- 在 `posedge clk` 后 `#1` 采样检查
- 使用小尺寸、可手算场景
- 使用明确的 `ERROR: ...` 信息与 `$fatal(1)`
- 所有场景通过后输出统一 PASS 标记

## 9. 测试策略

本轮仅做**双模块串联的最小联测验证**，不做更高层系统集成。

测试必须覆盖：
1. 基础端到端分类正确性
2. 端到端固定总延迟 `NUM_CLASSES + 3`
3. `scores_valid` 与 `result_valid` 的两拍级联关系（中间包含 classifier 采样过渡拍）
4. tie-break 端到端继承
5. busy 期间第二事务被忽略且不产生伪结果
6. reset 截断旧事务且 reset 后新事务可正常工作
7. 至少一个非默认参数联测场景

### 9.1 推荐覆盖场景

#### 场景 A：基础端到端分类
- 构造可手算输入特征、权重和偏置
- 验证最终 `digit_out` 正确
- 验证 `result_valid` 在 `NUM_CLASSES + 3` 拍后出现
- 验证仅出现一次有效脉冲

#### 场景 B：tie-break 端到端继承
- 构造至少两个类别得到相同最高分
- 验证最终输出为最小索引类别

#### 场景 C：busy 期间第二事务被忽略
- 先送事务 A
- busy 期间再送事务 B
- 验证最终只出现一次 `result_valid`
- 验证输出类别对应事务 A，而不是事务 B

#### 场景 D：reset 截断旧事务
- 事务已被上游采样但尚未完成时拉低 reset
- 验证 reset 期间 `scores_valid/result_valid` 都保持 0
- 验证 reset 释放后旧事务不泄漏
- 再送新事务，验证可正常得到正确分类结果

#### 场景 E：非默认参数联测
- 使用一组非默认 `INPUT_SIZE/NUM_CLASSES/ACC_WIDTH`
- 同时保证 classifier 端 `NUM_CLASSES/SCORE_WIDTH` 与之匹配
- 验证分类正确性、位段语义和总延迟仍成立

### 9.2 断言重点

联测 testbench 应重点断言：
- 从输入事务采样到 `result_valid` 的固定拍数
- `scores_valid` 只脉冲 1 拍
- `result_valid` 只脉冲 1 拍
- `digit_out` 与预期一致
- busy 被忽略事务不产生额外结果
- reset 前旧事务不在 reset 后泄漏

### 9.3 暂不纳入本轮测试

本轮不要求：
- 顶层联测
- 大规模随机测试
- 吞吐率/资源优化验证
- 连续合法 back-to-back 高负载压力测试
- ROM、文件加载或数据集驱动测试

## 10. 设计原则

### 10.1 KISS

本轮联测只验证两个既有模块拼接后的最小关键契约：
- 正确分数传递
- 正确分类
- 正确时序
- 正确 reset/busy 语义

### 10.2 YAGNI

当前不增加：
- 顶层系统复杂度
- 额外握手协议
- 扩展分类输出
- 随机化验证框架
- 功能增强型重构

### 10.3 单一职责

联测 testbench 只负责验证 `fully_connected_layer` 与 `output_classifier` 串联后的契约；各模块内部算法与单模块规则仍由各自已有规格定义。

## 11. 风险与后续演进

### 11.1 已知风险

- 若后续 `fully_connected_layer` 的输出时序改变，则联测固定延迟断言需要同步更新
- 若后续 `output_classifier` 支持 signed 比较，则端到端预期类别语义需要重定义
- 若后续系统需要连续吞吐，当前“busy 期间忽略输入”的联测语义将不再适用，需要扩展握手协议

### 11.2 后续演进方向

若后续集成需求增强，可在下一阶段增加：
- 更高层顶层联测
- signed score 端到端联测
- ready/backpressure 协议联测
- 连续事务吞吐联测
- 数据集驱动或随机回归

但这些均不属于本轮最小联测范围。

## 12. 后续实现顺序建议

1. 新建 `tb/fully_connected_with_output_classifier_tb.v`
2. 先写基础端到端 failing 场景
3. 验证固定总延迟与最终分类结果
4. 增加 tie-break、busy-ignore 与 reset 场景
5. 增加非默认参数联测场景
6. 通过后再决定是否进入更高层系统联测
