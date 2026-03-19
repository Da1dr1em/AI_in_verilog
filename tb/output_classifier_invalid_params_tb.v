`timescale 1ns/1ps

module output_classifier_invalid_params_tb;
    reg clk;
    reg rst_n;
    reg [15:0] scores_flat;
    reg scores_valid;
    wire digit_out;
    wire result_valid;

    // Illegal parameter case required by spec: NUM_CLASSES < 2
    output_classifier #(
        .NUM_CLASSES(1),
        .SCORE_WIDTH(16)
    ) dut_invalid_num_classes (
        .clk(clk),
        .rst_n(rst_n),
        .scores_flat(scores_flat),
        .scores_valid(scores_valid),
        .digit_out(digit_out),
        .result_valid(result_valid)
    );

    // Optional note: SCORE_WIDTH=0 is typically blocked by tool elaboration syntax/zero-width vectors,
    // so core negative test here focuses on NUM_CLASSES=1 explicit fatal check in RTL.

    always #5 clk = ~clk;

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        scores_flat = 16'd0;
        scores_valid = 1'b0;

        // If parameter guard does not fire, test should fail explicitly.
        #20;
        $fatal(1, "invalid-params TB expected RTL parameter check to terminate simulation, but it did not");
    end
endmodule
