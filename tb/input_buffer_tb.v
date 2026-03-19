`timescale 1ns/1ps

module input_buffer_tb;
  // =====================
  // Main DUT: 3x3, K=2
  // =====================
  localparam MAIN_IMAGE_WIDTH  = 3;
  localparam MAIN_IMAGE_HEIGHT = 3;
  localparam MAIN_KERNEL_SIZE  = 2;

  // =====================
  // Boundary DUT #1: K=1
  // =====================
  localparam K1_IMAGE_WIDTH  = 2;
  localparam K1_IMAGE_HEIGHT = 2;
  localparam K1_KERNEL_SIZE  = 1;

  // ==========================================
  // Boundary DUT #2: IMAGE_HEIGHT == KERNEL_SIZE
  // ==========================================
  localparam EQ_IMAGE_WIDTH  = 4;
  localparam EQ_IMAGE_HEIGHT = 3;
  localparam EQ_KERNEL_SIZE  = 3;

  reg clk;

  // main DUT signals
  reg rst_n_main;
  reg pixel_in_main;
  reg pixel_valid_main;
  wire [MAIN_KERNEL_SIZE*MAIN_KERNEL_SIZE-1:0] window_out_main;
  wire window_valid_main;
  wire [9:0] pixel_cnt_main;
  wire image_done_main;

  // K=1 DUT signals
  reg rst_n_k1;
  reg pixel_in_k1;
  reg pixel_valid_k1;
  wire [K1_KERNEL_SIZE*K1_KERNEL_SIZE-1:0] window_out_k1;
  wire window_valid_k1;
  wire [9:0] pixel_cnt_k1;
  wire image_done_k1;

  // IMAGE_HEIGHT==K DUT signals
  reg rst_n_eq;
  reg pixel_in_eq;
  reg pixel_valid_eq;
  wire [EQ_KERNEL_SIZE*EQ_KERNEL_SIZE-1:0] window_out_eq;
  wire window_valid_eq;
  wire [9:0] pixel_cnt_eq;
  wire image_done_eq;

  input_buffer #(
    .IMAGE_WIDTH(MAIN_IMAGE_WIDTH),
    .IMAGE_HEIGHT(MAIN_IMAGE_HEIGHT),
    .KERNEL_SIZE(MAIN_KERNEL_SIZE)
  ) dut_main (
    .clk(clk),
    .rst_n(rst_n_main),
    .pixel_in(pixel_in_main),
    .pixel_valid(pixel_valid_main),
    .window_out(window_out_main),
    .window_valid(window_valid_main),
    .pixel_cnt(pixel_cnt_main),
    .image_done(image_done_main)
  );

  input_buffer #(
    .IMAGE_WIDTH(K1_IMAGE_WIDTH),
    .IMAGE_HEIGHT(K1_IMAGE_HEIGHT),
    .KERNEL_SIZE(K1_KERNEL_SIZE)
  ) dut_k1 (
    .clk(clk),
    .rst_n(rst_n_k1),
    .pixel_in(pixel_in_k1),
    .pixel_valid(pixel_valid_k1),
    .window_out(window_out_k1),
    .window_valid(window_valid_k1),
    .pixel_cnt(pixel_cnt_k1),
    .image_done(image_done_k1)
  );

  input_buffer #(
    .IMAGE_WIDTH(EQ_IMAGE_WIDTH),
    .IMAGE_HEIGHT(EQ_IMAGE_HEIGHT),
    .KERNEL_SIZE(EQ_KERNEL_SIZE)
  ) dut_eq (
    .clk(clk),
    .rst_n(rst_n_eq),
    .pixel_in(pixel_in_eq),
    .pixel_valid(pixel_valid_eq),
    .window_out(window_out_eq),
    .window_valid(window_valid_eq),
    .pixel_cnt(pixel_cnt_eq),
    .image_done(image_done_eq)
  );

  always #5 clk = ~clk;

  integer main_sample_idx;
  integer k1_sample_idx;
  integer eq_sample_idx;

  task check_main_done;
    input integer row;
    input integer col;
    input integer expect_done;
    begin
      if (expect_done == 0) begin
        if (image_done_main !== 1'b0) begin
          $display("ERROR(main): image_done should be 0 at row %0d col %0d sample %0d, got %b", row, col, main_sample_idx, image_done_main);
          $fatal(1);
        end
      end else begin
        if (image_done_main !== 1'b1) begin
          $display("ERROR(main): image_done should be 1 at row %0d col %0d sample %0d, got %b", row, col, main_sample_idx, image_done_main);
          $fatal(1);
        end
      end
    end
  endtask

  task main_drive_no_window;
    input pixel_value;
    input integer row;
    input integer col;
    input integer expect_done;
    begin
      @(negedge clk);
      pixel_in_main = pixel_value;
      pixel_valid_main = 1'b1;

      @(posedge clk);
      #1;
      if (window_valid_main !== 1'b0) begin
        $display("ERROR(main): window_valid should be 0 at row %0d col %0d sample %0d, got %b", row, col, main_sample_idx, window_valid_main);
        $fatal(1);
      end
      check_main_done(row, col, expect_done);
      main_sample_idx = main_sample_idx + 1;
    end
  endtask

  task main_drive_with_window;
    input pixel_value;
    input integer row;
    input integer col;
    input [MAIN_KERNEL_SIZE*MAIN_KERNEL_SIZE-1:0] expected_window;
    input integer expect_done;
    begin
      @(negedge clk);
      pixel_in_main = pixel_value;
      pixel_valid_main = 1'b1;

      @(posedge clk);
      #1;
      if (window_valid_main !== 1'b1) begin
        $display("ERROR(main): expected window_valid=1 at row %0d col %0d sample %0d, got %b", row, col, main_sample_idx, window_valid_main);
        $fatal(1);
      end
      if (window_out_main !== expected_window) begin
        $display("ERROR(main): window_out mismatch at row %0d col %0d sample %0d, got %b expected %b", row, col, main_sample_idx, window_out_main, expected_window);
        $fatal(1);
      end
      if (window_out_main[MAIN_KERNEL_SIZE*MAIN_KERNEL_SIZE-1] !== pixel_value) begin
        $display("ERROR(main): bottom-right bit should equal current pixel at row %0d col %0d sample %0d, got bit=%b pixel=%b", row, col, main_sample_idx, window_out_main[MAIN_KERNEL_SIZE*MAIN_KERNEL_SIZE-1], pixel_value);
        $fatal(1);
      end
      check_main_done(row, col, expect_done);
      main_sample_idx = main_sample_idx + 1;
    end
  endtask

  task main_pause_cycle;
    input integer expect_done;
    begin
      @(negedge clk);
      pixel_valid_main = 1'b0;
      pixel_in_main = 1'b0;

      @(posedge clk);
      #1;
      if (window_valid_main !== 1'b0) begin
        $display("ERROR(main): window_valid should be 0 during pause, sample %0d, got %b", main_sample_idx, window_valid_main);
        $fatal(1);
      end
      if (expect_done == 0) begin
        if (image_done_main !== 1'b0) begin
          $display("ERROR(main): image_done should be 0 during pause, sample %0d, got %b", main_sample_idx, image_done_main);
          $fatal(1);
        end
      end else begin
        if (image_done_main !== 1'b1) begin
          $display("ERROR(main): image_done should be 1 during pause expectation, sample %0d, got %b", main_sample_idx, image_done_main);
          $fatal(1);
        end
      end
    end
  endtask

  task main_pulse_reset_and_check_quiet;
    begin
      @(negedge clk);
      rst_n_main = 1'b0;
      pixel_valid_main = 1'b0;
      pixel_in_main = 1'b0;

      @(posedge clk);
      #1;
      if (window_valid_main !== 1'b0 || image_done_main !== 1'b0) begin
        $display("ERROR(main): reset period must keep window_valid/image_done at 0, got wv=%b done=%b", window_valid_main, image_done_main);
        $fatal(1);
      end

      @(negedge clk);
      rst_n_main = 1'b1;
      pixel_valid_main = 1'b0;
      pixel_in_main = 1'b0;

      @(posedge clk);
      #1;
      if (window_valid_main !== 1'b0 || image_done_main !== 1'b0) begin
        $display("ERROR(main): immediately after reset release, window_valid/image_done should be 0, got wv=%b done=%b", window_valid_main, image_done_main);
        $fatal(1);
      end
    end
  endtask

  task check_k1_done;
    input integer idx;
    input integer expect_done;
    begin
      if (expect_done == 0) begin
        if (image_done_k1 !== 1'b0) begin
          $display("ERROR(k1): image_done should be 0 at idx %0d sample %0d, got %b", idx, k1_sample_idx, image_done_k1);
          $fatal(1);
        end
      end else begin
        if (image_done_k1 !== 1'b1) begin
          $display("ERROR(k1): image_done should be 1 at idx %0d sample %0d, got %b", idx, k1_sample_idx, image_done_k1);
          $fatal(1);
        end
      end
    end
  endtask

  task k1_drive_valid;
    input pixel_value;
    input integer idx;
    input integer expect_done;
    begin
      @(negedge clk);
      pixel_in_k1 = pixel_value;
      pixel_valid_k1 = 1'b1;

      @(posedge clk);
      #1;
      if (window_valid_k1 !== 1'b1) begin
        $display("ERROR(k1): K=1 expects window_valid=1 on every valid pixel, idx %0d sample %0d, got %b", idx, k1_sample_idx, window_valid_k1);
        $fatal(1);
      end
      if (window_out_k1 !== pixel_value) begin
        $display("ERROR(k1): window_out should equal pixel_in for K=1, idx %0d sample %0d, got %b expected %b", idx, k1_sample_idx, window_out_k1, pixel_value);
        $fatal(1);
      end
      check_k1_done(idx, expect_done);
      k1_sample_idx = k1_sample_idx + 1;
    end
  endtask

  task k1_pause_cycle;
    input integer expect_done;
    begin
      @(negedge clk);
      pixel_valid_k1 = 1'b0;
      pixel_in_k1 = 1'b0;

      @(posedge clk);
      #1;
      if (window_valid_k1 !== 1'b0) begin
        $display("ERROR(k1): window_valid should be 0 when pixel_valid=0, sample %0d", k1_sample_idx);
        $fatal(1);
      end
      if (expect_done == 0) begin
        if (image_done_k1 !== 1'b0) begin
          $display("ERROR(k1): image_done should be 0 in idle cycle, sample %0d, got %b", k1_sample_idx, image_done_k1);
          $fatal(1);
        end
      end else begin
        if (image_done_k1 !== 1'b1) begin
          $display("ERROR(k1): image_done should be 1 in expected cycle, sample %0d, got %b", k1_sample_idx, image_done_k1);
          $fatal(1);
        end
      end
    end
  endtask

  task check_eq_done;
    input integer row;
    input integer col;
    input integer expect_done;
    begin
      if (expect_done == 0) begin
        if (image_done_eq !== 1'b0) begin
          $display("ERROR(eq): image_done should be 0 at row %0d col %0d sample %0d, got %b", row, col, eq_sample_idx, image_done_eq);
          $fatal(1);
        end
      end else begin
        if (image_done_eq !== 1'b1) begin
          $display("ERROR(eq): image_done should be 1 at row %0d col %0d sample %0d, got %b", row, col, eq_sample_idx, image_done_eq);
          $fatal(1);
        end
      end
    end
  endtask

  task eq_drive_no_window;
    input pixel_value;
    input integer row;
    input integer col;
    input integer expect_done;
    begin
      @(negedge clk);
      pixel_in_eq = pixel_value;
      pixel_valid_eq = 1'b1;

      @(posedge clk);
      #1;
      if (window_valid_eq !== 1'b0) begin
        $display("ERROR(eq): window_valid should be 0 at row %0d col %0d sample %0d, got %b", row, col, eq_sample_idx, window_valid_eq);
        $fatal(1);
      end
      check_eq_done(row, col, expect_done);
      eq_sample_idx = eq_sample_idx + 1;
    end
  endtask

  task eq_drive_with_window;
    input pixel_value;
    input integer row;
    input integer col;
    input [EQ_KERNEL_SIZE*EQ_KERNEL_SIZE-1:0] expected_window;
    input integer expect_done;
    begin
      @(negedge clk);
      pixel_in_eq = pixel_value;
      pixel_valid_eq = 1'b1;

      @(posedge clk);
      #1;
      if (window_valid_eq !== 1'b1) begin
        $display("ERROR(eq): expected window_valid=1 at row %0d col %0d sample %0d, got %b", row, col, eq_sample_idx, window_valid_eq);
        $fatal(1);
      end
      if (window_out_eq !== expected_window) begin
        $display("ERROR(eq): window_out mismatch at row %0d col %0d sample %0d, got %b expected %b", row, col, eq_sample_idx, window_out_eq, expected_window);
        $fatal(1);
      end
      check_eq_done(row, col, expect_done);
      eq_sample_idx = eq_sample_idx + 1;
    end
  endtask

  task hold_all_inputs_idle;
    begin
      pixel_valid_main = 1'b0;
      pixel_in_main = 1'b0;
      pixel_valid_k1 = 1'b0;
      pixel_in_k1 = 1'b0;
      pixel_valid_eq = 1'b0;
      pixel_in_eq = 1'b0;
    end
  endtask

  initial begin
    clk = 1'b0;

    rst_n_main = 1'b0;
    rst_n_k1 = 1'b0;
    rst_n_eq = 1'b0;
    hold_all_inputs_idle();

    main_sample_idx = 0;
    k1_sample_idx = 0;
    eq_sample_idx = 0;

    // 全局上电复位
    #12;

    // ------------------------------------------------------------
    // Scenario A: pause + image_done pulse + geometry recovery
    // ------------------------------------------------------------
    rst_n_main = 1'b1;

    // Frame A (3x3), row-major:
    // row0: 1 0 1
    // row1: 0 1 1
    // row2: 1 0 0
    main_drive_no_window(1'b1, 0, 0, 0);
    main_drive_no_window(1'b0, 0, 1, 0);
    main_drive_no_window(1'b1, 0, 2, 0);
    main_drive_no_window(1'b0, 1, 0, 0);

    // pause: 不推进几何位置，window_valid/image_done 必须保持 0
    main_pause_cycle(0);

    // 恢复后几何位置正确，首个窗口应仍出现在逻辑坐标 (1,1)
    main_drive_with_window(1'b1, 1, 1, 4'b1001, 0);
    main_drive_with_window(1'b1, 1, 2, 4'b1110, 0);
    main_drive_no_window(1'b1, 2, 0, 0);
    main_drive_with_window(1'b0, 2, 1, 4'b0110, 0);
    main_drive_with_window(1'b0, 2, 2, 4'b0011, 1); // 最后一个像素同拍 image_done=1

    // 下一拍 image_done 回到 0
    main_pause_cycle(0);

    // -----------------------------------------------------------------------
    // Scenario B: reset before any window, then verify no history leak after reset
    // -----------------------------------------------------------------------
    main_drive_no_window(1'b1, 0, 0, 0);
    main_drive_no_window(1'b1, 0, 1, 0);

    // 窗口形成前插入 reset
    main_pulse_reset_and_check_quiet();

    // reset 后重新输入新帧（旧历史不应泄漏）
    // row0: 0 1 0
    // row1: 1 1 0
    // row2: 0 1 1
    main_drive_no_window(1'b0, 0, 0, 0);
    main_drive_no_window(1'b1, 0, 1, 0);
    main_drive_no_window(1'b0, 0, 2, 0);
    main_drive_no_window(1'b1, 1, 0, 0);
    main_drive_with_window(1'b1, 1, 1, 4'b1110, 0);
    main_drive_with_window(1'b0, 1, 2, 4'b0101, 0);
    main_drive_no_window(1'b0, 2, 0, 0);
    main_drive_with_window(1'b1, 2, 1, 4'b1011, 0);
    main_drive_with_window(1'b1, 2, 2, 4'b1101, 1);
    main_pause_cycle(0);

    // ------------------------------------------------------------------------
    // Scenario C: reset after windows have formed, verify state is fully flushed
    // ------------------------------------------------------------------------
    // pre-reset partial frame:
    // row0: 1 0 0
    // row1: 1 1 x
    main_drive_no_window(1'b1, 0, 0, 0);
    main_drive_no_window(1'b0, 0, 1, 0);
    main_drive_no_window(1'b0, 0, 2, 0);
    main_drive_no_window(1'b1, 1, 0, 0);
    main_drive_with_window(1'b1, 1, 1, 4'b1101, 0); // 已形成窗口后再 reset

    // 窗口形成后插入 reset
    main_pulse_reset_and_check_quiet();

    // reset 后新帧:
    // row0: 0 0 1
    // row1: 0 1 0
    // row2: 1 1 1
    // 先检查不会提前出现窗口
    main_drive_no_window(1'b0, 0, 0, 0);
    main_drive_no_window(1'b0, 0, 1, 0);
    main_drive_no_window(1'b1, 0, 2, 0);
    main_drive_no_window(1'b0, 1, 0, 0);
    main_drive_with_window(1'b1, 1, 1, 4'b1000, 0);
    main_drive_with_window(1'b0, 1, 2, 4'b0110, 0);
    main_drive_no_window(1'b1, 2, 0, 0);
    main_drive_with_window(1'b1, 2, 1, 4'b1110, 0);
    main_drive_with_window(1'b1, 2, 2, 4'b1101, 1);
    main_pause_cycle(0);

    // ----------------------------------------------------------------------
    // Scenario D: two consecutive frames without reset (no frame contamination)
    // ----------------------------------------------------------------------
    main_pulse_reset_and_check_quiet();

    // frame1:
    // row0: 1 0 1
    // row1: 1 1 0
    // row2: 0 0 1
    main_drive_no_window(1'b1, 0, 0, 0);
    main_drive_no_window(1'b0, 0, 1, 0);
    main_drive_no_window(1'b1, 0, 2, 0);
    main_drive_no_window(1'b1, 1, 0, 0);
    main_drive_with_window(1'b1, 1, 1, 4'b1101, 0);
    main_drive_with_window(1'b0, 1, 2, 4'b0110, 0);
    main_drive_no_window(1'b0, 2, 0, 0);
    main_drive_with_window(1'b0, 2, 1, 4'b0011, 0);
    main_drive_with_window(1'b1, 2, 2, 4'b1001, 1);

    // frame2 (紧接 frame1，无 reset):
    // row0: 0 0 1
    // row1: 1 0 0
    // row2: 1 1 0
    main_drive_no_window(1'b0, 0, 0, 0);
    main_drive_no_window(1'b0, 0, 1, 0);
    main_drive_no_window(1'b1, 0, 2, 0);
    main_drive_no_window(1'b1, 1, 0, 0);

    // 手算第二帧首个有效窗口：
    // [[0,0],
    //  [1,0]] => 4'b0100
    main_drive_with_window(1'b0, 1, 1, 4'b0100, 0);
    main_drive_with_window(1'b0, 1, 2, 4'b0010, 0);
    main_drive_no_window(1'b1, 2, 0, 0);
    main_drive_with_window(1'b1, 2, 1, 4'b1101, 0);
    main_drive_with_window(1'b0, 2, 2, 4'b0100, 1);
    main_pause_cycle(0);

    // ---------------------------------
    // Scenario E: boundary KERNEL_SIZE=1
    // ---------------------------------
    rst_n_k1 = 1'b1;

    // 2x2, K=1: 每个有效像素都应产生 1x1 窗口
    k1_drive_valid(1'b1, 0, 0);
    k1_drive_valid(1'b0, 1, 0);
    k1_drive_valid(1'b1, 2, 0);
    k1_drive_valid(1'b1, 3, 1); // 4th pixel, image_done=1
    k1_pause_cycle(0);          // next cycle image_done returns to 0

    // ---------------------------------------------------------------
    // Scenario F: boundary IMAGE_HEIGHT == KERNEL_SIZE (4x3, K=3)
    // ---------------------------------------------------------------
    rst_n_eq = 1'b1;

    // row0: 1 0 1 1
    // row1: 0 1 0 1
    // row2: 1 1 0 0
    eq_drive_no_window(1'b1, 0, 0, 0);
    eq_drive_no_window(1'b0, 0, 1, 0);
    eq_drive_no_window(1'b1, 0, 2, 0);
    eq_drive_no_window(1'b1, 0, 3, 0);

    eq_drive_no_window(1'b0, 1, 0, 0);
    eq_drive_no_window(1'b1, 1, 1, 0);
    eq_drive_no_window(1'b0, 1, 2, 0);
    eq_drive_no_window(1'b1, 1, 3, 0);

    eq_drive_no_window(1'b1, 2, 0, 0);
    eq_drive_no_window(1'b1, 2, 1, 0);
    eq_drive_with_window(1'b0, 2, 2, 9'b011010101, 0);
    eq_drive_with_window(1'b0, 2, 3, 9'b001101110, 1);

    @(negedge clk);
    hold_all_inputs_idle();

    $display("PASS: input_buffer task3 extended scenarios");
    $finish;
  end
endmodule
