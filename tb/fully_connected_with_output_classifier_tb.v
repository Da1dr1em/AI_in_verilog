`timescale 1ns/1ps

module fully_connected_with_output_classifier_tb;
  localparam INPUT_SIZE = 4;
  localparam NUM_CLASSES = 3;
  localparam ACC_WIDTH = 4;
  localparam TOTAL_LATENCY = NUM_CLASSES + 3;

  localparam INPUT_SIZE_P = 5;
  localparam NUM_CLASSES_P = 4;
  localparam ACC_WIDTH_P = 5;
  localparam TOTAL_LATENCY_P = NUM_CLASSES_P + 3;

  reg clk;
  reg rst_n;
  reg [INPUT_SIZE-1:0] features_flat;
  reg features_valid;
  reg [NUM_CLASSES*INPUT_SIZE-1:0] weights_flat;
  reg [NUM_CLASSES*ACC_WIDTH-1:0] bias_flat;
  wire [NUM_CLASSES*ACC_WIDTH-1:0] scores_flat;
  wire scores_valid;
  wire [$clog2(NUM_CLASSES)-1:0] digit_out;
  wire result_valid;

  reg [INPUT_SIZE_P-1:0] features_flat_p;
  reg features_valid_p;
  reg [NUM_CLASSES_P*INPUT_SIZE_P-1:0] weights_flat_p;
  reg [NUM_CLASSES_P*ACC_WIDTH_P-1:0] bias_flat_p;
  wire [NUM_CLASSES_P*ACC_WIDTH_P-1:0] scores_flat_p;
  wire scores_valid_p;
  wire [$clog2(NUM_CLASSES_P)-1:0] digit_out_p;
  wire result_valid_p;

  integer i;
  integer result_pulse_count;

  fully_connected_layer #(
    .INPUT_SIZE(INPUT_SIZE),
    .NUM_CLASSES(NUM_CLASSES),
    .ACC_WIDTH(ACC_WIDTH)
  ) fc (
    .clk(clk),
    .rst_n(rst_n),
    .features_flat(features_flat),
    .features_valid(features_valid),
    .weights_flat(weights_flat),
    .bias_flat(bias_flat),
    .scores_flat(scores_flat),
    .scores_valid(scores_valid)
  );

  output_classifier #(
    .NUM_CLASSES(NUM_CLASSES),
    .SCORE_WIDTH(ACC_WIDTH)
  ) classifier (
    .clk(clk),
    .rst_n(rst_n),
    .scores_flat(scores_flat),
    .scores_valid(scores_valid),
    .digit_out(digit_out),
    .result_valid(result_valid)
  );

  fully_connected_layer #(
    .INPUT_SIZE(INPUT_SIZE_P),
    .NUM_CLASSES(NUM_CLASSES_P),
    .ACC_WIDTH(ACC_WIDTH_P)
  ) fc_p (
    .clk(clk),
    .rst_n(rst_n),
    .features_flat(features_flat_p),
    .features_valid(features_valid_p),
    .weights_flat(weights_flat_p),
    .bias_flat(bias_flat_p),
    .scores_flat(scores_flat_p),
    .scores_valid(scores_valid_p)
  );

  output_classifier #(
    .NUM_CLASSES(NUM_CLASSES_P),
    .SCORE_WIDTH(ACC_WIDTH_P)
  ) classifier_p (
    .clk(clk),
    .rst_n(rst_n),
    .scores_flat(scores_flat_p),
    .scores_valid(scores_valid_p),
    .digit_out(digit_out_p),
    .result_valid(result_valid_p)
  );

  always #5 clk = ~clk;

  task run_and_check_total_latency;
    input [$clog2(NUM_CLASSES)-1:0] expected_digit;
    begin
      @(posedge clk);
      #1;
      if (scores_valid !== 1'b0 || result_valid !== 1'b0) begin
        $display("ERROR: input sample cycle must have scores_valid=0/result_valid=0");
        $fatal(1);
      end

      @(negedge clk);
      features_valid = 1'b0;

      for (i = 0; i < NUM_CLASSES; i = i + 1) begin
        @(posedge clk);
        #1;
        if (scores_valid !== 1'b0 || result_valid !== 1'b0) begin
          $display("ERROR: FC compute cycle %0d should keep scores_valid=0/result_valid=0", i);
          $fatal(1);
        end
      end

      @(posedge clk);
      #1;
      if (scores_valid !== 1'b1 || result_valid !== 1'b0) begin
        $display("ERROR: FC output cycle expected scores_valid=1/result_valid=0");
        $fatal(1);
      end

      @(posedge clk);
      #1;
      if (scores_valid !== 1'b0 || result_valid !== 1'b0) begin
        $display("ERROR: classifier transition cycle expected scores_valid=0/result_valid=0");
        $fatal(1);
      end

      @(posedge clk);
      #1;
      if (scores_valid !== 1'b0 || result_valid !== 1'b1) begin
        $display("ERROR: classifier output cycle expected scores_valid=0/result_valid=1");
        $fatal(1);
      end
      if (digit_out !== expected_digit) begin
        $display("ERROR: digit_out mismatch expected=%0d got=%0d", expected_digit, digit_out);
        $fatal(1);
      end

      @(posedge clk);
      #1;
      if (result_valid !== 1'b0) begin
        $display("ERROR: result_valid must deassert after one cycle");
        $fatal(1);
      end
    end
  endtask

  task run_and_check_total_latency_p;
    input [$clog2(NUM_CLASSES_P)-1:0] expected_digit;
    begin
      @(posedge clk);
      #1;
      if (scores_valid_p !== 1'b0 || result_valid_p !== 1'b0) begin
        $display("ERROR: [P] input sample cycle must have scores_valid_p=0/result_valid_p=0");
        $fatal(1);
      end

      @(negedge clk);
      features_valid_p = 1'b0;

      for (i = 0; i < NUM_CLASSES_P; i = i + 1) begin
        @(posedge clk);
        #1;
        if (scores_valid_p !== 1'b0 || result_valid_p !== 1'b0) begin
          $display("ERROR: [P] FC compute cycle %0d should keep scores_valid_p=0/result_valid_p=0", i);
          $fatal(1);
        end
      end

      @(posedge clk);
      #1;
      if (scores_valid_p !== 1'b1 || result_valid_p !== 1'b0) begin
        $display("ERROR: [P] FC output cycle expected scores_valid_p=1/result_valid_p=0");
        $fatal(1);
      end

      @(posedge clk);
      #1;
      if (scores_valid_p !== 1'b0 || result_valid_p !== 1'b0) begin
        $display("ERROR: [P] classifier transition cycle expected scores_valid_p=0/result_valid_p=0");
        $fatal(1);
      end

      @(posedge clk);
      #1;
      if (scores_valid_p !== 1'b0 || result_valid_p !== 1'b1) begin
        $display("ERROR: [P] classifier output cycle expected scores_valid_p=0/result_valid_p=1");
        $fatal(1);
      end
      if (digit_out_p !== expected_digit) begin
        $display("ERROR: [P] digit_out_p mismatch expected=%0d got=%0d", expected_digit, digit_out_p);
        $fatal(1);
      end

      @(posedge clk);
      #1;
      if (result_valid_p !== 1'b0) begin
        $display("ERROR: [P] result_valid_p must deassert after one cycle");
        $fatal(1);
      end
    end
  endtask

  initial begin
    clk = 1'b0;
    rst_n = 1'b0;

    features_flat = {INPUT_SIZE{1'b0}};
    features_valid = 1'b0;
    weights_flat = {NUM_CLASSES*INPUT_SIZE{1'b0}};
    bias_flat = {NUM_CLASSES*ACC_WIDTH{1'b0}};

    features_flat_p = {INPUT_SIZE_P{1'b0}};
    features_valid_p = 1'b0;
    weights_flat_p = {NUM_CLASSES_P*INPUT_SIZE_P{1'b0}};
    bias_flat_p = {NUM_CLASSES_P*ACC_WIDTH_P{1'b0}};

    #12;
    rst_n = 1'b1;

    // 保留 Task 1/2 的三个已通过场景
    @(negedge clk);
    features_flat = 4'b1010;
    weights_flat = {4'b0000, 4'b1100, 4'b1010};
    bias_flat = {4'd2, 4'd1, 4'd0};
    features_valid = 1'b1;
    run_and_check_total_latency(2'd0);

    @(negedge clk);
    features_flat = 4'b1111;
    weights_flat = {4'b0000, 4'b1111, 4'b1111};
    bias_flat = {4'd0, 4'd0, 4'd0};
    features_valid = 1'b1;
    run_and_check_total_latency(2'd0);

    @(negedge clk);
    features_flat = 4'b0101;
    weights_flat = {4'b0101, 4'b1010, 4'b0101};
    bias_flat = {4'd3, 4'd0, 4'd1};
    features_valid = 1'b1;
    run_and_check_total_latency(2'd2);

    // busy-ignore 场景（baseline：故意错误，断言会有两个输出）
    @(negedge clk);
    features_flat = 4'b1010; // 事务A
    weights_flat = {4'b0000, 4'b1100, 4'b1010};
    bias_flat = {4'd2, 4'd1, 4'd0};
    features_valid = 1'b1;

    @(posedge clk);
    #1;
    if (scores_valid !== 1'b0 || result_valid !== 1'b0) begin
      $display("ERROR: busy-ignore sample cycle must keep scores_valid/result_valid low");
      $fatal(1);
    end

    @(negedge clk);
    features_flat = 4'b0000; // 事务B（busy 期间，应忽略）
    weights_flat = {4'b1111, 4'b1111, 4'b1111};
    bias_flat = {4'd2, 4'd1, 4'd0};
    features_valid = 1'b1;

    for (i = 0; i < NUM_CLASSES; i = i + 1) begin
      @(posedge clk);
      #1;
      if (scores_valid !== 1'b0 || result_valid !== 1'b0) begin
        $display("ERROR: busy-ignore FC compute cycle %0d should keep outputs low", i);
        $fatal(1);
      end
    end

    @(posedge clk);
    #1;
    if (scores_valid !== 1'b1 || result_valid !== 1'b0) begin
      $display("ERROR: busy-ignore FC output cycle mismatch");
      $fatal(1);
    end

    @(negedge clk);
    features_valid = 1'b0;

    @(posedge clk);
    #1;
    if (scores_valid !== 1'b0 || result_valid !== 1'b0) begin
      $display("ERROR: busy-ignore classifier transition cycle mismatch");
      $fatal(1);
    end

    result_pulse_count = 0;
    for (i = 0; i < TOTAL_LATENCY + 2; i = i + 1) begin
      @(posedge clk);
      #1;
      if (result_valid === 1'b1) begin
        result_pulse_count = result_pulse_count + 1;
        if (digit_out !== 2'd0) begin
          $display("ERROR: busy-ignore output must match txn A expected digit_out=0 got=%0d", digit_out);
          $fatal(1);
        end
      end
    end

    if (result_pulse_count !== 1) begin
      $display("ERROR: busy-ignore expected exactly one result_valid pulse, got %0d", result_pulse_count);
      $fatal(1);
    end

    // reset 截断旧事务场景
    @(negedge clk);
    features_flat = 4'b1111;
    weights_flat = {4'b1111, 4'b1111, 4'b1111};
    bias_flat = {4'd0, 4'd0, 4'd0};
    features_valid = 1'b1;

    @(posedge clk);
    #1;
    if (scores_valid !== 1'b0 || result_valid !== 1'b0) begin
      $display("ERROR: reset-cutoff sample cycle must keep outputs low");
      $fatal(1);
    end

    @(negedge clk);
    features_valid = 1'b0;
    rst_n = 1'b0;
    #1;
    if (scores_valid !== 1'b0 || result_valid !== 1'b0) begin
      $display("ERROR: reset-cutoff outputs must stay low during reset assertion");
      $fatal(1);
    end

    repeat (3) begin
      @(posedge clk);
      #1;
      if (scores_valid !== 1'b0 || result_valid !== 1'b0) begin
        $display("ERROR: reset-cutoff outputs must stay low while rst_n=0");
        $fatal(1);
      end
    end

    @(negedge clk);
    rst_n = 1'b1;

    for (i = 0; i < TOTAL_LATENCY + 2; i = i + 1) begin
      @(posedge clk);
      #1;
      if (scores_valid !== 1'b0 || result_valid !== 1'b0) begin
        $display("ERROR: reset-cutoff stale old transaction leaked at cycle %0d", i);
        $fatal(1);
      end
    end

    // reset 后恢复场景
    @(negedge clk);
    features_flat = 4'b0011;
    weights_flat = {4'b0000, 4'b0101, 4'b0011};
    bias_flat = {4'd2, 4'd0, 4'd1};
    features_valid = 1'b1;
    run_and_check_total_latency(2'd0);

    // 非默认参数实例场景
    @(negedge clk);
    features_flat_p = 5'b10101;
    weights_flat_p = {5'b11010, 5'b11111, 5'b01010, 5'b10101};
    bias_flat_p = {5'd0, 5'd4, 5'd2, 5'd0};
    features_valid_p = 1'b1;
    run_and_check_total_latency_p(2'd2);

    $display("PASS: fully_connected_layer + output_classifier integration scenarios");
    $finish;
  end
endmodule
