module pooling_layer #(
    parameter NUM_CHANNELS = 8,
    parameter INPUT_WIDTH  = 24,
    parameter INPUT_HEIGHT = 24
)(
    input  wire                    clk,
    input  wire                    rst_n,
    input  wire [NUM_CHANNELS-1:0] feature_in,
    input  wire                    feature_valid,
    output reg  [NUM_CHANNELS-1:0] pooled_out,
    output reg                     pooled_valid
);
    localparam integer POOL_COLS  = INPUT_WIDTH / 2;
    localparam integer COL_CNT_W  = (INPUT_WIDTH  <= 1) ? 1 : $clog2(INPUT_WIDTH);
    localparam integer ROW_CNT_W  = (INPUT_HEIGHT <= 1) ? 1 : $clog2(INPUT_HEIGHT);
    localparam integer POOL_COL_W = (POOL_COLS    <= 1) ? 1 : $clog2(POOL_COLS);

    reg [COL_CNT_W-1:0]             col_cnt;
    reg [ROW_CNT_W-1:0]             row_cnt;
    reg [NUM_CHANNELS-1:0]          left_hold;
    reg [NUM_CHANNELS-1:0]          prev_row_pair [0:POOL_COLS-1];

    integer                         idx;
    reg [NUM_CHANNELS-1:0]          curr_row_pair;
    reg [POOL_COL_W-1:0]            pool_col_idx;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            col_cnt      <= {COL_CNT_W{1'b0}};
            row_cnt      <= {ROW_CNT_W{1'b0}};
            left_hold    <= {NUM_CHANNELS{1'b0}};
            pooled_out   <= {NUM_CHANNELS{1'b0}};
            pooled_valid <= 1'b0;
            for (idx = 0; idx < POOL_COLS; idx = idx + 1) begin
                prev_row_pair[idx] <= {NUM_CHANNELS{1'b0}};
            end
        end else begin
            pooled_valid <= 1'b0;

            if (feature_valid) begin
                if (!col_cnt[0]) begin
                    left_hold <= feature_in;
                end else begin
                    curr_row_pair = left_hold | feature_in;
                    pool_col_idx  = col_cnt >> 1;

                    if (!row_cnt[0]) begin
                        prev_row_pair[pool_col_idx] <= curr_row_pair;
                    end else begin
                        pooled_out   <= prev_row_pair[pool_col_idx] | curr_row_pair;
                        pooled_valid <= 1'b1;
                    end
                end

                if (col_cnt == INPUT_WIDTH - 1) begin
                    col_cnt <= {COL_CNT_W{1'b0}};
                    if (row_cnt == INPUT_HEIGHT - 1) begin
                        row_cnt <= {ROW_CNT_W{1'b0}};
                    end else begin
                        row_cnt <= row_cnt + 1'b1;
                    end
                end else begin
                    col_cnt <= col_cnt + 1'b1;
                end
            end
        end
    end
endmodule
