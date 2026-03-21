# binary_conv_layer + pooling_layer 联测设计规格

日期：2026-03-21

## 1. 目标

本轮只做 `binary_conv_layer -> pooling_layer` 的单通道最小功能联测。

联测目标是验证：
- `binary_conv_layer` 产生的单通道二值特征序列
- 能被 `pooling_layer` 直接 1:1 消费
- 并且在小尺寸、可手算场景下，池化输出与人工计算一致

本轮要证明的核心结论是：

> `binary_conv_layer` 输出的单通道特征序列语义，与 `pooling_layer` 对输入特征流的消费语义是兼容的。

## 2. 设计范围

本轮负责：
- 新增独立联测 testbench
- 将 `binary_conv_layer.feature_out` 直接连接到 `pooling_layer.feature_in`
- 将 `binary_conv_layer.feature_valid` 直接连接到 `pooling_layer.feature_valid`
- 选择一组小尺寸、可手算的窗口输入与卷积参数
- 对 4 个有效卷积输入事件产生的特征序列做手算断言
- 对最终池化输出做手算断言
- 验证跨模块有效信号与功能语义一致

本轮不负责：
- 与 `input_buffer` 的三级级联
- 多通道 pooling
- 多个池化窗口连续输出
- pause/reset 全覆盖联测
- 大规模参数化覆盖
- 吞吐率或性能验证
- 随机激励

本轮是最小功能闭环验证，不是更高层系统级联调。

## 3. 联测前提

本轮建立在以下前提上：
- `binary_conv_layer` 已具备单模块功能基础
- `pooling_layer` 已具备单模块功能基础
- 本轮主要验证两者接口契约是否一致，而不是重新定义模块行为

因此本轮默认：
- 不修改模块对外接口
- 不增加中间适配层
- 不重定义卷积与池化数学语义
- 只在 testbench 中验证“直接对接后是否工作正确”

## 4. 跨模块接口契约

### 4.1 固定联测参数

为了保证这轮确实是最小联测，本轮固定参数为：
- `KERNEL_SIZE = 2`
- `NUM_KERNELS = 1`
- `NUM_CHANNELS = 1`
- `INPUT_WIDTH = 2`
- `INPUT_HEIGHT = 2`

因此本轮要求 `NUM_CHANNELS` 与 `NUM_KERNELS` 相等，且二者都固定为 `1`。

本轮 pooling 输入不是多通道向量，也不是多窗口扫描，而是单通道 `2x2` 特征图形成的 1 个池化输出。

### 4.2 直接连接关系

本轮联测采用最小直连方式：
- `binary_conv_layer.feature_out` 直接连接到 `pooling_layer.feature_in`
- `binary_conv_layer.feature_valid` 直接连接到 `pooling_layer.feature_valid`

由于 `binary_conv_layer.feature_out` 位宽由 `NUM_KERNELS` 决定，而 `pooling_layer.feature_in` 位宽由 `NUM_CHANNELS` 决定，因此本轮要求两者显式参数化后位宽完全一致。

### 4.3 输出对象契约

本轮固定 `NUM_KERNELS = 1`，因此：
- 只断言 `feature_out[0]`
- 只断言 `pooled_out[0]`
- 不做多通道向量级比较

### 4.4 有效特征消费契约

当 `binary_conv_layer.feature_valid = 1` 时，表示：
- 当前 `feature_out[0]` 是一次有效卷积输出
- `pooling_layer` 应在该拍把它当作一次有效输入样本消费

本轮不额外增加桥接 valid，也不人为插入一级寄存。

### 4.5 非输出拍契约

在 pooling 尚未接收到完整 `2x2` 特征图之前：
- 允许 `feature_valid = 1`
- 但 `pooled_valid` 必须保持 `0`

本轮不在 `pooled_valid = 0` 的拍上对 `pooled_out[0]` 做数值断言。

## 5. 联测数据选择

### 5.1 最小特征图组织

本轮固定 pooling 输入目标为单通道 `2x2` 特征图。

这意味着：
- 需要驱动 4 个有效卷积输入事件
- 卷积层产生 4 个有效 `feature_out[0]`
- pooling 层据此形成唯一 1 个池化输出

### 5.2 固定卷积核参数

本轮严格沿用当前 `binary_conv_kernel` 的数学语义：

```verilog
match_bits = ~(window_in ^ weights)
match_count = sum(match_bits)
conv_out = (match_count > THRESHOLD)
```

其中对于 `KERNEL_SIZE = 2`：
- `TOTAL_BITS = 4`
- `THRESHOLD = (2 * 2) / 2 = 2`
- 因此当且仅当 `match_count >= 3` 时，`feature_out[0] = 1`

为了让 4 个卷积输出形成可区分特征图，本轮固定唯一卷积核权重为：

```text
1 0
1 1
```

按当前 RTL 的切片规则 `weights_flat[k*KERNEL_BITS +: KERNEL_BITS]`，本轮固定采用 **bit[0] 到 bit[3] 按行优先、左上到右下映射**。因此：
- top-left  -> `bit[0]`
- top-right -> `bit[1]`
- bottom-left -> `bit[2]`
- bottom-right -> `bit[3]`

据此该权重矩阵编码为：

```verilog
weights_flat = 4'b1101
```

### 5.3 四个有效卷积输入窗口

本轮直接由 testbench 驱动 4 个有效 `window_in`，按顺序为：

#### 窗口 1
```text
1 0
0 1
```
对应编码：`window_in = 4'b1001`

#### 窗口 2
```text
0 1
1 1
```
对应编码：`window_in = 4'b1110`

#### 窗口 3
```text
1 0
1 1
```
对应编码：`window_in = 4'b1101`

#### 窗口 4
```text
0 0
1 0
```
对应编码：`window_in = 4'b0100`

选择该组窗口的原因：
- 卷积输出序列不是全 1 或全 0
- 能稳定形成 `1,0,1,0` 的特征图
- 手算简单，适合做最小池化闭环

### 5.4 黄金结果表

基于上述卷积核与当前 `binary_conv_kernel` 语义，4 个有效窗口对应的单核输出 `feature_out[0]` 固定为：

| 有效窗口序号 | 窗口内容 | 与权重匹配数 | 期望 `feature_out[0]` |
| --- | --- | --- | --- |
| 1 | `1 0 / 0 1` | 3 | `1` |
| 2 | `0 1 / 1 1` | 2 | `0` |
| 3 | `1 0 / 1 1` | 4 | `1` |
| 4 | `0 0 / 1 0` | 2 | `0` |

因此卷积黄金结果序列为：

```text
1, 0, 1, 0
```

将其按输入顺序组织成单通道 `2x2` 特征图，可视为：

```text
1 0
1 0
```

如果 `pooling_layer` 按当前实现执行二值 max-pooling 语义，则唯一池化输出应为：

```text
pooled_out[0] = 1
```

## 6. 断言策略

### 6.1 时序观察点

本轮固定在：

```verilog
@(posedge clk);
#1;
```

进行断言。

同时固定 stimulus 驱动规则为：
- `window_in` 与 `window_valid` 必须在目标采样 `posedge clk` 之前的 `negedge clk` 施加
- 在该 `posedge clk` 到来前保持稳定
- 不允许在同一个 `posedge clk` 上沿瞬间改动输入

在该拍点检查：
- `feature_valid`
- `feature_out[0]`
- `pooled_valid`
- `pooled_out[0]`

### 6.2 非输出拍断言

对于前 3 个有效卷积输入事件，必须检查：
- `feature_valid = 1`
- `feature_out[0]` 与黄金值一致
- `pooled_valid = 0`

也就是说，在 pooling 尚未攒满完整 `2x2` 特征图前，不允许提前输出池化结果。

### 6.3 输出拍断言

对于第 4 个有效卷积输入事件，必须检查：
- `feature_valid = 1`
- `feature_out[0]` 与黄金值一致
- `pooled_valid = 1`
- `pooled_out[0] = 1`

### 6.4 事件计数组织

testbench 应维护有效特征事件计数器，例如：
- `feature_count`
- `next_feature_count`

所有断言都按“第几个有效特征事件”组织，以防 off-by-one。

## 7. 实现边界

本轮实现边界严格控制为：

1. 只新增最小联测 testbench，建议文件名为：
   - `tb/binary_conv_with_pooling_layer_tb.v`
2. 不修改：
   - `binary_conv_layer.v`
   - `binary_conv_kernel.v`
   - `pooling_layer.v`
3. 只做单通道、单池化输出闭环
4. 只做功能正确性

如果联测失败，应先排查：
- `feature_out` 序列是否与黄金表一致
- `pooling_layer` 对 `feature_valid` 的消费节奏是否与假设一致
- 第 4 个有效特征事件是否正好对应唯一池化输出

## 8. 完成判定

本轮可判定完成的条件是：

1. 新 testbench 能独立编译运行
2. 4 个有效卷积输入事件全部通过断言
3. 前 3 个事件 `pooled_valid = 0`
4. 第 4 个事件 `pooled_valid = 1`
5. 第 4 个事件 `pooled_out[0] = 1`
6. 仿真结束输出统一 PASS 标记

这就是本轮 `binary_conv_layer -> pooling_layer` 的最小设计闭环。
