# fully_connected_layer 设计规格

日期：2026-03-19

## 1. 目标

实现一个最小可复用的 `fully_connected_layer`，用于对输入的一帧扁平二值特征向量与外部提供的二值权重执行全连接匹配计分，并在多拍计算完成后一次性输出所有类别原始分数。

该模块作为池化/展平输出与 `output_classifier` 之间的最小打分终端，优先稳定输入特征映射、权重切片规则、XNOR + popcount + bias 计分语义、多周期输出时序与 `scores_valid` 语义，不在本轮引入权重 ROM、`$readmemb`、ready/backpressure、流式分数输出、signed bias 或最终 argmax 分类。

## 2. 设计范围

本模块负责：
- 接收一帧扁平二值输入特征 `features_flat`
- 在 `features_valid=1` 且模块空闲时采样输入事务
- 接收外部提供的扁平化权重总线 `weights_flat`
- 接收外部提供的扁平化偏置总线 `bias_flat`
- 对每个类别执行 XNOR + popcount + bias 计分
- 以多拍方式逐类别完成全部分数计算
- 在结果完成后的输出拍给出整组 `scores_flat`
- 在结果输出拍拉高 `scores_valid`

本模块不负责：
- 内部权重 ROM / `$readmemb` / 权重文件加载
- argmax / 最终类别决策
- top-k 输出
- 最大分数值单独输出
- 流式逐类别分数输出
- ready/backpressure 握手
- 输入事务排队
- signed bias / signed score 解释
- 饱和算术或溢出保护策略扩展

## 3. 接口定义

```verilog
module fully_connected_layer #(
    parameter INPUT_SIZE  = 1,
    parameter NUM_CLASSES = 10,
    parameter ACC_WIDTH   = 16
)(
    input  wire                                clk,
    input  wire                                rst_n,
    input  wire [INPUT_SIZE-1:0]               features_flat,
    input  wire                                features_valid,
    input  wire [NUM_CLASSES*INPUT_SIZE-1:0]   weights_flat,
    input  wire [NUM_CLASSES*ACC_WIDTH-1:0]    bias_flat,
    output reg  [NUM_CLASSES*ACC_WIDTH-1:0]    scores_flat,
    output reg                                 scores_valid
);
```

## 4. 输入与输出语义

### 4.1 输入特征语义

`features_flat` 表示一帧完整的输入二值特征向量。

位段映射必须满足：
- `features_flat[0]` 对应第 0 个特征
- `features_flat[1]` 对应第 1 个特征
- 一般化表达为：`features_flat[k]` 对应第 `k` 个输入特征

本轮所有输入特征按单 bit 二值语义解释，不引入多 bit 激活值。

### 4.2 权重总线语义

`weights_flat` 为所有类别权重的扁平化拼接总线。

每个类别占用一段连续的 `INPUT_SIZE` 位，切片规则固定为：

```verilog
weights_flat[c*INPUT_SIZE +: INPUT_SIZE]
```

约定如下：
- `c = 0` 对应 `class 0`
- `c = 1` 对应 `class 1`
- 依此类推
- `class 0` 使用 `weights_flat[INPUT_SIZE-1:0]`
- `class NUM_CLASSES-1` 使用最高位段

因此，第 `c` 个类别的权重向量必须由：

```verilog
weights_flat[c*INPUT_SIZE +: INPUT_SIZE]
```

读取。

### 4.3 偏置总线语义

`bias_flat` 为所有类别偏置的扁平化拼接总线。

每个类别占用一段连续的 `ACC_WIDTH` 位，切片规则固定为：

```verilog
bias_flat[c*ACC_WIDTH +: ACC_WIDTH]
```

约定如下：
- `bias_flat[ACC_WIDTH-1:0]` 对应 `class 0`
- `bias_flat[2*ACC_WIDTH-1:ACC_WIDTH]` 对应 `class 1`
- 一般化表达为：`bias_flat[c*ACC_WIDTH +: ACC_WIDTH]` 对应 `class c`

本轮偏置按**无符号数**解释。

### 4.4 输出分数语义

`scores_flat` 表示所有类别原始分数的扁平化拼接结果。

位段映射必须满足：
- `scores_flat[ACC_WIDTH-1:0]` 对应 `class 0`
- `scores_flat[2*ACC_WIDTH-1:ACC_WIDTH]` 对应 `class 1`
- 一般化表达为：`scores_flat[c*ACC_WIDTH +: ACC_WIDTH]` 对应 `class c`

仅当 `scores_valid = 1` 时，`scores_flat` 才表示当前输入事务对应的有效分数输出。

当 `scores_valid = 0` 时：
- `scores_flat` 可以保持上一次值
- 下游模块不得将其当作当前拍有效结果使用

## 5. 计分规则

### 5.1 单类别计分语义

对每个类别 `c`，模块必须执行如下等价计算：

```verilog
class_weights = weights_flat[c*INPUT_SIZE +: INPUT_SIZE];
match_bits    = ~(features_reg ^ class_weights);
popcount      = count_ones(match_bits);
score[c]      = popcount + bias_flat[c*ACC_WIDTH +: ACC_WIDTH];
```

其中：
- `features_reg` 为锁存后的输入事务特征向量
- `match_bits[i] = 1` 表示第 `i` 个特征与对应权重匹配
- `popcount` 表示 `match_bits` 中值为 `1` 的比特个数

### 5.2 popcount 语义

`popcount` 必须统计完整 `INPUT_SIZE` 位匹配结果中的 1 的个数。

其取值范围为：
- 最小值：`0`
- 最大值：`INPUT_SIZE`

本轮 `popcount` 按**无符号数量**解释。

### 5.3 bias 与 score 语义

本轮偏置与最终分数均按**无符号数**解释。

因此本轮分数定义为：
- `score = popcount + unsigned_bias`

本轮不支持：
- signed bias
- signed score
- 减法偏置
- 饱和输出
- 溢出异常上报

调用方必须保证提供的 `bias_flat` 数值不会使最终加法结果超出 `ACC_WIDTH` 可表示范围。

若超范围，则该行为不属于本轮保证内容，实现阶段不得为了该场景额外增加复杂饱和/截断机制。

## 6. 时序与事务语义

### 6.1 模块性质

本模块为**多周期时序模块**：
- 当某一拍 `features_valid=1` 且模块空闲时，该拍的 `features_flat` 被视为一个有效输入事务并在时钟上升沿被采样
- 采样后，模块进入逐类别计算阶段
- 每拍计算一个类别分数
- 当全部 `NUM_CLASSES` 个类别分数都计算完成后，在专门的输出拍将整组结果送到 `scores_flat`
- 同时拉高 `scores_valid`
- 当 `features_valid=0` 时，该拍不构成有效输入事务

### 6.2 输入接受语义

本轮输入接受规则是**强约束**：
- 模块仅在空闲态接受新输入事务
- 当模块忙于处理上一帧事务时，新的 `features_valid=1` 不会被接收
- 忙碌期间新输入不会排队
- 调用方必须保证仅在模块空闲时发起新的输入事务

本轮不引入 `ready` 信号，因此“模块空闲时才能送入新事务”属于调用方契约。

### 6.3 输出 valid 时序约束

本轮输出时序语义是**强约束**：
- 输入采样拍 `scores_valid` 不得提前拉高
- 计算期间 `scores_valid` 必须保持为 `0`
- 当结果输出时，`scores_valid` 必须拉高 **1 拍**
- 不允许把同一事务结果维持多拍有效
- 若某拍不存在已完成事务，则该拍 `scores_valid` 必须为 `0`
- 结果输出后模块返回空闲态，等待下一次事务

### 6.4 延迟语义

推荐且本轮约定的最小时序为：
- 第 `N` 拍采样输入事务
- 后续 `NUM_CLASSES` 拍逐类别计算
- 再下一拍输出结果并拉高 `scores_valid`

即从输入采样到结果有效的总事务延迟为：
- **`NUM_CLASSES + 1` 拍**

实现阶段应严格遵守该语义，以便 testbench 可以写出确定的时序断言。

### 6.5 复位行为

采用与当前工程一致的异步低有效复位：

```verilog
always @(posedge clk or negedge rst_n)
```

复位时应清零：
- `scores_flat`
- `scores_valid`
- 输入锁存寄存器
- 类别计数器
- 忙碌状态/状态机
- 内部分数缓存

复位语义还必须满足：
- 已采样但尚未输出的旧事务在复位后不得泄漏到输出
- 复位释放后，新事务必须可正常重新开始计算

## 7. 内部实现建议

### 7.1 三段式最小结构

推荐使用三部分结构：

1. **输入锁存**
   - 在空闲态检测 `features_valid`
   - 锁存 `features_flat` 到内部寄存器 `features_reg`

2. **逐类别计算**
   - 使用 `class_idx` 逐拍遍历 `0 .. NUM_CLASSES-1`
   - 每拍读取当前类别权重与偏置
   - 计算当前类别分数并写入内部缓存

3. **结果提交**
   - 当最后一个类别完成后
   - 将内部缓存拼回 `scores_flat`
   - 在输出拍拉高 `scores_valid`

### 7.2 最小状态机

推荐仅使用以下最小状态集合：
- `IDLE`
- `RUN`
- `OUTPUT`

语义如下：
- `IDLE`：等待输入事务
- `RUN`：逐类别计算分数
- `OUTPUT`：输出整组结果并拉高 `scores_valid` 1 拍

本轮不需要更复杂的队列或多事务状态管理。

### 7.3 扁平总线切片

推荐直接使用：

```verilog
weights_flat[class_idx*INPUT_SIZE +: INPUT_SIZE]
bias_flat[class_idx*ACC_WIDTH +: ACC_WIDTH]
scores_flat[class_idx*ACC_WIDTH +: ACC_WIDTH]
```

避免不必要的复杂数组重排，以保持实现最小化与可读性。

## 8. 参数约束

### 8.1 INPUT_SIZE

`INPUT_SIZE` 必须为正整数，且至少为 1。

若 `INPUT_SIZE < 1`，则视为非法参数配置。实现阶段应将其视为配置错误，并在仿真/展开阶段拒绝静默通过。

### 8.2 NUM_CLASSES

`NUM_CLASSES` 必须为正整数，且应至少为 2。

默认值为 10，对应数字分类场景。

若 `NUM_CLASSES < 2`，则视为非法参数配置。实现阶段应将其视为配置错误，并在仿真/展开阶段拒绝静默通过。

### 8.3 ACC_WIDTH

`ACC_WIDTH` 必须为正整数。

同时，`ACC_WIDTH` 应满足：

```verilog
ACC_WIDTH >= $clog2(INPUT_SIZE + 1)
```

该约束用于保证最小 `popcount` 结果具有足够位宽表示能力。

若 `ACC_WIDTH` 不满足上述约束，则视为非法参数配置。实现阶段应将其视为配置错误，并在仿真/展开阶段拒绝静默通过。

## 9. 测试策略

本轮仅做**模块级最小验证**，不做与池化层、展平逻辑或 `output_classifier` 的联测。

测试必须覆盖：
1. 基础单事务分数计算正确性
2. `weights_flat` / `bias_flat` / `scores_flat` 切片顺序正确
3. 输入采样到输出有效的固定多拍时序关系
4. 忙碌期新输入被忽略
5. reset 行为正确
6. 至少一个非默认参数化场景
7. 非法参数配置拒绝静默通过

### 9.1 推荐测试重点

应至少验证以下场景：
- 小尺寸手工可算场景下，多个类别的 `popcount + bias` 分数正确
- 专门用于验证 `weights_flat[c*INPUT_SIZE +: INPUT_SIZE]` 映射的场景
- 专门用于验证 `scores_flat[c*ACC_WIDTH +: ACC_WIDTH]` 输出顺序的场景
- `features_valid` 输入拍不提前输出、计算期间保持无效、在固定延迟拍输出
- `RUN` 期间再次拉高 `features_valid`，确认不会覆盖当前事务
- 中途 reset 后旧事务结果不泄漏
- reset 后重新输入事务可正常得到结果
- 至少一个非默认参数实例，例如更小的 `INPUT_SIZE` / `NUM_CLASSES`
- 至少一个非法参数场景，例如 `NUM_CLASSES=1` 或 `ACC_WIDTH` 明显过小

### 9.2 暂不纳入本轮测试

本轮不要求：
- 内部 ROM / `$readmemb`
- signed bias / signed score
- top-k 输出
- 与 `output_classifier` 联测
- ready/backpressure
- 随机大规模回归
- 性能/资源优化验证

## 10. 设计原则

### 10.1 KISS

优先实现“整帧输入 + 外部权重/偏置 + XNOR + popcount + bias + 多拍完成后一次性输出”的最小全连接打分模块。

### 10.2 YAGNI

当前不增加：
- 权重存储 ROM
- `$readmemb`
- ready/backpressure
- 流式逐类别输出
- signed bias / signed score
- 溢出保护策略扩展
- argmax 分类

### 10.3 单一职责

`fully_connected_layer` 仅负责根据输入特征、权重与偏置产生类别分数；权重存储与最终分类应由其它模块负责。

## 11. 风险与后续演进

### 11.1 已知风险

- 当 `INPUT_SIZE` 很大时，单拍 `popcount` 组合路径可能变长
- 当后续模型需要 signed bias 或 signed score 时，本模块语义需要扩展
- 若后续需要连续吞吐新事务，则必须扩展输入握手或事务队列能力

### 11.2 后续处理方向

若后续集成时发现需要更强能力，可在下一版中增加：
- 内部权重 ROM / `$readmemb`
- 分段 popcount / 分块累加
- ready/backpressure
- 流式逐类别分数输出
- signed bias / signed score
- 与 `output_classifier` 的联测协议

但这些均不属于本轮最小实现范围。

## 12. 后续实现顺序建议

1. 实现 `fully_connected_layer.v` 最小模块
2. 编写 `tb/fully_connected_layer_tb.v` 模块级测试
3. 验证分数计算、切片顺序、固定延迟、忙碌期忽略输入与 reset 语义
4. 增加非法参数 testbench
5. 在下一阶段再决定是否加入 ROM、signed 支持或联测
