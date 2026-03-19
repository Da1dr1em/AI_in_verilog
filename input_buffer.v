////////////////////////////////////////////////////////////////////////////////////////////////////
// 输入缓冲模块
// 功能：接收串行输入的图像数据，维护滑动窗口供卷积层使用
// 特点：valid-only 语义（仅在完整窗口形成时拉高 window_valid）
////////////////////////////////////////////////////////////////////////////////////////////////////
module input_buffer #(
    parameter IMAGE_WIDTH = 28,      // 图像宽度
    parameter IMAGE_HEIGHT = 28,     // 图像高度
    parameter KERNEL_SIZE = 5        // 卷积核大小
)(
    input  wire                                 clk,
    input  wire                                 rst_n,
    input  wire                                 pixel_in,        // 串行输入像素(0/1)
    input  wire                                 pixel_valid,     // 输入数据有效信号
    output wire [KERNEL_SIZE*KERNEL_SIZE-1:0]   window_out,      // 卷积窗口输出
    output wire                                 window_valid,    // 窗口数据有效信号
    output wire [9:0]                           pixel_cnt,       // 当前像素计数器(调试用)
    output wire                                 image_done       // 单张图像输入完成信号
);

    function integer clog2_safe;
        input integer value;
        integer tmp;
        begin
            tmp = value - 1;
            clog2_safe = 0;
            while (tmp > 0) begin
                tmp = tmp >> 1;
                clog2_safe = clog2_safe + 1;
            end
        end
    endfunction

    localparam integer NUM_LINES = KERNEL_SIZE - 1;
    localparam integer LINE_COUNT = (KERNEL_SIZE > 1) ? NUM_LINES : 1;
    localparam integer TOTAL_PIXELS = IMAGE_WIDTH * IMAGE_HEIGHT;

    localparam integer ROW_CNT_W = (IMAGE_HEIGHT > 1) ? clog2_safe(IMAGE_HEIGHT) : 1;
    localparam integer COL_CNT_W = (IMAGE_WIDTH > 1) ? clog2_safe(IMAGE_WIDTH) : 1;

    // 最近完成的行缓存：line_buffer[0] 为最近一行，line_buffer[1] 为再上一行...
    reg [IMAGE_WIDTH-1:0] line_buffer [LINE_COUNT-1:0];

    // 当前正在接收的行（按绝对列索引存储：bit[col]）
    reg [IMAGE_WIDTH-1:0] current_line;

    // 输出寄存
    reg [KERNEL_SIZE*KERNEL_SIZE-1:0] window_out_reg;
    reg                                window_valid_reg;
    reg                                image_done_reg;

    // 计数器
    reg [9:0] pixel_cnt_reg;
    reg [ROW_CNT_W-1:0] row_cnt;
    reg [COL_CNT_W-1:0] col_cnt;

    // 时序过程中的临时变量
    reg [IMAGE_WIDTH-1:0] updated_current_line;
    reg [KERNEL_SIZE*KERNEL_SIZE-1:0] next_window;
    reg src_pixel;
    integer i;
    integer r;
    integer c;
    integer row_delta;
    integer abs_col;

    // 规格约束：像素总数必须在 10-bit pixel_cnt 可表达范围内
    initial begin
        if (IMAGE_WIDTH < 1 || IMAGE_HEIGHT < 1 || KERNEL_SIZE < 1) begin
            $display("ERROR: IMAGE_WIDTH/IMAGE_HEIGHT/KERNEL_SIZE must be >= 1");
            $fatal(1);
        end
        if (KERNEL_SIZE > IMAGE_WIDTH || KERNEL_SIZE > IMAGE_HEIGHT) begin
            $display("ERROR: KERNEL_SIZE=%0d must be <= IMAGE_WIDTH=%0d and IMAGE_HEIGHT=%0d", KERNEL_SIZE, IMAGE_WIDTH, IMAGE_HEIGHT);
            $fatal(1);
        end
        if (TOTAL_PIXELS > 1024) begin
            $display("ERROR: TOTAL_PIXELS=%0d exceeds pixel_cnt 10-bit limit (<=1024)", TOTAL_PIXELS);
            $fatal(1);
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            current_line <= {IMAGE_WIDTH{1'b0}};
            for (i = 0; i < LINE_COUNT; i = i + 1)
                line_buffer[i] <= {IMAGE_WIDTH{1'b0}};

            window_out_reg <= {KERNEL_SIZE*KERNEL_SIZE{1'b0}};
            window_valid_reg <= 1'b0;
            image_done_reg <= 1'b0;

            pixel_cnt_reg <= 10'd0;
            row_cnt <= {ROW_CNT_W{1'b0}};
            col_cnt <= {COL_CNT_W{1'b0}};
        end else begin
            // 默认值
            image_done_reg <= 1'b0;
            window_valid_reg <= 1'b0;

            if (pixel_valid) begin
                // 把当前采样写入“当前行快照”
                updated_current_line = current_line;
                updated_current_line[col_cnt] = pixel_in;

                // 仅当完整窗口已形成时输出有效窗口
                next_window = window_out_reg;
                if ((row_cnt >= (KERNEL_SIZE - 1)) && (col_cnt >= (KERNEL_SIZE - 1))) begin
                    window_valid_reg <= 1'b1;

                    for (r = 0; r < KERNEL_SIZE; r = r + 1) begin
                        row_delta = (KERNEL_SIZE - 1) - r;
                        for (c = 0; c < KERNEL_SIZE; c = c + 1) begin
                            abs_col = col_cnt - (KERNEL_SIZE - 1) + c;

                            if (row_delta == 0)
                                src_pixel = updated_current_line[abs_col];
                            else
                                src_pixel = line_buffer[row_delta-1][abs_col];

                            next_window[r*KERNEL_SIZE + c] = src_pixel;
                        end
                    end
                end

                window_out_reg <= next_window;
                current_line <= updated_current_line;

                // 行结束：将当前行压入行缓存（KERNEL_SIZE=1 时无需历史行）
                if (col_cnt == (IMAGE_WIDTH - 1)) begin
                    if (KERNEL_SIZE > 1) begin
                        for (i = LINE_COUNT - 1; i > 0; i = i - 1)
                            line_buffer[i] <= line_buffer[i-1];
                        line_buffer[0] <= updated_current_line;
                    end

                    col_cnt <= {COL_CNT_W{1'b0}};
                    if (row_cnt == (IMAGE_HEIGHT - 1))
                        row_cnt <= {ROW_CNT_W{1'b0}};
                    else
                        row_cnt <= row_cnt + 1'b1;
                end else begin
                    col_cnt <= col_cnt + 1'b1;
                end

                // 像素计数与 image_done（在最后一个有效像素同拍拉高 image_done）
                if (pixel_cnt_reg == (TOTAL_PIXELS - 1)) begin
                    pixel_cnt_reg <= 10'd0;
                    image_done_reg <= 1'b1;
                end else begin
                    pixel_cnt_reg <= pixel_cnt_reg + 1'b1;
                end
            end
        end
    end

    assign window_out = window_out_reg;
    assign window_valid = window_valid_reg;
    assign pixel_cnt = pixel_cnt_reg;
    assign image_done = image_done_reg;

endmodule
