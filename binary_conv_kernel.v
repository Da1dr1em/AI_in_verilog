module binary_conv_kernel #(
    parameter KERNEL_SIZE = 5,
    parameter THRESHOLD   = (KERNEL_SIZE * KERNEL_SIZE) / 2
)(
    input  wire [KERNEL_SIZE*KERNEL_SIZE-1:0] window_in,
    input  wire [KERNEL_SIZE*KERNEL_SIZE-1:0] weights,
    output wire                               conv_out
);
    localparam integer TOTAL_BITS = KERNEL_SIZE * KERNEL_SIZE;

    wire [TOTAL_BITS-1:0] match_bits;
    integer               i;
    localparam integer    MATCH_COUNT_WIDTH = $clog2(TOTAL_BITS + 1);
    reg [MATCH_COUNT_WIDTH-1:0] match_count;

    assign match_bits = ~(window_in ^ weights);

    always @(*) begin
        match_count = 0;
        for (i = 0; i < TOTAL_BITS; i = i + 1) begin
            match_count = match_count + match_bits[i];
        end
    end

    assign conv_out = (match_count > THRESHOLD);
endmodule
