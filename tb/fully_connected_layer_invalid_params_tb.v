`timescale 1ns/1ps

module invalid_case_input_size_zero;
  reg clk;
  reg rst_n;
  reg [0:0] features_flat;
  reg features_valid;
  reg [1:0] weights_flat;
  reg [7:0] bias_flat;
  wire [7:0] scores_flat;
  wire scores_valid;

  initial begin
    $display("INVALID_CASE: INPUT_SIZE=0");
  end

  fully_connected_layer #(
    .INPUT_SIZE(0),
    .NUM_CLASSES(2),
    .ACC_WIDTH(4)
  ) dut (
    .clk(clk),
    .rst_n(rst_n),
    .features_flat(features_flat),
    .features_valid(features_valid),
    .weights_flat(weights_flat),
    .bias_flat(bias_flat),
    .scores_flat(scores_flat),
    .scores_valid(scores_valid)
  );
endmodule

module invalid_case_num_classes_one;
  reg clk;
  reg rst_n;
  reg [3:0] features_flat;
  reg features_valid;
  reg [3:0] weights_flat;
  reg [3:0] bias_flat;
  wire [3:0] scores_flat;
  wire scores_valid;

  initial begin
    $display("INVALID_CASE: NUM_CLASSES=1");
  end

  fully_connected_layer #(
    .INPUT_SIZE(4),
    .NUM_CLASSES(1),
    .ACC_WIDTH(4)
  ) dut (
    .clk(clk),
    .rst_n(rst_n),
    .features_flat(features_flat),
    .features_valid(features_valid),
    .weights_flat(weights_flat),
    .bias_flat(bias_flat),
    .scores_flat(scores_flat),
    .scores_valid(scores_valid)
  );
endmodule

module invalid_case_acc_width_small;
  reg clk;
  reg rst_n;
  reg [3:0] features_flat;
  reg features_valid;
  reg [7:0] weights_flat;
  reg [1:0] bias_flat;
  wire [1:0] scores_flat;
  wire scores_valid;

  initial begin
    $display("INVALID_CASE: ACC_WIDTH=1 with INPUT_SIZE=4");
  end

  fully_connected_layer #(
    .INPUT_SIZE(4),
    .NUM_CLASSES(2),
    .ACC_WIDTH(1)
  ) dut (
    .clk(clk),
    .rst_n(rst_n),
    .features_flat(features_flat),
    .features_valid(features_valid),
    .weights_flat(weights_flat),
    .bias_flat(bias_flat),
    .scores_flat(scores_flat),
    .scores_valid(scores_valid)
  );
endmodule

module fully_connected_layer_invalid_params_tb;
  invalid_case_input_size_zero u_case_input_size_zero();
  invalid_case_num_classes_one u_case_num_classes_one();
  invalid_case_acc_width_small u_case_acc_width_small();

  initial begin
    #50;
    $display("ERROR: invalid-params testbench should have failed earlier");
    $fatal(1);
  end
endmodule
