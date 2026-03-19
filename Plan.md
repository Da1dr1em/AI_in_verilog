# Verilog CNN推理网络设计指导文档

## 1. 项目概述

### 1.1 目标
实现基于FPGA的二值化CNN网络，用于28×28手写数字图像识别（MNIST）

### 1.2 核心特点
- **串行输入**：784位图像数据逐位输入，节省IO资源
- **流水线架构**：各层并行工作，数据满足条件即开始计算
- **二值化网络**：权重和激活值二值化（0/1或±1），简化计算
- **资源高效**：使用移位寄存器和滑动窗口技术

### 1.3 网络结构
```
输入层(28×28) 
    ↓
二值化卷积层1 (多个3×3或5×5卷积核)
    ↓
池化层1 (2×2 Max Pooling)
    ↓
二值化卷积层2 (可选)
    ↓
池化层2 (可选)
    ↓
展平层
    ↓
全连接层1
    ↓
全连接层2 (输出10个类别)
```

---

## 2. 系统顶层架构

### 2.1 顶层模块 (cnn_top)
```verilog
module cnn_top (
    input  wire        clk,           // 系统时钟
    input  wire        rst_n,         // 异步复位（低有效）
    input  wire        pixel_in,      // 串行输入像素（0/1）
    input  wire        pixel_valid,   // 输入数据有效信号
    output wire [3:0]  digit_out,     // 识别结果（0-9）
    output wire        result_valid,  // 结果有效信号
    output wire        ready          // 系统就绪信号
);
```

### 2.2 数据流设计
```
[串行输入] → [输入缓冲] → [卷积层1] → [池化层1] → [卷积层2] → [池化层2] → [全连接层] → [输出]
     ↓            ↓            ↓            ↓            ↓            ↓            ↓           ↓
  1 bit/clk   滑动窗口    卷积计算      降采样      卷积计算      降采样      矩阵乘法    argmax
```

---

## 3. 各模块详细设计

### 3.1 输入缓冲模块 (input_buffer)

#### 功能描述
- 接收串行输入的784位图像数据
- 维护滑动窗口供卷积层使用
- 支持流水线式输出

#### 接口定义
```verilog
module input_buffer (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        pixel_in,      // 串行输入
    input  wire        pixel_valid,   // 输入有效
    output wire [24:0] window_out,    // 5×5卷积窗口 (可配置)
    output wire        window_valid,  // 窗口数据有效
    output wire [9:0]  pixel_cnt      // 当前像素计数
);
```

#### 实现要点
1. **行缓冲设计**
   - 使用移位寄存器数组存储前N-1行数据（N为卷积核大小）
   - 例如5×5卷积需要4行缓冲，每行28位：`reg [27:0] line_buffer [3:0]`

2. **滑动窗口提取**
   ```verilog
   // 示例：3×3窗口提取
   wire [8:0] window_3x3 = {
       line_buffer[2][2:0],  // 第一行
       line_buffer[1][2:0],  // 第二行
       line_buffer[0][2:0]   // 第三行
   };
   ```

3. **有效性判断**
   - 前N-1行数据到达前，窗口无效
   - 每行的前N-1个像素无效（边界处理）
   - 可选：添加zero-padding或valid-padding

4. **像素计数器**
   ```verilog
   always @(posedge clk or negedge rst_n) begin
       if (!rst_n)
           pixel_cnt <= 10'd0;
       else if (pixel_valid)
           pixel_cnt <= (pixel_cnt == 10'd783) ? 10'd0 : pixel_cnt + 1'b1;
   end
   ```

---

### 3.2 二值化卷积层 (binary_conv_layer)

#### 功能描述
- 执行二值化卷积操作
- 支持多个卷积核并行计算
- 输出特征图（可能多通道）

#### 接口定义
```verilog
module binary_conv_layer #(
    parameter KERNEL_SIZE = 3,           // 卷积核大小
    parameter NUM_KERNELS = 32,          // 卷积核数量
    parameter INPUT_WIDTH = 28,          // 输入宽度
    parameter INPUT_HEIGHT = 28          // 输入高度
)(
    input  wire                        clk,
    input  wire                        rst_n,
    input  wire [KERNEL_SIZE*KERNEL_SIZE-1:0] window_in,  // 输入窗口
    input  wire                        window_valid,      // 窗口有效
    output reg  [NUM_KERNELS-1:0]      feature_out,       // 输出特征
    output reg                         feature_valid,     // 输出有效
    output wire [9:0]                  x_pos, y_pos       // 当前位置
);
```

#### 实现要点

1. **二值化卷积计算**
   - 二值化网络中，输入和权重都是{0,1}或{-1,+1}
   - 乘法操作简化为XNOR（同或）操作
   - 累加使用popcount（计数1的个数）
   
   ```verilog
   // 单个卷积核计算
   wire [KERNEL_SIZE*KERNEL_SIZE-1:0] kernel_weights; // 预加载权重
   wire [KERNEL_SIZE*KERNEL_SIZE-1:0] xnor_result;
   
   assign xnor_result = window_in ~^ kernel_weights; // XNOR操作
   
   // 计算popcount
   integer i;
   reg [4:0] popcount;
   always @(*) begin
       popcount = 0;
       for (i = 0; i < KERNEL_SIZE*KERNEL_SIZE; i = i + 1)
           popcount = popcount + xnor_result[i];
   end
   
   // 二值化输出：popcount > threshold
   wire conv_out = (popcount > THRESHOLD);
   ```

2. **多核并行计算**
   ```verilog
   genvar k;
   generate
       for (k = 0; k < NUM_KERNELS; k = k + 1) begin : conv_cores
           binary_conv_kernel #(
               .KERNEL_SIZE(KERNEL_SIZE)
           ) kernel_inst (
               .window_in(window_in),
               .weights(kernel_weights[k]),
               .conv_out(feature_out[k])
           );
       end
   endgenerate
   ```

3. **权重存储**
   - ROM或寄存器存储预训练权重
   - 每个卷积核需要KERNEL_SIZE²位
   ```verilog
   reg [KERNEL_SIZE*KERNEL_SIZE-1:0] weights_rom [NUM_KERNELS-1:0];
   
   initial begin
       $readmemb("conv1_weights.mem", weights_rom);
   end
   ```

4. **位置追踪**
   ```verilog
   always @(posedge clk or negedge rst_n) begin
       if (!rst_n) begin
           x_pos <= 0;
           y_pos <= 0;
       end else if (window_valid) begin
           if (x_pos == OUTPUT_WIDTH - 1) begin
               x_pos <= 0;
               y_pos <= (y_pos == OUTPUT_HEIGHT - 1) ? 0 : y_pos + 1;
           end else
               x_pos <= x_pos + 1;
       end
   end
   ```

---

### 3.3 池化层 (pooling_layer)

#### 功能描述
- 实现Max Pooling降采样
- 支持多通道并行处理
- 2×2池化窗口（可配置）

#### 接口定义
```verilog
module pooling_layer #(
    parameter NUM_CHANNELS = 32,        // 输入通道数
    parameter INPUT_WIDTH = 26,         // 输入特征图宽度
    parameter INPUT_HEIGHT = 26,        // 输入特征图高度
    parameter POOL_SIZE = 2,            // 池化窗口大小
    parameter STRIDE = 2                // 步长
)(
    input  wire                      clk,
    input  wire                      rst_n,
    input  wire [NUM_CHANNELS-1:0]   feature_in,     // 输入特征
    input  wire                      feature_valid,  // 输入有效
    output reg  [NUM_CHANNELS-1:0]   pooled_out,     // 池化输出
    output reg                       pooled_valid    // 输出有效
);
```

#### 实现要点

1. **2×2 Max Pooling缓冲**
   ```verilog
   // 每个通道需要一行缓冲
   reg [NUM_CHANNELS-1:0] line_buffer [INPUT_WIDTH-1:0];
   reg [NUM_CHANNELS-1:0] current_row [1:0];  // 当前2个像素
   reg [NUM_CHANNELS-1:0] prev_row [1:0];     // 上一行2个像素
   ```

2. **Max操作**
   ```verilog
   // 对于二值化特征，max即为OR操作
   wire [NUM_CHANNELS-1:0] max_result;
   assign max_result = current_row[0] | current_row[1] | 
                       prev_row[0] | prev_row[1];
   ```

3. **步长控制**
   ```verilog
   reg [9:0] x_cnt, y_cnt;
   wire output_enable;
   
   assign output_enable = (x_cnt[0] == 1'b1) && (y_cnt[0] == 1'b1);
   
   always @(posedge clk) begin
       if (feature_valid && output_enable) begin
           pooled_out <= max_result;
           pooled_valid <= 1'b1;
       end else
           pooled_valid <= 1'b0;
   end
   ```

---

### 3.4 全连接层 (fully_connected_layer)

#### 功能描述
- 实现二值化全连接层
- 支持大规模矩阵向量乘法
- 可配置输入输出维度

#### 接口定义
```verilog
module fully_connected_layer #(
    parameter INPUT_DIM = 1568,         // 输入维度
    parameter OUTPUT_DIM = 128          // 输出维度
)(
    input  wire                      clk,
    input  wire                      rst_n,
    input  wire [INPUT_DIM-1:0]      fc_in,       // 输入向量
    input  wire                      fc_valid,    // 输入有效
    output reg  [OUTPUT_DIM-1:0]     fc_out,      // 输出向量
    output reg                       fc_ready,    // 输出就绪
    output reg  [15:0]               fc_scores [OUTPUT_DIM-1:0] // 原始分数（调试用）
);
```

#### 实现要点

1. **权重矩阵存储**
   ```verilog
   // 存储方式1：展平的大型ROM
   reg [INPUT_DIM-1:0] weight_matrix [OUTPUT_DIM-1:0];
   
   initial begin
       $readmemb("fc_weights.mem", weight_matrix);
   end
   ```

2. **二值化矩阵乘法**
   ```verilog
   genvar i;
   generate
       for (i = 0; i < OUTPUT_DIM; i = i + 1) begin : fc_neurons
           // 每个输出神经元
           wire [INPUT_DIM-1:0] xnor_result;
           assign xnor_result = fc_in ~^ weight_matrix[i];
           
           // Popcount累加
           integer j;
           reg [15:0] accumulator;
           always @(*) begin
               accumulator = 0;
               for (j = 0; j < INPUT_DIM; j = j + 1)
                   accumulator = accumulator + xnor_result[j];
           end
           
           // 二值化输出
           wire neuron_out = (accumulator > (INPUT_DIM >> 1));
           
           always @(posedge clk) begin
               if (fc_valid) begin
                   fc_out[i] <= neuron_out;
                   fc_scores[i] <= accumulator;
               end
           end
       end
   endgenerate
   ```

3. **流水线优化**
   - 对于大型全连接层，可分多周期计算
   - 将INPUT_DIM分段，累加多个周期的结果
   ```verilog
   parameter SEGMENT_SIZE = 256;
   reg [15:0] partial_sum [OUTPUT_DIM-1:0];
   reg [3:0] segment_cnt;
   ```

---

### 3.5 输出层与分类 (output_classifier)

#### 功能描述
- 接收最后全连接层输出（10个类别分数）
- 执行argmax找到最大分数索引
- 输出识别结果

#### 接口定义
```verilog
module output_classifier (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [15:0] scores [9:0],    // 10个类别的分数
    input  wire        scores_valid,    // 分数有效
    output reg  [3:0]  digit_out,       // 识别结果（0-9）
    output reg         result_valid     // 结果有效
);
```

#### 实现要点

1. **Argmax实现**
   ```verilog
   integer i;
   reg [15:0] max_score;
   reg [3:0] max_index;
   
   always @(*) begin
       max_score = scores[0];
       max_index = 4'd0;
       for (i = 1; i < 10; i = i + 1) begin
           if (scores[i] > max_score) begin
               max_score = scores[i];
               max_index = i[3:0];
           end
       end
   end
   
   always @(posedge clk or negedge rst_n) begin
       if (!rst_n) begin
           digit_out <= 4'd0;
           result_valid <= 1'b0;
       end else if (scores_valid) begin
           digit_out <= max_index;
           result_valid <= 1'b1;
       end else
           result_valid <= 1'b0;
   end
   ```

---

## 4. 流水线时序设计

### 4.1 整体时序图
```
Clock Cycle:  0    1    2    ...  783  784  785  ...  800  ...  820
Input Buffer: P0   P1   P2   ...  P783  -    -   ...   -   ...   -
Conv Layer 1: -    -    W0   ...  W781 W782 W783 ...   -   ...   -
Pool Layer 1: -    -    -    ...  P390 P391 P392 ...  P650 ...   -
Conv Layer 2: -    -    -    ...  C200 C201 C202 ...  C630 ...   -
Pool Layer 2: -    -    -    ...  P100 P101 P102 ...  P320 ...   -
FC Layer:     -    -    -    ...   -    -    -   ...   FC  ...   -
Output:       -    -    -    ...   -    -    -   ...   -   ...  Result
```

### 4.2 各阶段延迟估算

| 阶段 | 延迟（时钟周期） | 说明 |
|------|------------------|------|
| 输入缓冲 | 28×(K-1) + (K-1) | K为卷积核大小，需要填充行缓冲 |
| 卷积层1 | 1 | 组合逻辑，1周期输出 |
| 池化层1 | 2×W + 2 | W为输入宽度，需要行缓冲 |
| 卷积层2 | 1 | 同卷积层1 |
| 池化层2 | 2×W + 2 | 同池化层1 |
| 全连接 | 1-10 | 取决于是否分段计算 |
| 输出 | 1 | Argmax |

**总延迟**：约 900-1000 个时钟周期（从第一个像素输入到结果输出）

---

## 5. 控制信号与握手机制

### 5.1 Valid-Ready握手协议
```verilog
// 标准握手接口
interface stream_if;
    logic data;       // 或多位数据
    logic valid;      // 发送端：数据有效
    logic ready;      // 接收端：准备接收
endinterface

// 数据传输规则：
// - 当valid && ready同时为高时，数据传输成功
// - valid信号不能依赖ready（防止组合环）
// - ready可以依赖valid
```

### 5.2 流水线控制状态机
```verilog
// 顶层控制FSM
typedef enum logic [2:0] {
    IDLE,
    RECEIVING,
    PROCESSING,
    OUTPUT,
    DONE
} state_t;

state_t current_state, next_state;

always_comb begin
    case (current_state)
        IDLE: 
            next_state = (pixel_valid) ? RECEIVING : IDLE;
        RECEIVING:
            next_state = (pixel_cnt == 783) ? PROCESSING : RECEIVING;
        PROCESSING:
            next_state = (fc_ready) ? OUTPUT : PROCESSING;
        OUTPUT:
            next_state = (result_valid) ? DONE : OUTPUT;
        DONE:
            next_state = IDLE;
    endcase
end
```

---

## 6. 权重加载与配置

### 6.1 权重文件格式
```
// conv1_weights.mem (二进制格式)
// 每行代表一个卷积核的展平权重
101010101  // Kernel 0: 3×3 = 9 bits
110011001  // Kernel 1
...
```

### 6.2 运行时权重加载（可选）
```verilog
module weight_loader (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        load_enable,
    input  wire [7:0]  weight_data,    // 串行加载
    input  wire [15:0] weight_addr,    // 权重地址
    output reg         load_done
);
    // 实现权重RAM的写入逻辑
endmodule
```

---

## 7. 验证与测试策略

### 7.1 模块级测试
1. **输入缓冲测试**
   - 验证滑动窗口正确提取
   - 测试边界条件
   
2. **卷积层测试**
   - 使用已知输入和权重
   - 对比软件计算结果
   
3. **全连接层测试**
   - 小规模矩阵验证
   - 检查popcount准确性

### 7.2 系统级测试
```verilog
// Testbench示例
module cnn_top_tb;
    reg clk, rst_n;
    reg pixel_in, pixel_valid;
    wire [3:0] digit_out;
    wire result_valid;
    
    // 读取MNIST测试图像
    reg [783:0] test_image;
    initial begin
        $readmemb("mnist_test_0.mem", test_image);
    end
    
    // 串行输入刺激
    integer i;
    initial begin
        rst_n = 0;
        #100 rst_n = 1;
        
        for (i = 0; i < 784; i = i + 1) begin
            @(posedge clk);
            pixel_in = test_image[783-i];
            pixel_valid = 1'b1;
        end
        
        pixel_valid = 1'b0;
        
        // 等待结果
        wait(result_valid);
        $display("Recognition result: %d", digit_out);
        $finish;
    end
endmodule
```

### 7.3 仿真工具
- **ModelSim/QuestaSim**：功能仿真
- **Vivado Simulator**：时序仿真
- **VCS**：高级验证

---

## 8. 资源估算与优化

### 8.1 资源使用估算

| 模块 | LUTs | FFs | BRAM | DSP |
|------|------|-----|------|-----|
| 输入缓冲 | 500 | 896 | 0 | 0 |
| 卷积层1 (32核) | 3000 | 1000 | 2 | 0 |
| 池化层1 | 800 | 500 | 1 | 0 |
| 卷积层2 (64核) | 6000 | 2000 | 4 | 0 |
| 池化层2 | 1500 | 1000 | 1 | 0 |
| 全连接层1 | 15000 | 2000 | 10 | 0 |
| 全连接层2 | 3000 | 200 | 2 | 0 |
| 控制逻辑 | 1000 | 500 | 0 | 0 |
| **总计** | **~30K** | **~8K** | **~20** | **0** |

*适用于中等规模FPGA（如Xilinx Artix-7）*

### 8.2 优化策略

#### 8.2.1 时分复用
```verilog
// 复用卷积核硬件
// 不是32个核并行，而是1个核时分处理32次
for (i = 0; i < NUM_KERNELS; i = i + 1) begin
    @(posedge clk);
    current_kernel_weights <= weights_rom[i];
    // 计算并存储结果
end
```

#### 8.2.2 权重压缩
- 使用BRAM存储权重而非寄存器
- 权重量化（已是二值）

#### 8.2.3 Popcount优化
```verilog
// 树形加法器替代循环累加
function [7:0] popcount_tree;
    input [63:0] data;
    reg [6:0] stage1 [31:0];
    reg [7:0] stage2 [15:0];
    // ... 树形结构
endfunction
```

#### 8.2.4 流水线加深
- 在卷积和全连接层插入寄存器级
- 提高最大频率

---

## 9. 实现步骤建议

### 阶段1：基础模块实现（1-2周）
- [ ] 实现输入缓冲模块
- [ ] 实现单个卷积核计算单元
- [ ] 实现基础池化模块
- [ ] 单元测试验证

### 阶段2：层级集成（1周）
- [ ] 集成卷积层（多核并行）
- [ ] 连接输入缓冲→卷积→池化
- [ ] 添加控制逻辑
- [ ] 层级测试

### 阶段3：全连接层（1-2周）
- [ ] 实现向量展平逻辑
- [ ] 实现全连接计算
- [ ] 权重加载机制
- [ ] 优化资源使用

### 阶段4：系统集成（1周）
- [ ] 顶层模块整合
- [ ] 端到端测试
- [ ] 时序约束
- [ ] 功能验证

### 阶段5：优化与调试（1-2周）
- [ ] 性能优化
- [ ] 资源优化
- [ ] FPGA综合与布局布线
- [ ] 板级测试

---

## 10. 扩展功能

### 10.1 多图像批处理
- 连续输入多张图像
- 增加FIFO缓冲

### 10.2 动态配置
- 运行时切换网络结构
- 可重配置权重

### 10.3 性能监控
```verilog
// 添加性能计数器
reg [31:0] cycle_counter;
reg [31:0] throughput_counter;

// 吞吐量 = 图像数 / 时间
```

### 10.4 多比特激活
- 从二值扩展到2/4比特量化
- 提高精度

---

## 11. 参考资源

### 11.1 论文
- "BinaryNet: Training Deep Neural Networks with Weights and Activations Constrained to +1 or -1" (Courbariaux et al., 2016)
- "XNOR-Net: ImageNet Classification Using Binary Convolutional Neural Networks" (Rastegari et al., 2016)

### 11.2 开源项目
- finn-hlslib: Xilinx的二值化神经网络库
- hls4ml: 高级综合ML库

### 11.3 工具
- **Vivado HLS**: 高层次综合
- **PyTorch/TensorFlow**: 模型训练与量化
- **Brevitas**: PyTorch二值化库

---

## 12. 文件结构建议

```
AI_in_verilog/
├── rtl/
│   ├── cnn_top.v                 # 顶层模块
│   ├── input_buffer.v            # 输入缓冲
│   ├── binary_conv_layer.v       # 卷积层
│   ├── binary_conv_kernel.v      # 单个卷积核
│   ├── pooling_layer.v           # 池化层
│   ├── fully_connected_layer.v   # 全连接层
│   ├── output_classifier.v       # 输出分类器
│   └── utils/
│       ├── popcount.v            # Popcount模块
│       └── line_buffer.v         # 行缓冲模块
├── tb/
│   ├── cnn_top_tb.v              # 顶层测试台
│   └── module_tests/             # 各模块测试
├── weights/
│   ├── conv1_weights.mem
│   ├── conv2_weights.mem
│   ├── fc1_weights.mem
│   └── fc2_weights.mem
├── scripts/
│   ├── train_model.py            # PyTorch训练脚本
│   ├── export_weights.py         # 权重导出
│   └── generate_testdata.py     # 测试数据生成
├── constraints/
│   └── timing.xdc                # 时序约束
├── docs/
│   └── architecture.md           # 架构文档
└── sim/
    └── wave.do                   # 波形配置
```

---

## 13. 关键设计决策

### 13.1 串行vs并行输入
- ✅ **选择串行**：节省IO，适合边缘设备
- ❌ 并行：吞吐量高但IO消耗大

### 13.2 二值化级别
- ✅ **完全二值化**：{0,1}，最简单
- 或 {-1,+1}：需符号处理
- 或 三值化：{-1,0,+1}

### 13.3 卷积核大小
- 3×3：标准，参数少
- ✅ **5×5**：首层使用，感受野大
- 建议：Layer1用5×5，Layer2用3×3

### 13.4 网络深度
- **浅层**（2层卷积）：资源友好，适合MNIST
- 深层（>3层）：更高精度，需更多资源

---

## 14. 注意事项与陷阱

### 14.1 时序问题
- ⚠️ 组合逻辑路径过长（尤其是popcount）
- 解决：插入流水线寄存器

### 14.2 复位策略
- 使用异步复位，同步释放
```verilog
always @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        // 复位逻辑
    else
        // 正常逻辑
end
```

### 14.3 边界处理
- 图像边缘卷积窗口不完整
- 选择：zero-padding或valid模式

### 14.4 定点数溢出
- Popcount结果需足够位宽
- 例如：64位输入需要7位计数器（2^6=64）

### 14.5 仿真vs综合
- 某些Verilog语法仿真可过，综合不支持
- 避免：
  - 延迟语句 `#10`（仅测试台使用）
  - 初始化块中的复杂逻辑
  - 不可综合的系统任务

---

## 15. 性能指标目标

| 指标 | 目标值 | 说明 |
|------|--------|------|
| 延迟 | < 1000 cycles | 单张图像识别时间 |
| 吞吐量 | > 100K images/s | @100MHz时钟 |
| 准确率 | > 95% | MNIST测试集 |
| 功耗 | < 1W | 边缘设备友好 |
| 资源 | < 50K LUTs | 适配中低端FPGA |

---

## 总结

本文档提供了完整的Verilog CNN推理网络设计指南，涵盖：
- ✅ 串行输入流水线架构
- ✅ 二值化卷积/池化/全连接模块
- ✅ 详细接口与实现要点
- ✅ 时序控制与握手机制
- ✅ 验证测试策略
- ✅ 优化方向与实现步骤

按照本文档逐步实现，可构建一个高效的FPGA手写数字识别系统。

**下一步**：开始实现`input_buffer.v`模块，建立流水线基础。
