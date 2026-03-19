# binary_conv_kernel 设计规格

日期：2026-03-18

## 1. 目标

实现一个可复用的单核二值卷积计算模块 `binary_conv_kernel`，作为后续 `binary_conv_layer` 的基础计算原语。

该模块只负责单个卷积窗口与单组卷积核权重的组合计算，不承担流水线控制、握手、权重存储与多核调度职责。

## 2. 设计范围

本模块负责：
- 对输入窗口 `window_in` 与权重 `weights` 执行逐位 XNOR
- 对 XNOR 结果执行 popcount
- 按阈值比较输出二值卷积结果 `conv_out`

本模块不负责：
- 时钟、复位、寄存器级流水线
- `valid/ready` 控制
- 权重 ROM 或权重加载
- 多卷积核并行封装
- 特征图位置追踪

## 3. 接口定义

```verilog
module binary_conv_kernel #(
    parameter KERNEL_SIZE = 5,
    parameter THRESHOLD   = (KERNEL_SIZE * KERNEL_SIZE) / 2
)(
    input  wire [KERNEL_SIZE*KERNEL_SIZE-1:0] window_in,
    input  wire [KERNEL_SIZE*KERNEL_SIZE-1:0] weights,
    output wire                               conv_out
);
```

该模块当前定义为**单输入通道卷积原语**。

这意味着：
- `window_in` 仅表示单个输入通道的 `KERNEL_SIZE × KERNEL_SIZE` 展平窗口
- `weights` 仅表示单个输入通道对应的一组二值卷积核权重
- 后续若实现多输入通道卷积，不在本模块内部扩展输入位宽，而由 `binary_conv_layer` 在外部负责跨通道组织、累加或组合策略

## 4. 行为定义

### 4.1 XNOR 计算

对 `window_in` 与 `weights` 做逐位 XNOR：

```verilog
xnor_result = window_in ~^ weights
```

XNOR 结果中的 1 表示该位置输入与权重匹配。

### 4.1.1 位展开顺序

`window_in` 与 `weights` 必须采用完全一致的展平顺序。

本项目当前约定与 `input_buffer.v` 保持一致，采用**按行优先展开**：
- 先从窗口顶部行到底部行
- 每一行内从左到右
- 位索引规则为 `row * KERNEL_SIZE + col`

以 3×3 窗口为例：

```text
bit[0] = 左上
bit[1] = 上中
bit[2] = 右上
bit[3] = 中左
bit[4] = 中间
bit[5] = 中右
bit[6] = 左下
bit[7] = 下中
bit[8] = 右下
```

后续权重导出脚本必须严格遵循该位序，否则卷积结果会系统性错误。

### 4.2 Popcount

对 `xnor_result` 执行组合 popcount，统计匹配位数 `match_count`。

实现方式选择：
- 使用组合 `for` 循环累加
- 不使用树形加法器
- 原因：当前窗口规模仅 3×3 或 5×5，优先保证实现简单、可读、可复用

### 4.3 二值输出规则

当前模块的硬件语义明确固定为 **{0,1} 二值表示**。

这意味着：
- `window_in` 的每一位取值为 `0/1`
- `weights` 的每一位取值为 `0/1`
- XNOR 的 1 表示匹配，0 表示不匹配
- `THRESHOLD` 表示“匹配位数阈值”，不是训练侧 BatchNorm 折叠后的通用实数阈值

输出定义为：

```verilog
conv_out = (match_count > THRESHOLD)
```

比较规则采用严格大于 `>`，不使用 `>=`。

当匹配数恰好等于阈值时，输出 0。

若后续训练导出流程需要更复杂的阈值映射，应在上层明确转换为当前模块使用的整数匹配阈值后再实例化本模块。

## 5. 参数约束

### 5.1 KERNEL_SIZE

当前规格仅要求并验证以下取值：
- `KERNEL_SIZE = 3`
- `KERNEL_SIZE = 5`

其他取值不属于本轮实现与验证范围。

### 5.2 THRESHOLD

默认取值：

```verilog
(KERNEL_SIZE * KERNEL_SIZE) / 2
```

合法范围约束：
- `0 <= THRESHOLD < KERNEL_SIZE * KERNEL_SIZE`

若配置超出该范围，属于非法实例化，不在本模块保证行为的范围内。

后续若训练权重导出流程需要定制阈值，可由上层实例化时覆盖。

## 6. 与现有模块关系

### 6.1 上游接口

`window_in` 直接对接 `input_buffer.v` 导出的 `window_out`。

需要注意：
- `binary_conv_kernel` 本身不感知 `window_valid`
- 当 `window_valid = 0` 时，`conv_out` 仅视为未定义的组合结果，不应被下游采样
- 后续 `binary_conv_layer` 必须负责将 `window_valid` 与 `conv_out` 对齐，并屏蔽无效窗口周期

### 6.2 下游接口

后续 `binary_conv_layer` 将：
- 实例化多个 `binary_conv_kernel`
- 为每个实例提供独立的 `weights`
- 汇总多个 `conv_out` 形成 `feature_out`
- 负责 `window_valid`、寄存与流水线控制

## 7. 设计原则

### 7.1 KISS

模块保持纯组合实现，不引入时钟和控制信号。

### 7.2 YAGNI

当前不增加以下能力：
- `score_out`
- `valid_in/valid_out`
- 流水线寄存器
- 调试端口

### 7.3 单一职责

将“单核计算”与“层级调度/流水线控制”明确分离，降低后续集成复杂度。

## 8. 风险与后续演进

### 8.1 已知风险

当后续 `binary_conv_layer` 中并行实例数增加时，组合 `popcount` 路径可能成为时序瓶颈。

### 8.2 处理策略

若后续出现时序压力，优先在 `binary_conv_layer` 层增加寄存器或流水线级，而不是提前复杂化本基础原语模块。

## 9. 后续实现顺序建议

1. 实现 `binary_conv_kernel.v`
2. 补充最小模块级测试
3. 基于该单核模块实现 `binary_conv_layer.v`
4. 在卷积层阶段再决定是否插入流水线寄存器
