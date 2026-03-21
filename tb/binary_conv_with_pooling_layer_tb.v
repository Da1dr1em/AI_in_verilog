`timescale 1ns/1ps

module binary_conv_with_pooling_layer_tb;
  localparam KERNEL_SIZE  = 2;
  localparam NUM_KERNELS  = 1;
  localparam NUM_CHANNELS = 1;
  localparam INPUT_WIDTH  = 2;
  localparam INPUT_HEIGHT = 2;

  localparam integer WINDOW_BITS  = KERNEL_SIZE * KERNEL_SIZE;
  localparam integer WEIGHTS_BITS = NUM_KERNELS * WINDOW_BITS;

  reg                          clk;
  reg                          rst_n;
  reg  [WINDOW_BITS-1:0]       window_in;
  reg                          window_valid;
  reg  [WEIGHTS_BITS-1:0]      weights_flat;
  wire [NUM_KERNELS-1:0]       feature_out;
  wire                         feature_valid;
  wire [NUM_CHANNELS-1:0]      pooled_out;
  wire                         pooled_valid;

  always #5 clk = ~clk;

  binary_conv_layer #(
    .KERNEL_SIZE(KERNEL_SIZE),
    .NUM_KERNELS(NUM_KERNELS)
  ) u_binary_conv_layer (
    .window_in(window_in),
    .window_valid(window_valid),
    .weights_flat(weights_flat),
    .feature_out(feature_out),
    .feature_valid(feature_valid)
  );

  pooling_layer #(
    .NUM_CHANNELS(NUM_CHANNELS),
    .INPUT_WIDTH(INPUT_WIDTH),
    .INPUT_HEIGHT(INPUT_HEIGHT)
  ) u_pooling_layer (
    .clk(clk),
    .rst_n(rst_n),
    .feature_in(feature_out),
    .feature_valid(feature_valid),
    .pooled_out(pooled_out),
    .pooled_valid(pooled_valid)
  );

  initial begin
    clk          = 1'b0;
    rst_n        = 1'b0;
    window_in    = 4'b0000;
    window_valid = 1'b0;
    weights_flat = 4'b1101;
  end

  initial begin
    repeat (2) @(posedge clk);
    @(negedge clk);
    rst_n = 1'b1;

    repeat (2) @(posedge clk);
    $display("PASS: binary_conv_layer + pooling_layer integration skeleton");
    $finish;
  end
endmodule
