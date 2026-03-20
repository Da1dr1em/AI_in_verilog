# input_buffer + binary_conv_layer 联测设计规格

日期：2026-03-20

## 1. 目标

本轮只做 `input_buffer -> binary_conv_layer` 的最小功能联测。

联测目标是验证：
- `input_buffer` 产生的 valid-only 滑动窗口
- 能被 `binary_conv_layer` 直接 1:1 消费
- 并且在小尺寸、可手算场景下，卷积输出与人工计算一致

本轮要证明的核心结论是：

> `input_buffer` 输出的窗口语义，与 `binary_conv_layer` 对窗口输入的消费语义是兼容的。

## 2. 设计范围

本轮负责：
- 新增独立联测 testbench
- 将 `input_buffer.window_out` 直接连接到 `binary_conv_layer` 的窗口输入
- 将 `input_buffer.window_valid` 直接连接到 `binary_conv_layer` 的输入有效信号
- 选择一组小尺寸、可手算的图像与卷积参数
- 对每个有效窗口对应的卷积输出做手算断言
- 验证跨模块位序与功能语义一致

本轮不负责：
- 更高层 top-level 集成
- 与 `pooling_layer` 的继续级联
- pause/reset 全覆盖联测
- 大规模参数化覆盖
- 吞吐率或流水线容量验证
- 性能优化

本轮是功能闭环验证，不是系统级联调。

## 3. 联测前提

本轮建立在以下前提上：
- `input_buffer` 已按 valid-only 规格实现
- `binary_conv_layer` 已具备单模块功能基础
- 本轮主要验证两者接口契约是否一致，而不是重新定义模块行为

因此本轮默认：
- 不修改模块对外接口
- 不增加中间适配层
- 不重定义卷积数学语义
- 只在 testbench 中验证“直接对接后是否工作正确”

## 4. 跨模块接口契约

### 4.1 固定联测参数

为了保证这轮确实是最小联测，本轮固定参数为：
- `IMAGE_WIDTH = 3`
- `IMAGE_HEIGHT = 3`
- `KERNEL_SIZE = 2`
- `NUM_KERNELS = 1`

因此本轮联测对象不是多核向量，而是单卷积核输出 `feature_out[0]`。

### 4.2 直接连接关系

本轮联测采用最小直连方式：
- `input_buffer.window_out` 直接连接到 `binary_conv_layer.window_in`
- `input_buffer.window_valid` 直接连接到 `binary_conv_layer.window_valid`
- `binary_conv_layer.feature_valid` 作为卷积层输出有效标记使用

### 4.3 位序兼容契约

`input_buffer.window_out` 的展开顺序是：
- 行优先
- 左上到右下

`binary_conv_layer` 当前实现将 `window_in` 原样送入 `binary_conv_kernel`，因此联测中要求其对输入窗口的位解释也必须按同一顺序消费。

如果联测失败，位序兼容性是首要排查点。

### 4.4 权重分段与输出对象契约

`binary_conv_layer` 当前接口为：

```verilog
input  wire [NUM_KERNELS*KERNEL_SIZE*KERNEL_SIZE-1:0] weights_flat,
output wire [NUM_KERNELS-1:0]                          feature_out,
output wire                                            feature_valid
```

本轮固定 `NUM_KERNELS = 1`，因此：
- 只断言 `feature_out[0]`
- `weights_flat[0 +: KERNEL_SIZE*KERNEL_SIZE]` 就是唯一卷积核权重
- 不做多核向量级比较

### 4.5 有效窗口消费契约

当 `input_buffer.window_valid = 1` 时，表示：
- 当前 `window_out` 是完整窗口
- `binary_conv_layer` 应在该拍把它当作一次有效输入样本消费
- `feature_valid` 必须与 `window_valid` 同拍对齐，因为当前实现中：

```verilog
assign feature_valid = window_valid;
```

本轮不额外增加桥接 valid，也不人为插入一级寄存。

### 4.6 无效拍输出契约

当 `window_valid = 0` 时：
- 本轮不对 `feature_out[0]` 做数值断言
- 只检查 `feature_valid = 0`

也就是说，本轮只在有效窗口事件上检查卷积输出值。

## 5. 联测数据选择

### 5.1 图像与窗口参数

本轮固定最小联测参数为：
- `IMAGE_WIDTH = 3`
- `IMAGE_HEIGHT = 3`
- `KERNEL_SIZE = 2`

在该参数下，`input_buffer` 会产生 4 个有效 `2x2` 窗口，足够构成最小闭环。

### 5.2 输入图像

联测输入图像固定为：

```text
1 0 1
0 1 1
1 0 0
```

按行优先输入顺序为：

```text
(0,0)=1, (0,1)=0, (0,2)=1,
(1,0)=0, (1,1)=1, (1,2)=1,
(2,0)=1, (2,1)=0, (2,2)=0
```

### 5.3 四个有效窗口

有效窗口依次为：

#### 窗口 1
```text
1 0
0 1
```

#### 窗口 2
```text
0 1
1 1
```

#### 窗口 3
```text
0 1
1 0
```

#### 窗口 4
```text
1 1
0 0
```

选择该图样的原因：
- 四个窗口互不相同
- 能暴露位序翻转、滑窗错位和窗口消费错位
- 不会因为数据过于对称而掩盖错误

## 6. 卷积预期与断言策略

### 6.1 固定卷积核参数

本轮不重新定义 `binary_conv_layer` 的数学语义，而是严格沿用当前 `binary_conv_kernel` 语义：

```verilog
match_bits = ~(window_in ^ weights)
match_count = sum(match_bits)
conv_out = (match_count > THRESHOLD)
```

其中对于 `KERNEL_SIZE = 2`：
- `TOTAL_BITS = 4`
- `THRESHOLD = (2 * 2) / 2 = 2`
- 因此当且仅当 `match_count >= 3` 时，`feature_out[0] = 1`

为了保证四个窗口的结果可区分，本轮固定唯一卷积核权重为：

```text
1 0
1 1
```

按行优先、左上到右下展开后：

```verilog
weights_flat = 4'b1101
```

### 6.2 黄金结果表

基于上述卷积核与当前 `binary_conv_kernel` 语义，四个有效窗口对应的单核输出 `feature_out[0]` 固定为：

| 有效窗口序号 | 窗口内容 | 与权重匹配数 | 期望 `feature_out[0]` |
| --- | --- | --- | --- |
| 1 | `1 0 / 0 1` | 3 | `1` |
| 2 | `0 1 / 1 1` | 2 | `0` |
| 3 | `0 1 / 1 0` | 1 | `0` |
| 4 | `1 1 / 0 0` | 1 | `0` |

因此黄金结果序列为：

```text
window #1 -> feature_out[0] = 1
window #2 -> feature_out[0] = 0
window #3 -> feature_out[0] = 0
window #4 -> feature_out[0] = 0
```

该黄金表是 testbench 断言的唯一依据，执行时不应再临时推导。

### 6.3 断言主坐标

本轮联测断言的主坐标不是“第几个输入像素”，而是：

> 第几个有效窗口事件

也就是说：
- 每当 `input_buffer.window_valid = 1`
- 就认为出现一个新的有效窗口事件
- testbench 使用 `window_count` 记录第 1、2、3、4 个有效窗口
- 按窗口事件序号断言 `feature_valid` 与 `feature_out[0]`

### 6.4 断言内容

对每个有效窗口事件，至少断言：
- `feature_valid = 1`
- 当前卷积输出 `feature_out[0]` 等于黄金结果表
- 输出顺序与窗口出现顺序一致

## 7. 时序观察点

本轮联测沿用当前工程稳定 testbench 风格：
- `negedge clk` 驱动输入像素
- `posedge clk` 采样模块输入
- `posedge clk + #1` 检查输出

观察基准统一为：
- `input_buffer` 在该拍形成的 `window_out/window_valid`
- `binary_conv_layer` 在该拍对应的 `feature_valid/feature_out[0]`
- 都在 `posedge + #1` 的检查点上判断

### 7.1 本轮固定拍点口径

由于当前 `binary_conv_layer` 的实现是纯组合核阵列加：

```verilog
assign feature_valid = window_valid;
```

因此本轮把以下内容写成硬约束：
- 第 `N` 个有效窗口事件
- 必须在同一个 `posedge + #1` 观察点上
- 对应第 `N` 次 `feature_valid = 1`
- 并在该同拍检查 `feature_out[0]`

也就是说，本轮联测采用：

> 有效窗口事件与卷积结果检查同拍对齐

如果执行时发现 `binary_conv_layer` 需要寄存级延迟才能成立，则应认定为规格假设错误或模块契约变化，而不是在 testbench 中临时模糊处理。

## 8. 最小验证范围

本轮只要求证明三件事：

### 8.1 窗口能正确送到卷积层
当 `window_valid = 1` 时：
- `binary_conv_layer` 拿到的窗口语义正确
- 不存在位序颠倒、滑窗错位、直接连接不兼容的问题

### 8.2 卷积结果与手算一致
对每个有效窗口：
- 卷积层输出必须等于人工计算期望值

### 8.3 有效窗口顺序与卷积输出顺序一致
- 第 1 个有效窗口对应第 1 个卷积结果
- 第 2 个有效窗口对应第 2 个卷积结果
- 依此类推

只要这三件事成立，就说明 `input_buffer -> binary_conv_layer` 的最小功能闭环已经打通。

## 9. 本轮不验证的内容

为了控制范围，本轮明确不做：
- pause 场景联测
- reset 场景联测
- 多套参数联测
- 多卷积核/多通道联测
- 吞吐/流水线容量验证
- 边界异常参数联测
- 与 `pooling_layer` 的继续级联

这些可在下一轮增强联测中继续扩展。

## 10. 推荐 testbench 结构

建议新增独立联测 testbench：

```text
tb/input_buffer_with_binary_conv_layer_tb.v
```

结构建议如下：

### 10.1 主实例
- 一个 `input_buffer`
- 一个 `binary_conv_layer`
- 两者直接连接

### 10.2 驱动任务
- 逐拍送入 `3x3` 图像像素
- 沿用 `negedge` 驱动、`posedge + #1` 采样

### 10.3 有效窗口计数
- 每次 `window_valid = 1` 时增加 `window_count`
- 按 `window_count` 对第 1~4 个有效窗口分别检查卷积输出

### 10.4 PASS 条件
- 4 个有效窗口全部产生
- 每个窗口对应卷积结果都与手算一致
- testbench 最终输出统一 PASS 标记

## 11. 推荐执行方式

本轮建议执行顺序为：
1. 先写联测 testbench
2. 用 testbench 直接压现有 `input_buffer` 与 `binary_conv_layer`
3. 根据失败点判断问题来源
4. 再决定是否修正某个模块或 testbench 假设

继续遵循：
- spec first
- test first
- 证据驱动修正

## 12. 联测失败时的优先归因顺序

如果联测失败，优先按以下顺序归因：

1. **testbench 手算错误**
   - 先确认人工期望值没有写错

2. **`input_buffer.window_out` 位序与联测假设不一致**
   - 例如窗口左右或上下方向错位

3. **`binary_conv_layer` 对输入窗口的位解释与单模块测试假设不同**
   - 例如卷积核索引方向不同

4. **valid 时机理解有偏差**
   - 例如卷积层消费窗口的拍点与 testbench 观察点不一致

该优先级用于减少调试成本，不应颠倒。

## 13. 设计原则

### 13.1 KISS
只做最小直连功能验证，不提前引入复杂流水线或系统级语义。

### 13.2 YAGNI
不提前把 pause/reset/复杂参数化/多级联调都塞进本轮。

### 13.3 单一目标
本轮唯一目标是证明：
- `input_buffer` 的 valid-only 行优先窗口
- 能被 `binary_conv_layer` 直接消费
- 且输出卷积结果正确
