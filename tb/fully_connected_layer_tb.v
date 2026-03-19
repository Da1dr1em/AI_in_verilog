`timescale 1ns/1ps

module fully_connected_layer_tb;
  localparam INPUT_SIZE = 4;
  localparam NUM_CLASSES = 3;
  localparam ACC_WIDTH = 4;
  localparam SCORE_LATENCY = NUM_CLASSES + 1;

  localparam INPUT_SIZE_P = 5;
  localparam NUM_CLASSES_P = 4;
  localparam ACC_WIDTH_P = 5;
  localparam SCORE_LATENCY_P = NUM_CLASSES_P + 1;

  reg clk;
  reg rst_n;
  reg [INPUT_SIZE-1:0] features_flat;
  reg features_valid;
  reg [NUM_CLASSES*INPUT_SIZE-1:0] weights_flat;
  reg [NUM_CLASSES*ACC_WIDTH-1:0] bias_flat;
  wire [NUM_CLASSES*ACC_WIDTH-1:0] scores_flat;
  wire scores_valid;

  reg rst_n_p;
  reg [INPUT_SIZE_P-1:0] features_flat_p;
  reg features_valid_p;
  reg [NUM_CLASSES_P*INPUT_SIZE_P-1:0] weights_flat_p;
  reg [NUM_CLASSES_P*ACC_WIDTH_P-1:0] bias_flat_p;
  wire [NUM_CLASSES_P*ACC_WIDTH_P-1:0] scores_flat_p;
  wire scores_valid_p;

  fully_connected_layer #(
    .INPUT_SIZE(INPUT_SIZE),
    .NUM_CLASSES(NUM_CLASSES),
    .ACC_WIDTH(ACC_WIDTH)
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

  fully_connected_layer #(
    .INPUT_SIZE(INPUT_SIZE_P),
    .NUM_CLASSES(NUM_CLASSES_P),
    .ACC_WIDTH(ACC_WIDTH_P)
  ) dut_p (
    .clk(clk),
    .rst_n(rst_n_p),
    .features_flat(features_flat_p),
    .features_valid(features_valid_p),
    .weights_flat(weights_flat_p),
    .bias_flat(bias_flat_p),
    .scores_flat(scores_flat_p),
    .scores_valid(scores_valid_p)
  );

  always #5 clk = ~clk;

  integer i;
  integer valid_count;
  reg [ACC_WIDTH-1:0] score0;
  reg [ACC_WIDTH-1:0] score1;
  reg [ACC_WIDTH-1:0] score2;
  reg [ACC_WIDTH_P-1:0] score0_p;
  reg [ACC_WIDTH_P-1:0] score1_p;
  reg [ACC_WIDTH_P-1:0] score2_p;
  reg [ACC_WIDTH_P-1:0] score3_p;

  task run_and_check_latency;
    begin
      @(posedge clk);
      #1;
      if (scores_valid !== 1'b0) begin
        $display("ERROR: scores_valid asserted on input sample cycle");
        $fatal(1);
      end

      @(negedge clk);
      features_valid = 1'b0;

      for (i = 0; i < SCORE_LATENCY-1; i = i + 1) begin
        @(posedge clk);
        #1;
        if (scores_valid !== 1'b0) begin
          $display("ERROR: scores_valid asserted early at cycle %0d", i);
          $fatal(1);
        end
      end

      @(posedge clk);
      #1;
      if (scores_valid !== 1'b1) begin
        $display("ERROR: scores_valid not asserted at expected latency");
        $fatal(1);
      end

      score0 = scores_flat[ACC_WIDTH-1:0];
      score1 = scores_flat[2*ACC_WIDTH-1:ACC_WIDTH];
      score2 = scores_flat[3*ACC_WIDTH-1:2*ACC_WIDTH];

      @(posedge clk);
      #1;
      if (scores_valid !== 1'b0) begin
        $display("ERROR: scores_valid did not deassert after one cycle");
        $fatal(1);
      end
    end
  endtask

  task run_and_check_latency_p;
    begin
      @(posedge clk);
      #1;
      if (scores_valid_p !== 1'b0) begin
        $display("ERROR: scores_valid_p asserted on input sample cycle");
        $fatal(1);
      end

      @(negedge clk);
      features_valid_p = 1'b0;

      for (i = 0; i < SCORE_LATENCY_P-1; i = i + 1) begin
        @(posedge clk);
        #1;
        if (scores_valid_p !== 1'b0) begin
          $display("ERROR: scores_valid_p asserted early at cycle %0d", i);
          $fatal(1);
        end
      end

      @(posedge clk);
      #1;
      if (scores_valid_p !== 1'b1) begin
        $display("ERROR: scores_valid_p not asserted at expected latency");
        $fatal(1);
      end

      score0_p = scores_flat_p[ACC_WIDTH_P-1:0];
      score1_p = scores_flat_p[2*ACC_WIDTH_P-1:ACC_WIDTH_P];
      score2_p = scores_flat_p[3*ACC_WIDTH_P-1:2*ACC_WIDTH_P];
      score3_p = scores_flat_p[4*ACC_WIDTH_P-1:3*ACC_WIDTH_P];

      @(posedge clk);
      #1;
      if (scores_valid_p !== 1'b0) begin
        $display("ERROR: scores_valid_p did not deassert after one cycle");
        $fatal(1);
      end
    end
  endtask

  initial begin
    clk = 0;
    rst_n = 0;
    features_flat = 0;
    features_valid = 0;
    weights_flat = 0;
    bias_flat = 0;

    rst_n_p = 0;
    features_flat_p = 0;
    features_valid_p = 0;
    weights_flat_p = 0;
    bias_flat_p = 0;

    #12;
    rst_n = 1;
    rst_n_p = 1;

    // 基础场景
    @(negedge clk);
    features_flat = 4'b1010;
    weights_flat = {4'b0000, 4'b1100, 4'b1010};
    bias_flat = {4'd2, 4'd1, 4'd0};
    features_valid = 1'b1;
    run_and_check_latency();

    if (score0 !== 4'd4) begin
      $display("ERROR: basic class0 score mismatch: %0d", score0);
      $fatal(1);
    end
    if (score1 !== 4'd3) begin
      $display("ERROR: basic class1 score mismatch: %0d", score1);
      $fatal(1);
    end
    if (score2 !== 4'd4) begin
      $display("ERROR: basic class2 score mismatch: %0d", score2);
      $fatal(1);
    end

    // 场景A：权重/偏置切片顺序
    @(negedge clk);
    features_flat = 4'b1111;
    weights_flat = {4'b0000, 4'b0011, 4'b1111};
    bias_flat = {4'd0, 4'd0, 4'd0};
    features_valid = 1'b1;
    run_and_check_latency();

    if (score0 !== 4'd4) begin
      $display("ERROR: slice-order class0 score mismatch: %0d", score0);
      $fatal(1);
    end
    if (!(score1 < 4'd4 && score2 < 4'd4)) begin
      $display("ERROR: slice-order expected class1/class2 < 4, got %0d/%0d", score1, score2);
      $fatal(1);
    end

    // 场景B：偏置叠加
    @(negedge clk);
    features_flat = 4'b0101;
    weights_flat = {4'b0101, 4'b1010, 4'b0101};
    bias_flat = {4'd3, 4'd0, 4'd1};
    features_valid = 1'b1;
    run_and_check_latency();

    if (score0 !== 4'd5) begin
      $display("ERROR: bias-add class0 score mismatch: %0d", score0);
      $fatal(1);
    end
    if (score2 !== 4'd7) begin
      $display("ERROR: bias-add class2 score mismatch: %0d", score2);
      $fatal(1);
    end

    // 场景C：busy期间输入事务B必须被忽略（只输出事务A）
    @(negedge clk);
    features_flat = 4'b1010; // 事务A
    weights_flat = {4'b0000, 4'b1100, 4'b1010};
    bias_flat = {4'd2, 4'd1, 4'd0};
    features_valid = 1'b1;

    @(posedge clk);
    #1;
    if (scores_valid !== 1'b0) begin
      $display("ERROR: busy scenario scores_valid asserted on sample cycle");
      $fatal(1);
    end

    @(negedge clk);
    features_flat = 4'b0000; // 事务B（应被忽略）
    weights_flat = {4'b1111, 4'b1111, 4'b1111};
    bias_flat = {4'd2, 4'd1, 4'd0};
    features_valid = 1'b1;

    @(posedge clk);
    #1;
    if (scores_valid !== 1'b0) begin
      $display("ERROR: busy scenario scores_valid asserted too early");
      $fatal(1);
    end

    @(negedge clk);
    features_valid = 1'b0;

    valid_count = 0;
    for (i = 0; i < SCORE_LATENCY + 3; i = i + 1) begin
      @(posedge clk);
      #1;
      if (scores_valid === 1'b1) begin
        valid_count = valid_count + 1;
        if (valid_count == 1) begin
          score0 = scores_flat[ACC_WIDTH-1:0];
          score1 = scores_flat[2*ACC_WIDTH-1:ACC_WIDTH];
          score2 = scores_flat[3*ACC_WIDTH-1:2*ACC_WIDTH];

          if (score0 !== 4'd4 || score1 !== 4'd3 || score2 !== 4'd4) begin
            $display("ERROR: busy scenario first output not transaction A: %0d/%0d/%0d", score0, score1, score2);
            $fatal(1);
          end
          if (score0 === 4'd0 && score1 === 4'd1 && score2 === 4'd2) begin
            $display("ERROR: busy scenario leaked transaction B output");
            $fatal(1);
          end
        end else begin
          $display("ERROR: busy scenario observed extra scores_valid pulse, transaction B was not ignored");
          $fatal(1);
        end
      end
    end
    if (valid_count !== 1) begin
      $display("ERROR: busy scenario expected exactly one output pulse, got %0d", valid_count);
      $fatal(1);
    end

    // 场景D：复位期间清零 + 已采样旧事务不得泄漏
    @(negedge clk);
    features_flat = 4'b1111; // 旧事务
    weights_flat = {4'b1111, 4'b1111, 4'b1111};
    bias_flat = {4'd0, 4'd0, 4'd0};
    features_valid = 1'b1;

    @(posedge clk);
    #1;
    if (scores_valid !== 1'b0) begin
      $display("ERROR: reset scenario scores_valid asserted on sample cycle");
      $fatal(1);
    end

    @(negedge clk);
    features_valid = 1'b0;
    #1;
    rst_n = 1'b0;
    #1;
    if (scores_valid !== 1'b0) begin
      $display("ERROR: reset-low scores_valid must stay 0");
      $fatal(1);
    end
    if (scores_flat !== {NUM_CLASSES*ACC_WIDTH{1'b0}}) begin
      $display("ERROR: scores_flat not cleared during reset");
      $fatal(1);
    end

    repeat (2) begin
      @(posedge clk);
      #1;
      if (scores_valid !== 1'b0) begin
        $display("ERROR: reset-low scores_valid asserted");
        $fatal(1);
      end
      if (scores_flat !== {NUM_CLASSES*ACC_WIDTH{1'b0}}) begin
        $display("ERROR: scores_flat changed during reset");
        $fatal(1);
      end
    end

    @(negedge clk);
    rst_n = 1'b1;

    @(posedge clk);
    #1;
    if (scores_flat !== {NUM_CLASSES*ACC_WIDTH{1'b0}}) begin
      $display("ERROR: scores_flat not zero right after reset release");
      $fatal(1);
    end

    for (i = 0; i < SCORE_LATENCY + 1; i = i + 1) begin
      @(posedge clk);
      #1;
      if (scores_valid !== 1'b0) begin
        $display("ERROR: stale pre-reset transaction leaked at cycle %0d", i);
        $fatal(1);
      end
    end

    // 场景E：复位后新事务首个有效输出必须对应新事务
    @(negedge clk);
    features_flat = 4'b0011;
    weights_flat = {4'b0000, 4'b0101, 4'b0011};
    bias_flat = {4'd2, 4'd0, 4'd1};
    features_valid = 1'b1;
    run_and_check_latency();

    if (score0 !== 4'd5 || score1 !== 4'd2 || score2 !== 4'd4) begin
      $display("ERROR: post-reset transaction mismatch: %0d/%0d/%0d", score0, score1, score2);
      $fatal(1);
    end

    // 场景F：非默认参数实例（计分/位段顺序/固定延迟）
    @(negedge clk);
    features_flat_p = 5'b10101;
    weights_flat_p = {5'b11010, 5'b11111, 5'b01010, 5'b10101};
    bias_flat_p = {5'd0, 5'd4, 5'd2, 5'd0};
    features_valid_p = 1'b1;
    run_and_check_latency_p();

    if (score0_p !== 5'd5) begin
      $display("ERROR: non-default class0 score mismatch: %0d", score0_p);
      $fatal(1);
    end
    if (score1_p !== 5'd2) begin
      $display("ERROR: non-default class1 score mismatch: %0d", score1_p);
      $fatal(1);
    end
    if (score2_p !== 5'd7) begin
      $display("ERROR: non-default class2 score mismatch: %0d", score2_p);
      $fatal(1);
    end
    if (score3_p !== 5'd1) begin
      $display("ERROR: non-default class3 score mismatch: %0d", score3_p);
      $fatal(1);
    end

    $display("PASS: fully_connected_layer task3 scenarios");
    $finish;
  end
endmodule
