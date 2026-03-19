module output_classifier #(
    parameter NUM_CLASSES = 10,
    parameter SCORE_WIDTH = 16
)(
    input  wire                                clk,
    input  wire                                rst_n,
    input  wire [NUM_CLASSES*SCORE_WIDTH-1:0]  scores_flat,
    input  wire                                scores_valid,
    output reg  [(NUM_CLASSES > 1 ? $clog2(NUM_CLASSES) : 1)-1:0] digit_out,
    output reg                                                      result_valid
);
    localparam integer CLASS_IDX_W = (NUM_CLASSES > 1) ? $clog2(NUM_CLASSES) : 1;

    initial begin
        if (NUM_CLASSES < 2) begin
            $fatal(1, "output_classifier parameter error: NUM_CLASSES must be >= 2, got %0d", NUM_CLASSES);
        end
        if (SCORE_WIDTH < 1) begin
            $fatal(1, "output_classifier parameter error: SCORE_WIDTH must be >= 1, got %0d", SCORE_WIDTH);
        end
    end

    integer i;
    reg [SCORE_WIDTH-1:0] best_score;
    reg [CLASS_IDX_W-1:0] best_index;
    reg [CLASS_IDX_W-1:0] best_index_d;
    reg                   valid_d;

    always @(*) begin
        best_score = scores_flat[SCORE_WIDTH-1:0];
        best_index = {CLASS_IDX_W{1'b0}};
        for (i = 1; i < NUM_CLASSES; i = i + 1) begin
            if (scores_flat[i*SCORE_WIDTH +: SCORE_WIDTH] > best_score) begin
                best_score = scores_flat[i*SCORE_WIDTH +: SCORE_WIDTH];
                best_index = i[CLASS_IDX_W-1:0];
            end
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            digit_out    <= {CLASS_IDX_W{1'b0}};
            result_valid <= 1'b0;
            best_index_d <= {CLASS_IDX_W{1'b0}};
            valid_d      <= 1'b0;
        end else begin
            result_valid <= valid_d;
            if (valid_d) begin
                digit_out <= best_index_d;
            end

            valid_d <= scores_valid;
            if (scores_valid) begin
                best_index_d <= best_index;
            end
        end
    end
endmodule
