`timescale 1ns/1ps

module binary_conv_kernel_tb;
    localparam KERNEL_SIZE_3 = 3;
    localparam THRESHOLD_3   = (KERNEL_SIZE_3 * KERNEL_SIZE_3) / 2;

    localparam KERNEL_SIZE_5 = 5;
    localparam THRESHOLD_5   = (KERNEL_SIZE_5 * KERNEL_SIZE_5) / 2;

    reg  [KERNEL_SIZE_3*KERNEL_SIZE_3-1:0] window_in_3;
    reg  [KERNEL_SIZE_3*KERNEL_SIZE_3-1:0] weights_3;
    wire                                   conv_out_3;

    reg  [KERNEL_SIZE_5*KERNEL_SIZE_5-1:0] window_in_5;
    reg  [KERNEL_SIZE_5*KERNEL_SIZE_5-1:0] weights_5;
    wire                                   conv_out_5;

    binary_conv_kernel #(
        .KERNEL_SIZE(KERNEL_SIZE_3),
        .THRESHOLD(THRESHOLD_3)
    ) dut_3x3 (
        .window_in(window_in_3),
        .weights(weights_3),
        .conv_out(conv_out_3)
    );

    binary_conv_kernel #(
        .KERNEL_SIZE(KERNEL_SIZE_5),
        .THRESHOLD(THRESHOLD_5)
    ) dut_5x5 (
        .window_in(window_in_5),
        .weights(weights_5),
        .conv_out(conv_out_5)
    );

    initial begin
        // -------------------------
        // 3x3 基础与阈值测试
        // -------------------------
        window_in_3 = 9'b111111111;
        weights_3   = 9'b111111111;
        #1;
        if (conv_out_3 !== 1'b1) begin
            $display("FAIL[3x3]: full-match expected 1, got %b", conv_out_3);
            $fatal(1);
        end

        window_in_3 = 9'b000000000;
        weights_3   = 9'b111111111;
        #1;
        if (conv_out_3 !== 1'b0) begin
            $display("FAIL[3x3]: low-match expected 0, got %b", conv_out_3);
            $fatal(1);
        end

        window_in_3 = 9'b000001111; // 4 个匹配，等于阈值
        weights_3   = 9'b111111111;
        #1;
        if (conv_out_3 !== 1'b0) begin
            $display("FAIL[3x3]: threshold-boundary expected 0, got %b", conv_out_3);
            $fatal(1);
        end

        // -----------------------------------------
        // 3x3 位序增强：row-major 相关明确断言
        // -----------------------------------------

        // 1) 单点匹配：低于阈值，必须为 0
        window_in_3 = 9'b000000001;
        weights_3   = 9'b111111111;
        #1;
        if (conv_out_3 !== 1'b0) begin
            $display("FAIL[3x3-row-major]: single-point match should be below threshold, got %b", conv_out_3);
            $fatal(1);
        end

        // 2) 非对称多点匹配：应超过阈值
        // row-major 模式下匹配位数为 8 (>4)
        window_in_3 = 9'b001110011;
        weights_3   = 9'b001100011;
        #1;
        if (conv_out_3 !== 1'b1) begin
            $display("FAIL[3x3-row-major]: asymmetric multi-point match expected 1, got %b", conv_out_3);
            $fatal(1);
        end

        // 3) 镜像/转置/错误位序不应等价（均应不通过阈值）
        // 基准 row-major 编码：001/100/011
        window_in_3 = 9'b001100011;
        weights_3   = 9'b001100011;
        #1;
        if (conv_out_3 !== 1'b1) begin
            $display("FAIL[3x3-row-major]: baseline row-major encoding should match, got %b", conv_out_3);
            $fatal(1);
        end

        // 水平镜像：100/001/110
        window_in_3 = 9'b100001110;
        weights_3   = 9'b001100011;
        #1;
        if (conv_out_3 !== 1'b0) begin
            $display("FAIL[3x3-row-major]: mirrored pattern must not be equivalent, got %b", conv_out_3);
            $fatal(1);
        end

        // 转置（同时也是此用例的列主序展开）：010/001/101
        window_in_3 = 9'b010001101;
        weights_3   = 9'b001100011;
        #1;
        if (conv_out_3 !== 1'b0) begin
            $display("FAIL[3x3-row-major]: transposed/column-major pattern must not be equivalent, got %b", conv_out_3);
            $fatal(1);
        end

        // 额外错误位序：整体 bit-reverse，不应等价
        window_in_3 = 9'b110001100;
        weights_3   = 9'b001100011;
        #1;
        if (conv_out_3 !== 1'b0) begin
            $display("FAIL[3x3-row-major]: bit-reversed ordering must not be equivalent, got %b", conv_out_3);
            $fatal(1);
        end

        // -------------------------
        // 5x5 参数化实例测试（独立 DUT）
        // -------------------------
        window_in_5 = 25'b1111111111111111111111111;
        weights_5   = 25'b1111111111111111111111111;
        #1;
        if (conv_out_5 !== 1'b1) begin
            $display("FAIL[5x5]: full-match expected 1, got %b", conv_out_5);
            $fatal(1);
        end

        // 单点匹配（1 <= 12）
        window_in_5 = 25'b0000000000000000000000001;
        weights_5   = 25'b1111111111111111111111111;
        #1;
        if (conv_out_5 !== 1'b0) begin
            $display("FAIL[5x5]: single-point match expected 0, got %b", conv_out_5);
            $fatal(1);
        end

        // 阈值边界（恰好 12 个匹配）：应为 0（严格大于阈值才输出 1）
        window_in_5 = 25'b0000000000000111111111111;
        weights_5   = 25'b1111111111111111111111111;
        #1;
        if (conv_out_5 !== 1'b0) begin
            $display("FAIL[5x5]: threshold-boundary expected 0, got %b", conv_out_5);
            $fatal(1);
        end

        // 超过阈值（13 个匹配）：应为 1
        window_in_5 = 25'b0000000000001111111111111;
        weights_5   = 25'b1111111111111111111111111;
        #1;
        if (conv_out_5 !== 1'b1) begin
            $display("FAIL[5x5]: above-threshold expected 1, got %b", conv_out_5);
            $fatal(1);
        end

        $display("PASS: binary_conv_kernel 3x3 row-major checks and 5x5 parameterized checks");
        $finish;
    end
endmodule
