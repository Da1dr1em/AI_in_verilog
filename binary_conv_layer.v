module binary_conv_layer #(
    parameter KERNEL_SIZE = 5,
    parameter NUM_KERNELS = 8
)(
    input  wire [KERNEL_SIZE*KERNEL_SIZE-1:0]              window_in,
    input  wire                                            window_valid,
    input  wire [NUM_KERNELS*KERNEL_SIZE*KERNEL_SIZE-1:0] weights_flat,
    output wire [NUM_KERNELS-1:0]                          feature_out,
    output wire                                            feature_valid
);
    localparam integer KERNEL_BITS = KERNEL_SIZE * KERNEL_SIZE;

    genvar k;
    generate
        for (k = 0; k < NUM_KERNELS; k = k + 1) begin : gen_kernels
            binary_conv_kernel #(
                .KERNEL_SIZE(KERNEL_SIZE)
            ) u_kernel (
                .window_in(window_in),
                .weights(weights_flat[k*KERNEL_BITS +: KERNEL_BITS]),
                .conv_out(feature_out[k])
            );
        end
    endgenerate

    assign feature_valid = window_valid;
endmodule
