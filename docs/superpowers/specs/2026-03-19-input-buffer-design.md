# input_buffer 设计规格

日期：2026-03-19

## 1. 目标

将现有 `input_buffer` 从草稿状态收敛为一个最小、确定、可验证的滑窗输入模块，用于把串行二值像素流转换为可供后续卷积层消费的固定大小窗口。

本轮目标是建立一个明确、稳定的模块契约，而不是引入更高层系统行为。

本轮核心目标：
- 接收串行单 bit 像素输入
- 按行优先光栅顺序维护图像上下文
- 仅在完整窗口形成时输出有效 `window_out`
- 明确 `window_out` 的位展开顺序
- 支持 `pixel_valid=0` 的暂停语义
- 在帧末给出单拍 `image_done`
- 保证 reset 后旧上下文不泄漏
- 通过独立 testbench 做确定性验证

本轮不引入：
- ready/backpressure 握手
- padding 扩展后的边界有效窗口
- 多通道输入
- 多比特像素
- 多像素并行输入
- 与卷积层的跨模块联测
- 随机大规模回归

## 2. 设计范围

本轮负责：
- 明确 `input_buffer` 的接口契约
- 明确 valid-only 滑窗语义
- 明确窗口与当前像素的几何关系
- 明确暂停与 reset 行为
- 增加独立 testbench 覆盖基础窗口、暂停、帧结束、reset 与非默认参数
- 基于测试结果决定修正现有实现还是按规格重构内部逻辑

本轮不负责：
- 卷积计算
- 图像预处理
- padding/same 输出策略
- 顶层系统集成
- 训练/模型参数加载
- 吞吐率优化

## 3. 模块职责与接口

### 3.1 单一职责

`input_buffer` 的职责仅为：
- 接收串行输入的像素流
- 维护形成窗口所需的历史行/列上下文
- 在完整窗口形成时输出 `window_out`
- 用 `window_valid` 标记该窗口是否有效
- 在一帧最后一个像素输入时给出 `image_done`

它不负责卷积、分类、padding 扩展或流控。

### 3.2 接口定义

沿用当前模块接口：

```verilog
module input_buffer #(
    parameter IMAGE_WIDTH = 28,
    parameter IMAGE_HEIGHT = 28,
    parameter KERNEL_SIZE = 5
)(
    input  wire                             clk,
    input  wire                             rst_n,
    input  wire                             pixel_in,
    input  wire                             pixel_valid,
    output wire [KERNEL_SIZE*KERNEL_SIZE-1:0] window_out,
    output wire                             window_valid,
    output wire [9:0]                       pixel_cnt,
    output wire                             image_done
);
```

### 3.3 参数约束

本轮要求以下参数范围合法：
- `IMAGE_WIDTH >= 1`
- `IMAGE_HEIGHT >= 1`
- `KERNEL_SIZE >= 1`
- `KERNEL_SIZE <= IMAGE_WIDTH`
- `KERNEL_SIZE <= IMAGE_HEIGHT`
- `IMAGE_WIDTH * IMAGE_HEIGHT <= 1024`

增加最后一条约束的原因是：当前接口固定保留 `output wire [9:0] pixel_cnt`，因此本轮规格仅保证总像素数不超过 `1024` 的参数组合。对于超出该范围的参数组合，不属于本轮功能保证范围。

## 4. 输入语义

### 4.1 像素采样规则

在某个 `posedge clk`：
- 若 `pixel_valid = 1`，则该拍采样 1 个 `pixel_in`
- 若 `pixel_valid = 0`，则该拍不接收新像素，内部像素位置不前进

### 4.2 像素顺序

输入像素按行优先光栅顺序进入：
- 行索引从 `0` 到 `IMAGE_HEIGHT-1`
- 每行列索引从 `0` 到 `IMAGE_WIDTH-1`

即一帧内像素顺序为：

```text
(0,0), (0,1), ... (0,IMAGE_WIDTH-1),
(1,0), (1,1), ...,
...
(IMAGE_HEIGHT-1, IMAGE_WIDTH-1)
```

### 4.3 暂停语义

当 `pixel_valid = 0` 时：
- 不接收新像素
- 像素位置计数不前进
- 历史缓存保持不变
- `window_valid` 必须为 `0`
- `image_done` 必须为 `0`

在 `window_valid = 0` 的拍上，`window_out` 不属于有效功能输出范围，下游必须忽略该值。本轮不要求 `window_out` 在无效拍清零，也不要求它必须变化；testbench 也不应在 `window_valid = 0` 时对 `window_out` 做数值断言。

## 5. 输出语义

### 5.1 valid-only 规则

本轮采用 **valid-only** 窗口语义。

只有当当前已采样像素足以形成一个完整的 `KERNEL_SIZE x KERNEL_SIZE` 窗口时，`window_valid` 才允许为 `1`。

不允许通过边界补零把不完整窗口视为有效窗口。

### 5.2 完整窗口形成条件

设当前被采样像素坐标为 `(row, col)`。

则当且仅当：

```text
row >= KERNEL_SIZE - 1
col >= KERNEL_SIZE - 1
```

时，该拍对应完整窗口形成，且：

```text
window_valid = 1
```

否则 `window_valid = 0`。

### 5.3 当前像素与窗口的关系

当 `window_valid = 1` 时，当前采样像素位于窗口的**右下角**。

对应窗口覆盖区域为：

```text
rows: row-KERNEL_SIZE+1 到 row
cols: col-KERNEL_SIZE+1 到 col
```

## 6. window_out 位映射

### 6.1 展开顺序

`window_out` 采用**行优先、左上到右下**展开。

定义：

```verilog
window_out[r*KERNEL_SIZE + c]
    = image_pixel[row-KERNEL_SIZE+1+r][col-KERNEL_SIZE+1+c]
```

其中：
- `r = 0 .. KERNEL_SIZE-1`
- `c = 0 .. KERNEL_SIZE-1`

### 6.2 关键对应关系

因此位映射满足：
- `window_out[0]` 对应窗口左上角
- `window_out[KERNEL_SIZE-1]` 对应窗口右上角
- `window_out[KERNEL_SIZE*(KERNEL_SIZE-1)]` 对应窗口左下角
- `window_out[KERNEL_SIZE*KERNEL_SIZE-1]` 对应窗口右下角，也就是当前输入像素

该位序必须在 RTL 与 testbench 中保持一致。

## 7. 时序语义

### 7.1 输出时机

本轮采用最小、确定的同步输出语义。

观察基准统一定义为：
- 在 `negedge clk` 驱动 `pixel_in/pixel_valid`
- 在后续 `posedge clk` 采样该输入
- 在该 `posedge clk` 后 `#1` 观察输出

因此当某拍 `pixel_valid = 1` 且该像素使完整窗口成立时，规格要求的是：
- 在对应的 **`posedge clk + #1`** 观察点上，`window_valid = 1`
- 同一观察点上的 `window_out` 必须为以当前采样像素为右下角的完整窗口

testbench 应沿用该采样约定写断言，避免对 `posedge` 前后的实现细节产生歧义。

### 7.2 pixel_cnt 语义

`pixel_cnt` 仅作为调试输出，用于表示当前帧内像素接收状态。

本轮仅要求：
- reset 后回到起始值
- `pixel_valid = 1` 时按帧内像素次序前进
- 帧完成后能回到新帧起点语义

不要求下游对 `pixel_cnt` 建立功能依赖。

### 7.3 image_done 语义

设：

```text
TOTAL_PIXELS = IMAGE_WIDTH * IMAGE_HEIGHT
```

当当前拍采样的是该帧最后一个像素，即：

```text
(IMAGE_HEIGHT-1, IMAGE_WIDTH-1)
```

则：
- `image_done` 在该拍拉高 1 拍
- 下一拍必须回到 `0`

不允许提前、延后或保持多拍。

## 8. reset 语义

reset 使用异步低有效复位：

```verilog
always @(posedge clk or negedge rst_n)
```

复位语义要求：
- 内部缓存回到确定初值
- 像素位置状态回到帧起点
- `window_valid = 0`
- `image_done = 0`
- reset 释放后，后续第一笔有效像素必须按新帧起点处理
- reset 前未完成的窗口历史不得泄漏到 reset 后输出

本轮强调的是“旧上下文不泄漏”，而不是要求所有内部寄存器都必须以某一种具体编码清零后对外可见。

## 9. 推荐测试策略

### 9.1 验证方法

本轮建议采用：
- 先写规格
- 再写独立 failing testbench
- 先用 testbench 压现有 `input_buffer.v`
- 再根据失败证据决定修正现有实现或重写内部逻辑

这能避免主观决定是否保留现有实现。

### 9.2 推荐 testbench 文件

建议新增：

```text
tb/input_buffer_tb.v
```

该 testbench 只负责：
- 驱动串行像素流
- 检查 `window_valid`
- 检查 `window_out` 位序
- 检查 `image_done`
- 检查暂停与 reset 语义
- 覆盖至少一组非默认参数

### 9.3 推荐覆盖场景

#### 场景 A：基础窗口形成
- 使用小尺寸可手算图像，例如 `3x3` 图像配 `2x2` kernel
- 验证第一拍有效窗口出现时机
- 验证窗口内容与位序

#### 场景 B：连续窗口滑动
- 在同一行和跨行继续输入
- 验证每次形成新完整窗口时都有新的 `window_valid`
- 验证窗口内容按滑窗规律更新

#### 场景 C：暂停拍
- 在像素流中插入 `pixel_valid=0`
- 验证像素位置不前进
- 验证暂停拍不产生 `window_valid`

#### 场景 D：帧结束
- 验证最后一个像素采样拍 `image_done=1`
- 验证下一拍 `image_done=0`

#### 场景 E：reset 截断历史
- 在窗口形成前后插入 reset
- 验证 reset 期间 `window_valid/image_done=0`
- 验证 reset 后不会混入旧帧历史

#### 场景 F：非默认参数
- 至少使用一组非默认 `IMAGE_WIDTH/IMAGE_HEIGHT/KERNEL_SIZE`
- 验证窗口出现时机、位序和帧结束语义仍成立

#### 场景 G：`KERNEL_SIZE=1` 退化场景
- 验证每个 `pixel_valid=1` 的像素拍都应形成一个 `1x1` 有效窗口
- 验证 `window_out[0]` 等于当前输入像素

#### 场景 H：窗口尺寸等于图像单维边界
- 至少覆盖 `IMAGE_WIDTH == KERNEL_SIZE` 或 `IMAGE_HEIGHT == KERNEL_SIZE` 的场景
- 验证完整窗口首次出现时机仍正确

#### 场景 I：连续两帧输入且中间无 reset
- 在第一帧结束后继续输入第二帧
- 验证第二帧从新起点重新建立窗口
- 验证第一帧历史不会污染第二帧的首个有效窗口

## 10. 实现边界

本轮只实现并验证：
- 单 bit 串行像素输入
- 行优先扫描
- valid-only 窗口输出
- 行优先窗口位展开
- 暂停语义
- 单拍 `image_done`
- reset 清上下文
- 合法参数范围内的确定性行为

本轮不做：
- same-padding / zero-padding 的边界有效窗口
- ready/backpressure
- 多通道输入
- 多像素并行
- 与卷积层联测
- 参数非法场景错误注入测试
- 随机回归

## 11. 落地建议

推荐执行路径：
1. 新建 `tb/input_buffer_tb.v`
2. 先按照本规格写 failing 场景
3. 用测试压当前 `input_buffer.v`
4. 根据失败证据决定：
   - 修现有实现
   - 或接口保持不变、内部按规格重构

结合当前已有代码形态，建议优先采用：
- 接口保持
- testbench 先行
- 内部实现按新规格重构，必要时整体重写

## 12. 设计原则

### 12.1 KISS

只定义“完整窗口何时有效、位序如何展开、reset/暂停如何生效”，不提前引入 padding 或握手复杂度。

### 12.2 YAGNI

不为未来多通道、多像素并行、复杂系统联测预埋结构。

### 12.3 单一职责

`input_buffer` 只负责把串行像素流转为有效滑窗，不承担卷积、分类或系统调度职责。
