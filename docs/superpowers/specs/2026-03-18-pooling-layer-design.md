# pooling_layer 设计规格

日期：2026-03-18

## 1. 目标

实现一个最小可复用的 `pooling_layer`，用于对上游卷积层输出的多通道二值特征流执行 **2×2 max pooling / stride=2 / valid pooling**。

该模块作为 `binary_conv_layer` 与后续卷积/展平模块之间的第一版池化封装，优先稳定流式接口、有效输出时机和多通道并行语义，不在本轮引入 padding、坐标输出、ready 握手或可配置池化模式。

## 2. 设计范围

本模块负责：
- 接收逐拍输入的多通道二值特征 `feature_in`
- 在 `feature_valid=1` 时按 row-major 顺序消费输入特征点
- 在模块内部完成 2×2 max pooling / stride=2 的时序缓存与归约
- 对每个通道独立执行池化
- 在完整 2×2 窗口形成时输出 `pooled_out`
- 在输出拍拉高 `pooled_valid`

本模块不负责：
- padding
- 非 2×2 的池化窗口
- 非 2 的 stride
- average pooling
- 坐标输出（`x/y`）
- ready/backpressure 握手
- feature map 全图缓存
- 与上游模块的联测协议扩展

## 3. 接口定义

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
```

## 4. 输入与输出语义

### 4.1 输入特征语义

`feature_in` 表示**一个空间位置上**的全部通道二值特征位。

输入必须按特征图的 **row-major** 顺序逐点到达：
- 先从上到下按行
- 每一行内从左到右
- 每个有效输入拍对应一个空间位置 `(row, col)`

仅当 `feature_valid = 1` 时，该拍输入才被模块消费并用于池化。

### 4.2 输出特征语义

`pooled_out` 表示一个完整 2×2 池化窗口对应的多通道池化结果。

池化输出序列必须按**池化后特征图的 row-major 顺序**产生：
- 先输出池化后第 0 行，从左到右
- 再输出池化后第 1 行，从左到右
- 依此类推

仅当 `pooled_valid = 1` 时，`pooled_out` 才是有效结果。

当 `pooled_valid = 0` 时：
- `pooled_out` 可以保持上一次值
- 下游模块不得将其当作有效池化输出使用

## 5. 池化规则

### 5.1 窗口与步长

本轮设计固定为：
- 池化窗口：2×2
- 步长：2
- 模式：valid pooling

因此，只有完整的 2×2 窗口才会产生输出。

### 5.2 二值 max pooling 语义

由于输入特征为二值 `{0,1}`，对每个通道而言：

```verilog
max(a, b, c, d) == a | b | c | d
```

因此本模块对每个通道的池化可实现为四个输入位的 OR 归约。

### 5.3 valid pooling 边界语义

本轮不做边界补零。

如果 `INPUT_WIDTH` 或 `INPUT_HEIGHT` 为奇数，则：
- 最后一列或最后一行中无法构成完整 2×2 窗口的输入将被自然丢弃
- 不输出残缺窗口结果

## 6. 内部实现结构

### 6.1 总体结构

推荐使用最小状态实现，将 2×2 max pooling 分解为：
1. 当前行 2 个相邻像素的横向 OR
2. 与上一行对应 2 列块结果再做一次 OR

即：

```verilog
pooled_out = prev_row_pair_or | curr_row_pair_or
```

其中所有 OR 都是按通道并行进行。

### 6.2 行列位置跟踪

模块内部维护当前输入样本的逻辑位置：
- `row_cnt`
- `col_cnt`

输入契约必须满足：
- 每一帧必须提供恰好 `INPUT_WIDTH * INPUT_HEIGHT` 个 `feature_valid = 1` 的输入样本
- 这些有效样本必须严格按特征图的 row-major 顺序到达
- 本轮不引入独立的 `frame_start/frame_end` 信号，因此计数器回卷是唯一的帧边界定义

更新规则：
- 仅在 `feature_valid = 1` 时推进
- `col_cnt` 到 `INPUT_WIDTH-1` 后回到 0，并推动 `row_cnt + 1`
- `row_cnt` 到 `INPUT_HEIGHT-1` 后回到 0，视为下一帧重新开始

### 6.3 横向两点归约

对每一行，按列两两配对：
- 当列为偶数时，缓存当前输入为左半窗口值
- 当列为奇数时，将当前输入与之前缓存值做 OR，得到该行对应 2 列块的归约结果

该结果记为 `row_pair_or`。

### 6.4 跨行配对

需要保存上一行在每个 2 列块上的 `row_pair_or` 结果。

因此模块内部需要一个按池化列索引组织的行缓冲：
- 索引可视为 `pool_col_idx = col_cnt >> 1`
- 元素宽度为 `NUM_CHANNELS`
- 缓冲深度必须等于 `INPUT_WIDTH / 2` 的整数下取整，即 `floor(INPUT_WIDTH / 2)`

处理规则：
- 偶数行上的 `row_pair_or` 写入行缓冲
- 奇数行上的 `row_pair_or` 与对应缓冲值再做 OR，生成最终 `pooled_out`

### 6.5 输出时机

只有当以下条件同时满足时才输出有效池化结果：
- `feature_valid = 1`
- 当前行为奇数行
- 当前列为奇数列

即当前输入点是某个完整 2×2 池化窗口的右下角。

在该拍：
- `pooled_out` 更新为窗口池化结果
- `pooled_valid = 1`

其余拍：
- `pooled_valid = 0`

## 7. 时序与复位语义

### 7.1 模块性质

本模块为**时序模块**，与纯组合的 `binary_conv_layer` 不同。

原因：
- 2×2/stride=2 的流式池化需要跨拍缓存
- 必须使用寄存器保存前一行与前一列相关中间结果

### 7.2 valid 语义

- `feature_valid = 1`：当前输入点有效，模块消费该输入并推进内部状态
- `feature_valid = 0`：当前输入点无效，模块不应错误推进行列状态，也不应产生 `pooled_valid`

### 7.3 输出约定

本轮的输出时序语义是**强约束**：

- `pooled_valid` **必须**仅在形成完整 2×2 窗口的当拍拉高 1 拍
- 除该拍以外，`pooled_valid` **必须**为 0
- 不允许将一个池化结果维持为多拍有效
- 不允许将 `pooled_valid` 延后一拍或提前一拍

在 `pooled_valid = 0` 时：
- `pooled_out` 允许保持最近一次有效输出值
- 下游只应在 `pooled_valid = 1` 时采样

### 7.4 复位行为

采用与当前工程一致的异步低有效复位：

```verilog
always @(posedge clk or negedge rst_n)
```

复位时应清零：
- `row_cnt`
- `col_cnt`
- 横向缓存寄存器
- 上一行归约缓冲
- `pooled_out`
- `pooled_valid`

## 8. 参数约束

### 8.1 NUM_CHANNELS

`NUM_CHANNELS` 必须为正整数。

它通常与上游 `binary_conv_layer.NUM_KERNELS` 对应，但本模块本身不强耦合到卷积层实现。

### 8.2 INPUT_WIDTH / INPUT_HEIGHT

`INPUT_WIDTH` 与 `INPUT_HEIGHT` 必须满足：
- 均为正整数
- 且 `INPUT_WIDTH >= 2`
- 且 `INPUT_HEIGHT >= 2`

本轮至少应验证：
- 一个最小偶数尺寸场景（例如 4×4）
- 一个非默认多通道场景

## 9. 测试策略

本轮仅做**模块级最小验证**，不做与 `binary_conv_layer` 的联测。

测试必须覆盖：
1. 基础 2×2 池化正确性
2. `pooled_valid` 的输出时机正确
3. 多通道并行池化互不干扰
4. `feature_valid = 0` 时不应错误推进行列状态或产生输出

### 9.1 推荐测试重点

应至少验证以下场景：
- `NUM_CHANNELS = 2`、`INPUT_WIDTH = 4`、`INPUT_HEIGHT = 4` 的基础场景
- 一个 4×4 特征图输入后，恰好得到 2×2 共 4 次有效输出
- 每个输出值等于对应 2×2 区域的按位 OR
- 中间插入 `feature_valid = 0` 拍时，状态不前进，输出节奏不被破坏
- 至少一个非默认通道数场景（例如 `NUM_CHANNELS = 4`）

### 9.2 暂不纳入本轮测试

本轮不要求：
- 与 `binary_conv_layer` 联测
- padding 场景
- 奇数尺寸边界扩展策略
- ready/backpressure
- 随机大规模回归

## 10. 设计原则

### 10.1 KISS

优先实现“流式输入 + 2×2/stride=2 + valid pooling + 单拍有效输出”的最小池化模块，不提前引入复杂模式切换。

### 10.2 YAGNI

当前不增加：
- padding 配置
- average pooling
- 可配置 stride
- 坐标输出
- ready 握手
- 多帧控制协议

### 10.3 单一职责

`pooling_layer` 仅负责流式池化；上游卷积负责特征生成，下游模块负责进一步消费池化结果，职责边界清晰。

## 11. 风险与后续演进

### 11.1 已知风险

- 若后续需要支持 odd-sized 特征图的边界策略，本实现需要明确扩展规则
- 若后续需要更复杂的流水线握手，本实现需增加 ready/backpressure 机制

### 11.2 后续处理方向

若后续集成时发现需要更强控制能力，可在下一版中增加：
- padding 模式
- 输出坐标
- frame 边界标记
- 可配置池化窗口与 stride

但这些均不属于本轮最小实现范围。

## 12. 后续实现顺序建议

1. 实现 `pooling_layer.v` 最小模块
2. 编写 `tb/pooling_layer_tb.v` 模块级测试
3. 验证 2×2 OR 语义、多通道并行和 `pooled_valid` 输出时机
4. 在下一阶段再决定是否加入联测、坐标或更复杂控制
