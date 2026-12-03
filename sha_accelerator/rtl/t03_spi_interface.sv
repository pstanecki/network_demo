module t03_spi_interface (
    input logic clk, n_rst,
    input logic [7:0] input_byte,
    input logic input_valid,
    output logic input_ready,
    output logic [7:0] output_byte,
    output logic output_valid,
    input logic output_ready,
    output logic [15:0] message_length,
    output logic start_valid,
    input logic start_ready,
    output logic [31:0] data_out,
    output logic data_valid,
    input logic data_ready,
    input logic [255:0] digest,
    input logic digest_valid,
    output logic digest_ready
);
    typedef enum logic [2:0] {LENGTH_HIGH, LENGTH_LOW, START, RECEIVE,
                             LAST_WORD, WAIT_DIGEST, READ_DIGEST} state_t;
    state_t state;
    logic [15:0] bytes_left;
    logic [1:0] byte_index;
    logic [31:0] word_shift;
    logic fifo_empty;
    wire input_transfer = input_valid && input_ready;
    wire output_transfer = output_valid && output_ready;

    assign input_ready = (state == LENGTH_HIGH || state == LENGTH_LOW ||
                         (state == RECEIVE && (!data_valid || data_ready)));
    assign start_valid = state == START;
    assign digest_ready = state == WAIT_DIGEST;
    assign output_valid = (state == READ_DIGEST) && !fifo_empty;

    t03_output_fifo digest_fifo (
        .clk(clk), .n_rst(n_rst), .clear(1'b0),
        .load(digest_valid && digest_ready), .pop(output_transfer),
        .digest(digest), .empty(fifo_empty), .rdata(output_byte)
    );

    always_ff @(posedge clk or negedge n_rst) begin
        if (!n_rst) begin
            state <= LENGTH_HIGH;
            message_length <= 0;
            bytes_left <= 0;
            byte_index <= 0;
            word_shift <= 0;
            data_out <= 0;
            data_valid <= 0;
        end else begin
            if (data_valid && data_ready) data_valid <= 0;
            case (state)
                LENGTH_HIGH: if (input_transfer) begin
                    message_length[15:8] <= input_byte;
                    state <= LENGTH_LOW;
                end
                LENGTH_LOW: if (input_transfer) begin
                    message_length[7:0] <= input_byte;
                    bytes_left <= {message_length[15:8], input_byte};
                    state <= START;
                end
                START: if (start_ready) begin
                    if (bytes_left == 0) state <= WAIT_DIGEST;
                    else state <= RECEIVE;
                end
                RECEIVE: if (input_transfer) begin
                    word_shift <= {word_shift[23:0], input_byte};
                    bytes_left <= bytes_left - 1'b1;
                    byte_index <= byte_index + 1'b1;
                    if (byte_index == 3 || bytes_left == 1) begin
                        data_out <= {word_shift[23:0], input_byte} <<
                                    (8 * (3 - byte_index));
                        data_valid <= 1;
                        word_shift <= 0;
                        byte_index <= 0;
                    end
                    if (bytes_left == 1) state <= LAST_WORD;
                end
                LAST_WORD: if (data_valid && data_ready) state <= WAIT_DIGEST;
                WAIT_DIGEST: if (digest_valid && digest_ready) state <= READ_DIGEST;
                READ_DIGEST: if (fifo_empty) state <= LENGTH_HIGH;
                default: state <= LENGTH_HIGH;
            endcase
        end
    end
endmodule
