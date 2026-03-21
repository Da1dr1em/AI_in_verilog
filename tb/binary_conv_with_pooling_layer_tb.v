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

  integer feature_count;
  integer next_feature_count;

  function expected_feature_by_index;
    input integer feature_index;
    begin
      case (feature_index)
        1: expected_feature_by_index = 1'b1;
        2: expected_feature_by_index = 1'b0;
        3: expected_feature_by_index = 1'b1;
        4: expected_feature_by_index = 1'b0;
        default: expected_feature_by_index = 1'bx;
      endcase
    end
  endfunction

  task drive_window;
    input [KERNEL_SIZE*KERNEL_SIZE-1:0] window_bits;
    begin
      @(negedge clk);
      window_in    = window_bits;
      window_valid = 1'b1;
    end
  endtask

  task check_non_output_event;
    input [KERNEL_SIZE*KERNEL_SIZE-1:0] expected_window;
    begin
      @(posedge clk);
      #1;
      next_feature_count = feature_count + 1;
      if (feature_valid !== 1'b1) begin
        $fatal(1, "event %0d feature_valid mismatch, expected=1 got=%0b", next_feature_count, feature_valid);
      end
      if (window_in !== expected_window) begin
        $fatal(1, "event %0d window_in mismatch, expected=%b got=%b", next_feature_count, expected_window, window_in);
      end
      if (feature_out[0] !== expected_feature_by_index(next_feature_count)) begin
        $fatal(1, "event %0d feature_out mismatch, expected=%0b got=%0b", next_feature_count, expected_feature_by_index(next_feature_count), feature_out[0]);
      end
      if (pooled_valid !== 1'b0) begin
        $fatal(1, "event %0d pooled_valid mismatch, expected=0 got=%0b", next_feature_count, pooled_valid);
      end
      feature_count = next_feature_count;
    end
  endtask

  task check_output_event;
    input [KERNEL_SIZE*KERNEL_SIZE-1:0] expected_window;
    begin
      @(posedge clk);
      #1;
      next_feature_count = feature_count + 1;
      if (feature_valid !== 1'b1) begin
        $fatal(1, "event %0d feature_valid mismatch, expected=1 got=%0b", next_feature_count, feature_valid);
      end
      if (window_in !== expected_window) begin
        $fatal(1, "event %0d window_in mismatch, expected=%b got=%b", next_feature_count, expected_window, window_in);
      end
      if (feature_out[0] !== expected_feature_by_index(next_feature_count)) begin
        $fatal(1, "event %0d feature_out mismatch, expected=%0b got=%0b", next_feature_count, expected_feature_by_index(next_feature_count), feature_out[0]);
      end
      if (pooled_valid !== 1'b1) begin
        $fatal(1, "event %0d pooled_valid mismatch, expected=1 got=%0b", next_feature_count, pooled_valid);
      end
      if (pooled_out[0] !== 1'b1) begin
        // Root cause note: no deviation observed in direct-connect conv-to-pooling integration scenarios.
        $fatal(1, "event %0d pooled_out mismatch, expected=1 got=%0b", next_feature_count, pooled_out[0]);
      end
      feature_count = next_feature_count;
    end
  endtask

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
    clk           = 1'b0;
    rst_n         = 1'b0;
    window_in     = 4'b0000;
    window_valid  = 1'b0;
    weights_flat  = 4'b1101;
    feature_count = 0;
  end

  initial begin
    repeat (2) @(posedge clk);
    @(negedge clk);
    rst_n = 1'b1;

    drive_window(4'b1001);
    check_non_output_event(4'b1001);

    drive_window(4'b1110);
    check_non_output_event(4'b1110);

    drive_window(4'b1101);
    check_non_output_event(4'b1101);

    drive_window(4'b0100);
    check_output_event(4'b0100);

    @(negedge clk);
    window_in    = 4'b0000;
    window_valid = 1'b0;

    if (feature_count !== 4) begin
      $fatal(1, "feature_count mismatch, expected=4 got=%0d", feature_count);
    end
    // Step 6 first full run record: RED (missing main-repo tb path).
    $display("PASS: binary_conv_layer + pooling_layer integration scenarios");
    $finish;
  end
endmodule
