# binary_conv_layer 设计规格

日期：2026-03-18

## 1. 目标

实现一个最小可复用的 `binary_conv_layer`，用于对单输入通道卷积窗口执行并行多核二值卷积计算。

该模块作为 `input_buffer` 与后续池化/特征处理模块之间的第一版层级封装，优先稳定接口、多核组织方式与 `valid` 传递语义，不在本轮引入权重存储、寄存器流水线或多通道扩展。

## 2. 设计范围

本模块负责：
- 接收单个输入通道的 `window_in`
- 接收外部提供的扁平化卷积核权重总线 `weights_flat`
- 并行实例化多个 `binary_conv_kernel`
- 输出每个卷积核对应的 1 bit 特征结果 `feature_out`
- 透传 `window_valid` 为 `feature_valid`

本模块不负责：
- 权重 ROM / `$readmemb` / 权重文件加载
- 多输入通道卷积
- 寄存输出或流水线寄存器
- 坐标追踪（`x_pos / y_pos`）
- 特征图缓存
- 下游池化或层间控制

## 3. 接口定义

```verilog
module binary_conv_layer #(
    parameter KERNEL_SIZE = 5,
    parameter NUM_KERNELS = 8
)(
    input  wire [KERNEL_SIZE*KERNEL_SIZE-1:0]              window_in,
    input  wire                                            window_valid,
    input  wire [NUM_KERNELS*KERNEL_SIZE*KERNEL_SIZE-1:0] weights_flat,
    output wire [NUM_KERNELS-1:0]                          feature_out,
    output wire                                            feature_valid
);
```

## 4. 设计边界

### 4.1 输入窗口语义

`window_in` 表示**单输入通道**的一个 `KERNEL_SIZE × KERNEL_SIZE` 卷积窗口。

该窗口位序必须与 `input_buffer.v` 和 `binary_conv_kernel` 规格一致，采用 row-major 展开：
- 自上到下
- 每行自左到右
- 位索引规则为 `row * KERNEL_SIZE + col`

以 3×3 窗口为例：
- `bit[0]` = 左上
- `bit[1]` = 上中
- `bit[2]` = 右上
- `bit[3]` = 中左
- `bit[4]` = 中间
- `bit[5]` = 中右
- `bit[6]` = 左下
- `bit[7]` = 下中
- `bit[8]` = 右下

### 4.2 权重总线语义

`weights_flat` 为所有卷积核权重的扁平化拼接总线。

每个卷积核占用一段连续的 `KERNEL_SIZE*KERNEL_SIZE` 位，切片规则固定为：

```verilog
weights_flat[k*KERNEL_SIZE*KERNEL_SIZE +: KERNEL_SIZE*KERNEL_SIZE]
```

约定如下：
- `k = 0` 对应 `feature_out[0]`
- `k = 1` 对应 `feature_out[1]`
- 依此类推
- `k = 0` 使用 `weights_flat[KERNEL_SIZE*KERNEL_SIZE-1:0]`，即最低位段
- `k = NUM_KERNELS - 1` 使用最高位段

因此，`feature_out[k]` 必须由第 `k` 段权重驱动的 `binary_conv_kernel` 输出得到。

以 `NUM_KERNELS = 2`、`KERNEL_SIZE = 5` 为例：
- `feature_out[0]` 对应 `weights_flat[24:0]`
- `feature_out[1]` 对应 `weights_flat[49:25]`

## 5. 内部实现结构

### 5.1 多核组织方式

本模块使用 `generate` 循环并行实例化 `NUM_KERNELS` 个 `binary_conv_kernel`。

每个实例：
- 共用相同的 `window_in`
- 使用 `weights_flat` 中对应切片的权重
- 输出连接到 `feature_out[k]`

### 5.2 计算职责分离

`binary_conv_layer` 不重复实现二值卷积逻辑。

单核计算全部复用已实现的 `binary_conv_kernel.v`，包括：
- XNOR
- popcount
- `match_count > THRESHOLD` 判定

这意味着本模块的职责仅限于：
- 权重切片
- 实例组织
- 输出拼接
- `valid` 透传

### 5.3 valid 语义

推荐连接关系：
- `input_buffer.window_out -> binary_conv_layer.window_in`
- `input_buffer.window_valid -> binary_conv_layer.window_valid`


本轮设计不引入输出寄存器，故：

```verilog
assign feature_valid = window_valid;
```

语义如下：
- `feature_out` 与 `feature_valid` 对 `window_in` / `window_valid` 为**同拍组合响应（0-cycle latency）**
- 当 `window_valid = 1` 时，`feature_out` 可被下游采样
- 当 `window_valid = 0` 时，`feature_out` 虽然可能存在组合值，但均视为无效
- 下游模块必须仅在 `feature_valid = 1` 时使用 `feature_out`

## 6. 参数约束

### 6.1 KERNEL_SIZE

当前规格仅要求并验证：
- `KERNEL_SIZE = 3`
- `KERNEL_SIZE = 5`

### 6.2 NUM_KERNELS

`NUM_KERNELS` 必须为正整数。

当前实现应支持至少一个非默认参数化场景（例如 `NUM_KERNELS = 4`）以验证 `generate` 阵列逻辑的正确性。

## 7. 测试策略

本轮仅做**模块级最小验证**，不做与 `input_buffer` 的联测。

测试必须覆盖：
1. 单窗口下多核并行输出正确
2. `weights_flat` 切片顺序正确
3. `feature_valid = window_valid`
4. 至少一个非默认参数化场景

### 7.1 推荐测试重点

应至少验证以下场景：
- 同一个 `window_in` 下，不同 kernel 权重产生不同 `feature_out` 位
- `feature_out[0]` 与 `weights_flat` 第 0 段对应
- `feature_out[1]` 与 `weights_flat` 第 1 段对应
- `window_valid = 0` 时 `feature_valid = 0`
- `NUM_KERNELS = 4` 或类似非默认配置可正常工作

### 7.2 暂不纳入本轮测试

本轮不要求：
- `input_buffer` 联测
- 池化层联测
- 位置信号验证
- 权重文件加载验证
- 大规模随机回归

## 8. 设计原则

### 8.1 KISS

优先实现“单窗口 + 并行多核 + valid 透传”的最小层封装，不提前引入寄存器、ROM 或控制逻辑。

### 8.2 YAGNI

当前不增加：
- 内部权重存储
- 输出打一拍
- 多输入通道支持
- 调试计数器
- 位置信号

### 8.3 单一职责

`binary_conv_kernel` 负责单核卷积计算，`binary_conv_layer` 负责层级封装与并行组织，职责边界清晰。

## 9. 风险与后续演进

### 9.1 已知风险

当 `NUM_KERNELS` 增大时，纯组合并行多核结构可能带来更长的组合路径。

### 9.2 后续处理方向

若后续出现时序压力，应在后续版本的 `binary_conv_layer` 中增加寄存器或流水线级，而不是在本轮最小实现中提前复杂化。

### 9.3 后续扩展方向

后续版本可在本设计基础上演进为：
- 带内部 ROM / `$readmemb` 的权重存储版本
- 带寄存器对齐的流水线版本
- 多输入通道卷积层
- 带位置追踪的层级版本

## 10. 后续实现顺序建议

1. 实现 `binary_conv_layer.v` 最小模块
2. 编写 `binary_conv_layer_tb.v` 模块级测试
3. 验证 `weights_flat` 切片顺序与 `feature_valid` 透传
4. 在下一阶段再决定是否加入 ROM 或输出寄存
