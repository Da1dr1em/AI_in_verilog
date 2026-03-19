`timescale 1ns/1ps

module output_classifier_tb;
    localparam NUM_CLASSES = 10;
    localparam SCORE_WIDTH = 16;
    localparam NUM_CLASSES_P = 6;
    localparam SCORE_WIDTH_P = 8;

    reg                                 clk;
    reg                                 rst_n;
    reg  [NUM_CLASSES*SCORE_WIDTH-1:0]  scores_flat;
    reg                                 scores_valid;
    wire [$clog2(NUM_CLASSES)-1:0]      digit_out;
    wire                                result_valid;

    reg  [NUM_CLASSES_P*SCORE_WIDTH_P-1:0] scores_flat_p;
    reg                                    scores_valid_p;
    wire [$clog2(NUM_CLASSES_P)-1:0]       digit_out_p;
    wire                                   result_valid_p;

    output_classifier #(
        .NUM_CLASSES(NUM_CLASSES),
        .SCORE_WIDTH(SCORE_WIDTH)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .scores_flat(scores_flat),
        .scores_valid(scores_valid),
        .digit_out(digit_out),
        .result_valid(result_valid)
    );

    output_classifier #(
        .NUM_CLASSES(NUM_CLASSES_P),
        .SCORE_WIDTH(SCORE_WIDTH_P)
    ) dut_p (
        .clk(clk),
        .rst_n(rst_n),
        .scores_flat(scores_flat_p),
        .scores_valid(scores_valid_p),
        .digit_out(digit_out_p),
        .result_valid(result_valid_p)
    );

    always #5 clk = ~clk;

    initial begin
        clk            = 1'b0;
        rst_n          = 1'b0;
        scores_flat    = {(NUM_CLASSES*SCORE_WIDTH){1'b0}};
        scores_valid   = 1'b0;
        scores_flat_p  = {(NUM_CLASSES_P*SCORE_WIDTH_P){1'b0}};
        scores_valid_p = 1'b0;

        repeat (2) @(posedge clk);
        rst_n = 1'b1;

        // class2 should win: [0]=3, [1]=7, [2]=15, [3]=2, remaining classes=0
        scores_flat = {
            16'd0, 16'd0, 16'd0, 16'd0, 16'd0,
            16'd0, 16'd2, 16'd15, 16'd7, 16'd3
        };
        scores_valid = 1'b1;
        @(posedge clk);
        #1;

        if (result_valid !== 1'b0) begin
            $fatal(1, "result_valid must not assert in the same cycle as scores_valid");
        end

        scores_valid = 1'b0;
        @(posedge clk);
        #1;

        if (result_valid !== 1'b1) begin
            $fatal(1, "result_valid should assert one cycle after a valid input");
        end
        if (digit_out !== 4'd2) begin
            $fatal(1, "expected digit_out=2, got %0d", digit_out);
        end

        @(posedge clk);
        #1;
        if (result_valid !== 1'b0) begin
            $fatal(1, "result_valid should return to 0 after one pulse");
        end

        // Tie-break case: class2 == class5 == 20, expect class2 (smaller index)
        scores_flat = {
            16'd0, 16'd0, 16'd0, 16'd0, 16'd20,
            16'd0, 16'd0, 16'd20, 16'd0, 16'd0
        };
        scores_valid = 1'b1;
        @(posedge clk);
        #1;

        if (result_valid !== 1'b0) begin
            $fatal(1, "result_valid must not assert in the same cycle as tie-break input");
        end

        scores_valid = 1'b0;
        @(posedge clk);
        #1;

        if (result_valid !== 1'b1) begin
            $fatal(1, "result_valid should assert one cycle after tie-break input");
        end
        if (digit_out !== 4'd2) begin
            $fatal(1, "tie-break failed: expected digit_out=2, got %0d", digit_out);
        end

        @(posedge clk);
        #1;
        if (result_valid !== 1'b0) begin
            $fatal(1, "result_valid should return to 0 after tie-break pulse");
        end

        // Slice-order case: only class0 is largest, expect class0
        scores_flat = {
            16'd0, 16'd0, 16'd0, 16'd0, 16'd0,
            16'd0, 16'd0, 16'd0, 16'd0, 16'd31
        };
        scores_valid = 1'b1;
        @(posedge clk);
        #1;

        if (result_valid !== 1'b0) begin
            $fatal(1, "result_valid must not assert in the same cycle as slice-order input");
        end

        scores_valid = 1'b0;
        @(posedge clk);
        #1;

        if (result_valid !== 1'b1) begin
            $fatal(1, "result_valid should assert one cycle after slice-order input");
        end
        if (digit_out !== 4'd0) begin
            $fatal(1, "slice-order failed: expected digit_out=0, got %0d", digit_out);
        end

        @(posedge clk);
        #1;
        if (result_valid !== 1'b0) begin
            $fatal(1, "result_valid should return to 0 after slice-order pulse");
        end

        // All-equal case: all classes are 9, expect class0
        scores_flat = {
            16'd9, 16'd9, 16'd9, 16'd9, 16'd9,
            16'd9, 16'd9, 16'd9, 16'd9, 16'd9
        };
        scores_valid = 1'b1;
        @(posedge clk);
        #1;
        if (result_valid !== 1'b0) begin
            $fatal(1, "result_valid must not assert in the same cycle as all-equal input");
        end

        scores_valid = 1'b0;
        @(posedge clk);
        #1;
        if (result_valid !== 1'b1) begin
            $fatal(1, "result_valid should assert one cycle after all-equal input");
        end
        if (digit_out !== 4'd0) begin
            $fatal(1, "all-equal failed: expected digit_out=0, got %0d", digit_out);
        end

        @(posedge clk);
        #1;
        if (result_valid !== 1'b0) begin
            $fatal(1, "result_valid should return to 0 after all-equal pulse");
        end

        // First-last tie case: class0 == class9 == 25, expect class0
        scores_flat = {
            16'd25, 16'd1, 16'd1, 16'd1, 16'd1,
            16'd1, 16'd1, 16'd1, 16'd1, 16'd25
        };
        scores_valid = 1'b1;
        @(posedge clk);
        #1;
        if (result_valid !== 1'b0) begin
            $fatal(1, "result_valid must not assert in the same cycle as first-last tie input");
        end

        scores_valid = 1'b0;
        @(posedge clk);
        #1;
        if (result_valid !== 1'b1) begin
            $fatal(1, "result_valid should assert one cycle after first-last tie input");
        end
        if (digit_out !== 4'd0) begin
            $fatal(1, "first-last tie failed: expected digit_out=0, got %0d", digit_out);
        end

        @(posedge clk);
        #1;
        if (result_valid !== 1'b0) begin
            $fatal(1, "result_valid should return to 0 after first-last tie pulse");
        end

        // Back-to-back valid case: three consecutive valid cycles
        // txn A -> class3
        scores_flat = {
            16'd0, 16'd0, 16'd0, 16'd0, 16'd0,
            16'd0, 16'd11, 16'd2, 16'd1, 16'd0
        };
        scores_valid = 1'b1;
        @(posedge clk);
        #1;
        if (result_valid !== 1'b0) begin
            $fatal(1, "back-to-back: result_valid must be 0 on first input cycle");
        end

        // txn B -> class7
        scores_flat = {
            16'd0, 16'd0, 16'd13, 16'd0, 16'd0,
            16'd0, 16'd0, 16'd0, 16'd0, 16'd0
        };
        scores_valid = 1'b1;
        @(posedge clk);
        #1;
        if (result_valid !== 1'b1 || digit_out !== 4'd3) begin
            $fatal(1, "back-to-back: expected txn A output digit=3 with valid=1, got valid=%0b digit=%0d", result_valid, digit_out);
        end

        // txn C -> class1
        scores_flat = {
            16'd0, 16'd0, 16'd0, 16'd0, 16'd0,
            16'd0, 16'd0, 16'd0, 16'd21, 16'd0
        };
        scores_valid = 1'b1;
        @(posedge clk);
        #1;
        if (result_valid !== 1'b1 || digit_out !== 4'd7) begin
            $fatal(1, "back-to-back: expected txn B output digit=7 with valid=1, got valid=%0b digit=%0d", result_valid, digit_out);
        end

        scores_valid = 1'b0;
        @(posedge clk);
        #1;
        if (result_valid !== 1'b1 || digit_out !== 4'd1) begin
            $fatal(1, "back-to-back: expected txn C output digit=1 with valid=1, got valid=%0b digit=%0d", result_valid, digit_out);
        end

        @(posedge clk);
        #1;
        if (result_valid !== 1'b0) begin
            $fatal(1, "back-to-back: result_valid should drop to 0 after final output");
        end

        // Reset case: sampled input is pending, then reset before output cycle
        scores_flat = {
            16'd0, 16'd0, 16'd0, 16'd0, 16'd0,
            16'd0, 16'd0, 16'd0, 16'd0, 16'd30
        };
        scores_valid = 1'b1;
        @(posedge clk);
        #1;
        if (result_valid !== 1'b0) begin
            $fatal(1, "reset case: result_valid must be 0 on sample cycle");
        end

        scores_valid = 1'b0;
        rst_n = 1'b0;
        #1;
        if (result_valid !== 1'b0) begin
            $fatal(1, "result_valid must stay 0 during reset");
        end
        if (digit_out !== 0) begin
            $fatal(1, "digit_out should reset to 0");
        end

        @(posedge clk);
        #1;
        if (result_valid !== 1'b0) begin
            $fatal(1, "result_valid must stay 0 during reset clock cycles");
        end
        if (digit_out !== 0) begin
            $fatal(1, "digit_out should remain 0 during reset");
        end

        rst_n = 1'b1;
        @(posedge clk);
        #1;
        if (result_valid !== 1'b0) begin
            $fatal(1, "old pending transaction must not leak after reset release");
        end

        // New transaction after reset: must produce only new result
        scores_flat = {
            16'd0, 16'd0, 16'd0, 16'd0, 16'd0,
            16'd0, 16'd0, 16'd17, 16'd0, 16'd0
        };
        scores_valid = 1'b1;
        @(posedge clk);
        #1;
        if (result_valid !== 1'b0) begin
            $fatal(1, "result_valid must not assert in same cycle after reset");
        end

        scores_valid = 1'b0;
        @(posedge clk);
        #1;
        if (result_valid !== 1'b1 || digit_out !== 4'd2) begin
            $fatal(1, "after reset: expected only new txn result digit=2, got valid=%0b digit=%0d", result_valid, digit_out);
        end

        @(posedge clk);
        #1;
        if (result_valid !== 1'b0) begin
            $fatal(1, "after reset: result_valid should return to 0");
        end

        // Non-default parameter instance test (NUM_CLASSES_P=6, SCORE_WIDTH_P=8)
        // txn P1 -> class5
        scores_flat_p = {8'd40, 8'd4, 8'd3, 8'd2, 8'd1, 8'd0};
        scores_valid_p = 1'b1;
        @(posedge clk);
        #1;
        if (result_valid_p !== 1'b0) begin
            $fatal(1, "param DUT: result_valid_p must not assert in same cycle as input");
        end

        scores_valid_p = 1'b0;
        @(posedge clk);
        #1;
        if (result_valid_p !== 1'b1 || digit_out_p !== 3'd5) begin
            $fatal(1, "param DUT: expected digit_out_p=5, got valid=%0b digit=%0d", result_valid_p, digit_out_p);
        end

        // txn P2 -> tie between class1 and class4, expect class1 (smaller index)
        scores_flat_p = {8'd1, 8'd9, 8'd2, 8'd2, 8'd9, 8'd1};
        scores_valid_p = 1'b1;
        @(posedge clk);
        #1;
        if (result_valid_p !== 1'b0) begin
            $fatal(1, "param DUT: result_valid_p must not assert in same cycle for tie input");
        end

        scores_valid_p = 1'b0;
        @(posedge clk);
        #1;
        if (result_valid_p !== 1'b1 || digit_out_p !== 3'd1) begin
            $fatal(1, "param DUT tie-break failed: expected digit_out_p=1, got valid=%0b digit=%0d", result_valid_p, digit_out_p);
        end

        @(posedge clk);
        #1;
        if (result_valid_p !== 1'b0) begin
            $fatal(1, "param DUT: result_valid_p should return to 0");
        end

        $display("PASS: output_classifier Task 3 coverage (equal/edge-tie/back-to-back/reset/param)");
        $finish;
    end
endmodule
