module fully_connected_layer #(
  parameter INPUT_SIZE = 1,
  parameter NUM_CLASSES = 10,
  parameter ACC_WIDTH = 16
) (
  input wire clk,
  input wire rst_n,
  input wire [INPUT_SIZE-1:0] features_flat,
  input wire features_valid,
  input wire [NUM_CLASSES*INPUT_SIZE-1:0] weights_flat,
  input wire [NUM_CLASSES*ACC_WIDTH-1:0] bias_flat,
  output reg [NUM_CLASSES*ACC_WIDTH-1:0] scores_flat,
  output reg scores_valid
);

  localparam CLASS_IDX_W = (NUM_CLASSES <= 1) ? 1 : $clog2(NUM_CLASSES);
  localparam POPCOUNT_W = $clog2(INPUT_SIZE + 1);
  localparam ST_IDLE = 2'd0;
  localparam ST_RUN = 2'd1;
  localparam ST_OUTPUT = 2'd2;

  reg [1:0] state;
  reg [INPUT_SIZE-1:0] features_reg;
  reg [NUM_CLASSES*INPUT_SIZE-1:0] weights_reg;
  reg [NUM_CLASSES*ACC_WIDTH-1:0] bias_reg;
  reg [NUM_CLASSES*ACC_WIDTH-1:0] scores_buf;
  reg [CLASS_IDX_W-1:0] class_idx;

  wire [INPUT_SIZE-1:0] class_weights;
  wire [INPUT_SIZE-1:0] match_bits;
  wire [ACC_WIDTH-1:0] class_bias;
  wire [ACC_WIDTH-1:0] class_score;
  wire [ACC_WIDTH-1:0] popcount_ext;
  wire [ACC_WIDTH-1:0] class_score_full;

  reg [POPCOUNT_W-1:0] popcount;
  integer i;

  initial begin
    if (INPUT_SIZE < 1) begin
      $fatal(1, "fully_connected_layer requires INPUT_SIZE >= 1");
    end
    if (NUM_CLASSES < 2) begin
      $fatal(1, "fully_connected_layer requires NUM_CLASSES >= 2");
    end
    if (ACC_WIDTH < $clog2(INPUT_SIZE + 1)) begin
      $fatal(1, "fully_connected_layer requires ACC_WIDTH >= $clog2(INPUT_SIZE + 1)");
    end
  end

  assign class_weights = weights_reg[class_idx*INPUT_SIZE +: INPUT_SIZE];
  assign match_bits = ~(features_reg ^ class_weights);
  assign class_bias = bias_reg[class_idx*ACC_WIDTH +: ACC_WIDTH];
  assign popcount_ext = {{(ACC_WIDTH-POPCOUNT_W){1'b0}}, popcount};
  assign class_score_full = popcount_ext + class_bias;
  assign class_score = class_score_full;

  always @(*) begin
    popcount = {POPCOUNT_W{1'b0}};
    for (i = 0; i < INPUT_SIZE; i = i + 1) begin
      popcount = popcount + {{(POPCOUNT_W-1){1'b0}}, match_bits[i]};
    end
  end

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state <= ST_IDLE;
      features_reg <= {INPUT_SIZE{1'b0}};
      weights_reg <= {NUM_CLASSES*INPUT_SIZE{1'b0}};
      bias_reg <= {NUM_CLASSES*ACC_WIDTH{1'b0}};
      scores_buf <= {NUM_CLASSES*ACC_WIDTH{1'b0}};
      class_idx <= {CLASS_IDX_W{1'b0}};
      scores_flat <= {NUM_CLASSES*ACC_WIDTH{1'b0}};
      scores_valid <= 1'b0;
    end else begin
      scores_valid <= 1'b0;
      case (state)
        ST_IDLE: begin
          if (features_valid) begin
            features_reg <= features_flat;
            weights_reg <= weights_flat;
            bias_reg <= bias_flat;
            scores_buf <= {NUM_CLASSES*ACC_WIDTH{1'b0}};
            class_idx <= {CLASS_IDX_W{1'b0}};
            state <= ST_RUN;
          end
        end

        ST_RUN: begin
          scores_buf[class_idx*ACC_WIDTH +: ACC_WIDTH] <= class_score;
          if (class_idx == NUM_CLASSES-1) begin
            state <= ST_OUTPUT;
          end else begin
            class_idx <= class_idx + 1'b1;
          end
        end

        ST_OUTPUT: begin
          scores_flat <= scores_buf;
          scores_valid <= 1'b1;
          state <= ST_IDLE;
        end

        default: begin
          state <= ST_IDLE;
        end
      endcase
    end
  end
endmodule
