////////////////////////////////////////////////////////////////////////////////////////////////////
// 输入缓冲模块
// 功能：接收串行输入的784位图像数据，维护滑动窗口供卷积层使用
// 特点：使用移位寄存器数组，支持流水线式输出
////////////////////////////////////////////////////////////////////////////////////////////////////
module input_buffer #(
    parameter IMAGE_WIDTH = 28,      // 图像宽度
    parameter IMAGE_HEIGHT = 28,     // 图像高度
    parameter KERNEL_SIZE = 5        // 卷积核大小(支持3x3或5x5)
)(
    input  wire                     clk,
    input  wire                     rst_n,
    input  wire                     pixel_in,        // 串行输入像素(0/1)
    input  wire                     pixel_valid,     // 输入数据有效信号
    output wire [KERNEL_SIZE*KERNEL_SIZE-1:0] window_out,   // 卷积窗口输出
    output wire                     window_valid,    // 窗口数据有效信号
    output wire [9:0]               pixel_cnt,       // 当前像素计数器(调试用)
    output wire                     image_done       // 单张图像输入完成信号
);

    // 需要缓存的行数
    localparam NUM_LINES = KERNEL_SIZE - 1;
    localparam TOTAL_PIXELS = IMAGE_WIDTH * IMAGE_HEIGHT;

    // 行缓冲区：存储前N-1行数据
    reg [IMAGE_WIDTH-1:0] line_buffer [NUM_LINES-1:0];

    // 当前输入行的移位寄存器
    reg [IMAGE_WIDTH-1:0] current_line;

    // 像素计数器
    reg [9:0] pixel_cnt_reg;

    // 行计数器
    reg [4:0] line_cnt;

    // 窗口有效性判断
    reg window_valid_reg;

    // 图像完成标志
    reg image_done_reg;

    // 当前像素在行中的位置
    wire [4:0] pixel_in_line;
    assign pixel_in_line = pixel_cnt_reg % IMAGE_WIDTH;

    // 像素计数器逻辑
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pixel_cnt_reg <= 10'd0;
        end else if (pixel_valid) begin
            if (pixel_cnt_reg == (TOTAL_PIXELS - 1))
                pixel_cnt_reg <= 10'd0;
            else
                pixel_cnt_reg <= pixel_cnt_reg + 1'b1;
        end
    end

    // 行计数器逻辑
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            line_cnt <= 5'd0;
        end else if (pixel_valid && pixel_cnt_reg == IMAGE_WIDTH - 1) begin
            if (line_cnt == IMAGE_HEIGHT - 1)
                line_cnt <= 5'd0;
            else
                line_cnt <= line_cnt + 1'b1;
        end
    end

    // 当前行移位寄存器
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            current_line <= {IMAGE_WIDTH{1'b0}};
        end else if (pixel_valid) begin
            current_line <= {current_line[IMAGE_WIDTH-2:0], pixel_in};
        end
    end

    // 行缓冲区更新（当一行结束时）
    genvar i;
    generate
        for (i = NUM_LINES - 1; i > 0; i = i - 1) begin : line_shift
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    line_buffer[i] <= {IMAGE_WIDTH{1'b0}};
                end else if (pixel_valid && pixel_cnt_reg == IMAGE_WIDTH - 1) begin
                    line_buffer[i] <= line_buffer[i-1];
                end
            end
        end

        // 第一行缓冲区
        always @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                line_buffer[0] <= {IMAGE_WIDTH{1'b0}};
            end else if (pixel_valid && pixel_cnt_reg == IMAGE_WIDTH - 1) begin
                line_buffer[0] <= current_line;
            end
        end
    endgenerate

    // 卷积窗口行数据
    wire [IMAGE_WIDTH-1:0] window_lines [KERNEL_SIZE-1:0];

    assign window_lines[KERNEL_SIZE-1] = current_line;
    generate
        for (i = 0; i < NUM_LINES; i = i + 1) begin : assign_lines
            assign window_lines[i] = line_buffer[i];
        end
    endgenerate

    // 从窗口行中提取KERNEL_SIZE个连续像素（采用zero-padding边界处理）
    genvar j, k;
    generate
        for (k = 0; k < KERNEL_SIZE; k = k + 1) begin : extract_rows
            for (j = 0; j < KERNEL_SIZE; j = j + 1) begin : extract_pixels
                wire [4:0] col_idx;
                wire pixel_valid_boundary;

                assign col_idx = pixel_in_line - (KERNEL_SIZE - 1) + j;
                assign pixel_valid_boundary = (pixel_in_line >= (KERNEL_SIZE - 1)) && (line_cnt >= (KERNEL_SIZE - 1)) && (col_idx < IMAGE_WIDTH);

                // 窗口像素提取（边界外补0）
                assign window_out[k*KERNEL_SIZE + j] = pixel_valid_boundary ? window_lines[k][col_idx] : 1'b0;
            end
        end
    endgenerate

    // 窗口有效性：当有足够多的行和列时才有效
    always @(*) begin
        window_valid_reg = 1'b0;
        if (pixel_valid && pixel_cnt_reg >= (KERNEL_SIZE - 1)) begin
            if (line_cnt >= (KERNEL_SIZE - 1) && pixel_in_line >= (KERNEL_SIZE - 1))
                window_valid_reg = 1'b1;
        end
    end

    // 图像完成信号
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            image_done_reg <= 1'b0;
        end else if (pixel_cnt_reg == (TOTAL_PIXELS - 1) && pixel_valid) begin
            image_done_reg <= 1'b1;
        end else begin
            image_done_reg <= 1'b0;
        end
    end

    // 输出赋值
    assign pixel_cnt = pixel_cnt_reg;
    assign window_valid = window_valid_reg;
    assign image_done = image_done_reg;

endmodule