`timescale 1ns/1ps

module binary_conv_layer_tb;
    // Case A: 3x3, 2 kernels (slice-order focus)
    localparam KERNEL_SIZE_3 = 3;
    localparam NUM_KERNELS_3 = 2;
    localparam integer TOTAL_BITS_3 = KERNEL_SIZE_3 * KERNEL_SIZE_3;

    reg  [TOTAL_BITS_3-1:0]                     window_in_3;
    reg                                          window_valid_3;
    reg  [NUM_KERNELS_3*TOTAL_BITS_3-1:0]       weights_flat_3;
    wire [NUM_KERNELS_3-1:0]                    feature_out_3;
    wire                                         feature_valid_3;

    binary_conv_layer #(
        .KERNEL_SIZE(KERNEL_SIZE_3),
        .NUM_KERNELS(NUM_KERNELS_3)
    ) dut_3 (
        .window_in(window_in_3),
        .window_valid(window_valid_3),
        .weights_flat(weights_flat_3),
        .feature_out(feature_out_3),
        .feature_valid(feature_valid_3)
    );

    // Case B: Non-default parameterized instance with independent signals
    localparam KERNEL_SIZE_P = 3;
    localparam NUM_KERNELS_P = 4;
    localparam integer TOTAL_BITS_P = KERNEL_SIZE_P * KERNEL_SIZE_P;

    reg  [TOTAL_BITS_P-1:0]                     window_in_p;
    reg                                          window_valid_p;
    reg  [NUM_KERNELS_P*TOTAL_BITS_P-1:0]       weights_flat_p;
    wire [NUM_KERNELS_P-1:0]                    feature_out_p;
    wire                                         feature_valid_p;

    binary_conv_layer #(
        .KERNEL_SIZE(KERNEL_SIZE_P),
        .NUM_KERNELS(NUM_KERNELS_P)
    ) dut_p (
        .window_in(window_in_p),
        .window_valid(window_valid_p),
        .weights_flat(weights_flat_p),
        .feature_out(feature_out_p),
        .feature_valid(feature_valid_p)
    );

    // Case C: 5x5, 2 kernels (explicit 5x5 validation)
    localparam KERNEL_SIZE_5 = 5;
    localparam NUM_KERNELS_5 = 2;
    localparam integer TOTAL_BITS_5 = KERNEL_SIZE_5 * KERNEL_SIZE_5;

    reg  [TOTAL_BITS_5-1:0]                     window_in_5;
    reg                                          window_valid_5;
    reg  [NUM_KERNELS_5*TOTAL_BITS_5-1:0]       weights_flat_5;
    wire [NUM_KERNELS_5-1:0]                    feature_out_5;
    wire                                         feature_valid_5;

    binary_conv_layer #(
        .KERNEL_SIZE(KERNEL_SIZE_5),
        .NUM_KERNELS(NUM_KERNELS_5)
    ) dut_5 (
        .window_in(window_in_5),
        .window_valid(window_valid_5),
        .weights_flat(weights_flat_5),
        .feature_out(feature_out_5),
        .feature_valid(feature_valid_5)
    );

    function automatic calc_conv9(
        input [8:0] window_bits,
        input [8:0] weight_bits
    );
        integer i;
        integer match_count;
        begin
            match_count = 0;
            for (i = 0; i < 9; i = i + 1) begin
                if (window_bits[i] == weight_bits[i]) begin
                    match_count = match_count + 1;
                end
            end
            calc_conv9 = (match_count > 4);
        end
    endfunction

    function automatic calc_conv25(
        input [24:0] window_bits,
        input [24:0] weight_bits
    );
        integer i;
        integer match_count;
        begin
            match_count = 0;
            for (i = 0; i < 25; i = i + 1) begin
                if (window_bits[i] == weight_bits[i]) begin
                    match_count = match_count + 1;
                end
            end
            calc_conv25 = (match_count > 12);
        end
    endfunction

    initial begin
        // Init all stimuli
        window_in_3    = {TOTAL_BITS_3{1'b0}};
        window_valid_3 = 1'b0;
        weights_flat_3 = {NUM_KERNELS_3*TOTAL_BITS_3{1'b0}};

        window_in_p    = {TOTAL_BITS_P{1'b0}};
        window_valid_p = 1'b0;
        weights_flat_p = {NUM_KERNELS_P*TOTAL_BITS_P{1'b0}};

        window_in_5    = {TOTAL_BITS_5{1'b0}};
        window_valid_5 = 1'b0;
        weights_flat_5 = {NUM_KERNELS_5*TOTAL_BITS_5{1'b0}};

        #1;

        // ------------------------------------------------------------------
        // Case A0: window_valid=0 coverage (3x3)
        // ------------------------------------------------------------------
        window_in_3    = 9'b001_011_101;
        window_valid_3 = 1'b0;
        weights_flat_3 = {
            9'b111_000_111,
            9'b000_111_000
        };
        #1;

        if (feature_valid_3 !== 1'b0) begin
            $fatal(1, "Case A0: feature_valid_3 should be 0 when window_valid_3=0");
        end

        // Change inputs while invalid; outputs may change combinationally,
        // but they must not be treated as valid results because feature_valid_3 remains 0.
        window_in_3    = 9'b110_100_010;
        weights_flat_3 = {
            9'b001_110_101,
            9'b110_100_010
        };
        #1;

        if (feature_valid_3 !== 1'b0) begin
            $fatal(1, "Case A0: feature_valid_3 should remain 0 when inputs change under window_valid_3=0");
        end

        // ------------------------------------------------------------------
        // Case A: Explicit slice-order and bit-pattern checks (3x3, 2 kernels)
        // ------------------------------------------------------------------
        window_in_3    = 9'b101_110_011;
        window_valid_3 = 1'b1;

        // weights_flat_3[8:0]   -> kernel 0
        // weights_flat_3[17:9]  -> kernel 1
        weights_flat_3 = {
            9'b010_001_100, // kernel 1 (mostly mismatch -> expect 0)
            9'b101_110_011  // kernel 0 (exact match      -> expect 1)
        };
        #1;

        if (feature_valid_3 !== 1'b1) begin
            $fatal(1, "Case A: feature_valid_3 should follow window_valid_3");
        end

        if (feature_out_3 !== 2'b01) begin
            $fatal(1, "Case A: feature_out_3 bit pattern mismatch, expected 2'b01, got %b", feature_out_3);
        end
        if (feature_out_3[0] !== calc_conv9(window_in_3, weights_flat_3[8:0])) begin
            $fatal(1, "Case A: feature_out_3[0] mismatch with weights_flat_3[8:0]");
        end
        if (feature_out_3[1] !== calc_conv9(window_in_3, weights_flat_3[17:9])) begin
            $fatal(1, "Case A: feature_out_3[1] mismatch with weights_flat_3[17:9]");
        end

        // Swap slice order to explicitly prove mapping direction
        weights_flat_3 = {
            9'b101_110_011, // kernel 1 now exact match -> expect 1 on bit[1]
            9'b010_001_100  // kernel 0 now mismatch    -> expect 0 on bit[0]
        };
        #1;

        if (feature_out_3 !== 2'b10) begin
            $fatal(1, "Case A-swap: feature_out_3 bit pattern mismatch, expected 2'b10, got %b", feature_out_3);
        end
        if (feature_out_3[0] !== calc_conv9(window_in_3, weights_flat_3[8:0])) begin
            $fatal(1, "Case A-swap: feature_out_3[0] mismatch with weights_flat_3[8:0]");
        end
        if (feature_out_3[1] !== calc_conv9(window_in_3, weights_flat_3[17:9])) begin
            $fatal(1, "Case A-swap: feature_out_3[1] mismatch with weights_flat_3[17:9]");
        end

        // ------------------------------------------------------------------
        // Case B: Non-default parameterized instance (3x3, 4 kernels)
        // ------------------------------------------------------------------
        window_in_p    = 9'b111_000_111;
        window_valid_p = 1'b1;
        // bit pattern expectation by kernel index: [k3 k2 k1 k0] = 0 1 0 1
        weights_flat_p = {
            9'b000_111_001, // k3 -> 0
            9'b111_000_110, // k2 -> 1
            9'b000_111_000, // k1 -> 0
            9'b111_000_111  // k0 -> 1
        };
        #1;

        if (feature_valid_p !== 1'b1) begin
            $fatal(1, "Case B: feature_valid_p should follow window_valid_p");
        end
        if (feature_out_p !== 4'b0101) begin
            $fatal(1, "Case B: feature_out_p bit pattern mismatch, expected 4'b0101, got %b", feature_out_p);
        end
        if (feature_out_p[0] !== calc_conv9(window_in_p, weights_flat_p[8:0])) begin
            $fatal(1, "Case B: feature_out_p[0] mismatch");
        end
        if (feature_out_p[1] !== calc_conv9(window_in_p, weights_flat_p[17:9])) begin
            $fatal(1, "Case B: feature_out_p[1] mismatch");
        end
        if (feature_out_p[2] !== calc_conv9(window_in_p, weights_flat_p[26:18])) begin
            $fatal(1, "Case B: feature_out_p[2] mismatch");
        end
        if (feature_out_p[3] !== calc_conv9(window_in_p, weights_flat_p[35:27])) begin
            $fatal(1, "Case B: feature_out_p[3] mismatch");
        end

        // ------------------------------------------------------------------
        // Case C: 5x5 explicit slice checks (2 kernels)
        // ------------------------------------------------------------------
        window_in_5    = 25'b10101_11000_01111_00011_10110;
        window_valid_5 = 1'b1;
        weights_flat_5 = {
            25'b01010_00111_10000_11100_01001, // kernel 1 (inverse -> expect 0)
            25'b10101_11000_01111_00011_10110  // kernel 0 (exact   -> expect 1)
        };
        #1;

        if (feature_valid_5 !== window_valid_5) begin
            $fatal(1, "Case C: feature_valid_5 should equal window_valid_5");
        end

        // Mandatory explicit mapping checks:
        // feature_out_5[0] <-> weights_flat_5[24:0]
        // feature_out_5[1] <-> weights_flat_5[49:25]
        if (feature_out_5[0] !== calc_conv25(window_in_5, weights_flat_5[24:0])) begin
            $fatal(1, "Case C: feature_out_5[0] mismatch with weights_flat_5[24:0]");
        end
        if (feature_out_5[1] !== calc_conv25(window_in_5, weights_flat_5[49:25])) begin
            $fatal(1, "Case C: feature_out_5[1] mismatch with weights_flat_5[49:25]");
        end

        if (feature_out_5 !== 2'b01) begin
            $fatal(1, "Case C: feature_out_5 bit pattern mismatch, expected 2'b01, got %b", feature_out_5);
        end

        $display("binary_conv_layer_tb passed (slice-order + parameterized + 5x5 checks)");
        $finish;
    end
endmodule
