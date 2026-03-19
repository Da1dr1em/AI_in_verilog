`timescale 1ns/1ps

module pooling_layer_tb;
    localparam NUM_CHANNELS = 2;
    localparam INPUT_WIDTH  = 4;
    localparam INPUT_HEIGHT = 4;

    localparam NUM_CHANNELS_P = 4;
    localparam INPUT_WIDTH_P  = 4;
    localparam INPUT_HEIGHT_P = 4;

    localparam NUM_CHANNELS_O = 2;
    localparam INPUT_WIDTH_O  = 5;
    localparam INPUT_HEIGHT_O = 3;

    reg                     clk;

    reg                     rst_n;
    reg  [NUM_CHANNELS-1:0] feature_in;
    reg                     feature_valid;
    wire [NUM_CHANNELS-1:0] pooled_out;
    wire                    pooled_valid;

    reg                     rst_n_p;
    reg  [NUM_CHANNELS_P-1:0] feature_in_p;
    reg                       feature_valid_p;
    wire [NUM_CHANNELS_P-1:0] pooled_out_p;
    wire                      pooled_valid_p;

    reg                     rst_n_o;
    reg  [NUM_CHANNELS_O-1:0] feature_in_o;
    reg                     feature_valid_o;
    wire [NUM_CHANNELS_O-1:0] pooled_out_o;
    wire                    pooled_valid_o;

    integer pooled_count;
    integer row_idx;
    integer col_idx;

    integer pooled_count_p;
    integer row_idx_p;
    integer col_idx_p;

    integer pooled_count_o;
    integer row_idx_o;
    integer col_idx_o;

    reg [NUM_CHANNELS-1:0]   expected_default [0:3];
    reg [NUM_CHANNELS_P-1:0] expected_param   [0:3];
    reg [NUM_CHANNELS_O-1:0] expected_odd     [0:1];

    pooling_layer #(
        .NUM_CHANNELS(NUM_CHANNELS),
        .INPUT_WIDTH(INPUT_WIDTH),
        .INPUT_HEIGHT(INPUT_HEIGHT)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .feature_in(feature_in),
        .feature_valid(feature_valid),
        .pooled_out(pooled_out),
        .pooled_valid(pooled_valid)
    );

    pooling_layer #(
        .NUM_CHANNELS(NUM_CHANNELS_P),
        .INPUT_WIDTH(INPUT_WIDTH_P),
        .INPUT_HEIGHT(INPUT_HEIGHT_P)
    ) dut_p (
        .clk(clk),
        .rst_n(rst_n_p),
        .feature_in(feature_in_p),
        .feature_valid(feature_valid_p),
        .pooled_out(pooled_out_p),
        .pooled_valid(pooled_valid_p)
    );

    pooling_layer #(
        .NUM_CHANNELS(NUM_CHANNELS_O),
        .INPUT_WIDTH(INPUT_WIDTH_O),
        .INPUT_HEIGHT(INPUT_HEIGHT_O)
    ) dut_o (
        .clk(clk),
        .rst_n(rst_n_o),
        .feature_in(feature_in_o),
        .feature_valid(feature_valid_o),
        .pooled_out(pooled_out_o),
        .pooled_valid(pooled_valid_o)
    );

    always #5 clk = ~clk;

    task send_default_valid(input [NUM_CHANNELS-1:0] pixel_bits);
        reg expected_valid;
    begin
        feature_in    = pixel_bits;
        feature_valid = 1'b1;
        @(posedge clk);
        #1;

        expected_valid = row_idx[0] && col_idx[0];
        if (pooled_valid !== expected_valid) begin
            $fatal(1, "default pooled_valid timing mismatch at row=%0d col=%0d, expected=%0b got=%0b", row_idx, col_idx, expected_valid, pooled_valid);
        end

        if (pooled_valid) begin
            if (pooled_count > 3) begin
                $fatal(1, "default unexpected extra pooled output: %b", pooled_out);
            end
            if (pooled_out !== expected_default[pooled_count]) begin
                $fatal(1, "default output[%0d] mismatch, expected %b, got %b", pooled_count, expected_default[pooled_count], pooled_out);
            end
            pooled_count = pooled_count + 1;
        end

        if (col_idx == INPUT_WIDTH - 1) begin
            col_idx = 0;
            row_idx = row_idx + 1;
        end else begin
            col_idx = col_idx + 1;
        end
    end
    endtask

    task send_default_invalid(input [NUM_CHANNELS-1:0] pixel_bits);
    begin
        feature_in    = pixel_bits;
        feature_valid = 1'b0;
        @(posedge clk);
        #1;
        if (pooled_valid !== 1'b0) begin
            $fatal(1, "pooled_valid must stay 0 during invalid cycles");
        end
    end
    endtask

    task check_default_reset_cycles(input integer n_cycles, input [NUM_CHANNELS-1:0] drive_bits);
        integer k;
    begin
        feature_in    = drive_bits;
        feature_valid = 1'b1;
        for (k = 0; k < n_cycles; k = k + 1) begin
            @(posedge clk);
            #1;
            if (pooled_valid !== 1'b0) begin
                $fatal(1, "pooled_valid must be 0 while rst_n=0");
            end
        end
        feature_valid = 1'b0;
    end
    endtask

    task send_param_valid(input [NUM_CHANNELS_P-1:0] pixel_bits);
        reg expected_valid;
    begin
        feature_in_p    = pixel_bits;
        feature_valid_p = 1'b1;
        @(posedge clk);
        #1;

        expected_valid = row_idx_p[0] && col_idx_p[0];
        if (pooled_valid_p !== expected_valid) begin
            $fatal(1, "param pooled_valid timing mismatch at row=%0d col=%0d, expected=%0b got=%0b", row_idx_p, col_idx_p, expected_valid, pooled_valid_p);
        end

        if (pooled_valid_p) begin
            if (pooled_count_p > 3) begin
                $fatal(1, "param unexpected extra pooled output: %b", pooled_out_p);
            end
            if (pooled_out_p !== expected_param[pooled_count_p]) begin
                $fatal(1, "param output[%0d] mismatch, expected %b, got %b", pooled_count_p, expected_param[pooled_count_p], pooled_out_p);
            end
            pooled_count_p = pooled_count_p + 1;
        end

        if (col_idx_p == INPUT_WIDTH_P - 1) begin
            col_idx_p = 0;
            row_idx_p = row_idx_p + 1;
        end else begin
            col_idx_p = col_idx_p + 1;
        end
    end
    endtask

    task send_odd_valid(input [NUM_CHANNELS_O-1:0] pixel_bits);
        reg expected_valid;
    begin
        feature_in_o    = pixel_bits;
        feature_valid_o = 1'b1;
        @(posedge clk);
        #1;

        expected_valid = row_idx_o[0] && col_idx_o[0];
        if (pooled_valid_o !== expected_valid) begin
            $fatal(1, "odd pooled_valid timing mismatch at row=%0d col=%0d, expected=%0b got=%0b", row_idx_o, col_idx_o, expected_valid, pooled_valid_o);
        end

        if (pooled_valid_o) begin
            if (pooled_count_o > 1) begin
                $fatal(1, "odd unexpected extra pooled output: %b", pooled_out_o);
            end
            if (pooled_out_o !== expected_odd[pooled_count_o]) begin
                $fatal(1, "odd output[%0d] mismatch, expected %b, got %b", pooled_count_o, expected_odd[pooled_count_o], pooled_out_o);
            end
            pooled_count_o = pooled_count_o + 1;
        end

        if (col_idx_o == INPUT_WIDTH_O - 1) begin
            col_idx_o = 0;
            row_idx_o = row_idx_o + 1;
        end else begin
            col_idx_o = col_idx_o + 1;
        end
    end
    endtask

    initial begin
        clk            = 1'b0;

        rst_n          = 1'b0;
        feature_in     = {NUM_CHANNELS{1'b0}};
        feature_valid  = 1'b0;

        rst_n_p        = 1'b0;
        feature_in_p   = {NUM_CHANNELS_P{1'b0}};
        feature_valid_p= 1'b0;

        rst_n_o        = 1'b0;
        feature_in_o   = {NUM_CHANNELS_O{1'b0}};
        feature_valid_o= 1'b0;

        pooled_count   = 0;
        row_idx        = 0;
        col_idx        = 0;

        pooled_count_p = 0;
        row_idx_p      = 0;
        col_idx_p      = 0;

        pooled_count_o = 0;
        row_idx_o      = 0;
        col_idx_o      = 0;

        expected_default[0] = 2'b11;
        expected_default[1] = 2'b10;
        expected_default[2] = 2'b01;
        expected_default[3] = 2'b11;

        expected_param[0]   = 4'b0001;
        expected_param[1]   = 4'b0010;
        expected_param[2]   = 4'b0100;
        expected_param[3]   = 4'b1000;

        expected_odd[0]     = 2'b10;
        expected_odd[1]     = 2'b01;

        repeat (2) @(posedge clk);

        // Scenario 1: baseline 4x4
        rst_n = 1'b1;
        send_default_valid(2'b10); send_default_valid(2'b01); send_default_valid(2'b10); send_default_valid(2'b00);
        send_default_valid(2'b11); send_default_valid(2'b00); send_default_valid(2'b00); send_default_valid(2'b10);
        send_default_valid(2'b01); send_default_valid(2'b00); send_default_valid(2'b10); send_default_valid(2'b11);
        send_default_valid(2'b00); send_default_valid(2'b01); send_default_valid(2'b00); send_default_valid(2'b10);

        if (pooled_count !== 4) begin
            $fatal(1, "baseline expected 4 pooled outputs for 4x4 input, got %0d", pooled_count);
        end
        $display("PASS: pooling_layer basic 4x4 behavior");

        // Scenario 2: invalid cycles must not advance state or assert pooled_valid
        rst_n = 1'b0;
        check_default_reset_cycles(2, 2'b11);
        rst_n = 1'b1;
        pooled_count = 0;
        row_idx      = 0;
        col_idx      = 0;

        send_default_valid(2'b10); send_default_valid(2'b01); send_default_valid(2'b10); send_default_valid(2'b00);
        send_default_valid(2'b11);

        send_default_invalid(2'b01);
        send_default_invalid(2'b10);
        send_default_invalid(2'b11);

        send_default_valid(2'b00); send_default_valid(2'b00); send_default_valid(2'b10);
        send_default_valid(2'b01); send_default_valid(2'b00); send_default_valid(2'b10); send_default_valid(2'b11);
        send_default_valid(2'b00); send_default_valid(2'b01); send_default_valid(2'b00); send_default_valid(2'b10);

        if (pooled_count !== 4) begin
            $fatal(1, "invalid-gap expected 4 pooled outputs for 4x4 input, got %0d", pooled_count);
        end
        $display("PASS: pooling_layer invalid-cycle hold behavior");

        // Scenario 3: mid-frame reset should clear state and restart from pooled coordinate (0,0)
        pooled_count = 0;
        row_idx      = 0;
        col_idx      = 0;

        send_default_valid(2'b11); send_default_valid(2'b11); send_default_valid(2'b11); send_default_valid(2'b11);
        send_default_valid(2'b11);

        if (pooled_count !== 0) begin
            $fatal(1, "mid-reset precondition failed: expected no pooled output before reset, got %0d", pooled_count);
        end

        rst_n = 1'b0;
        check_default_reset_cycles(2, 2'b11);
        if (pooled_valid !== 1'b0) begin
            $fatal(1, "pooled_valid must remain 0 while rst_n=0");
        end

        rst_n = 1'b1;
        pooled_count = 0;
        row_idx      = 0;
        col_idx      = 0;
        expected_default[0] = 2'b00;
        expected_default[1] = 2'b00;
        expected_default[2] = 2'b00;
        expected_default[3] = 2'b00;

        send_default_valid(2'b00); send_default_valid(2'b00); send_default_valid(2'b00); send_default_valid(2'b00);
        send_default_valid(2'b00); send_default_valid(2'b00); send_default_valid(2'b00); send_default_valid(2'b00);
        send_default_valid(2'b00); send_default_valid(2'b00); send_default_valid(2'b00); send_default_valid(2'b00);
        send_default_valid(2'b00); send_default_valid(2'b00); send_default_valid(2'b00); send_default_valid(2'b00);

        if (pooled_count !== 4) begin
            $fatal(1, "mid-reset expected 4 pooled outputs after restart, got %0d", pooled_count);
        end
        $display("PASS: pooling_layer mid-frame reset behavior");

        // Hold default DUT in reset for remaining scenarios
        rst_n         = 1'b0;
        feature_valid = 1'b0;

        // Scenario 4: non-default channel parameterization (4 channels)
        rst_n_p        = 1'b1;
        pooled_count_p = 0;
        row_idx_p      = 0;
        col_idx_p      = 0;

        send_param_valid(4'b0001); send_param_valid(4'b0000); send_param_valid(4'b0010); send_param_valid(4'b0000);
        send_param_valid(4'b0000); send_param_valid(4'b0000); send_param_valid(4'b0000); send_param_valid(4'b0000);
        send_param_valid(4'b0100); send_param_valid(4'b0000); send_param_valid(4'b1000); send_param_valid(4'b0000);
        send_param_valid(4'b0000); send_param_valid(4'b0000); send_param_valid(4'b0000); send_param_valid(4'b0000);

        if (pooled_count_p !== 4) begin
            $fatal(1, "param expected 4 pooled outputs for 4x4 input, got %0d", pooled_count_p);
        end
        $display("PASS: pooling_layer 4-channel parameterized behavior");

        rst_n_p         = 1'b0;
        feature_valid_p = 1'b0;

        // Scenario 5: odd-size valid pooling (5x3) should naturally drop incomplete windows
        rst_n_o        = 1'b1;
        pooled_count_o = 0;
        row_idx_o      = 0;
        col_idx_o      = 0;

        send_odd_valid(2'b10); send_odd_valid(2'b00); send_odd_valid(2'b00); send_odd_valid(2'b01); send_odd_valid(2'b11);
        send_odd_valid(2'b00); send_odd_valid(2'b00); send_odd_valid(2'b00); send_odd_valid(2'b00); send_odd_valid(2'b00);
        send_odd_valid(2'b11); send_odd_valid(2'b11); send_odd_valid(2'b11); send_odd_valid(2'b11); send_odd_valid(2'b11);

        if (pooled_count_o !== 2) begin
            $fatal(1, "odd-size valid pooling should produce exactly 2 outputs, got %0d", pooled_count_o);
        end
        $display("PASS: pooling_layer odd-size valid behavior");

        $display("PASS: pooling_layer Task 3 coverage complete");
        $finish;
    end
endmodule
