// SHA-board end of the byte-wide link defined by sha_link_master.
// The Pico demo uses two transfers per byte, most-significant nibble first.
// SCLK and CS cross into the local SHA clock domain as control signals.
// The sender holds the corresponding data bus stable across each handshake.
module sha_link_target #(
    parameter bit NIBBLE_LINK = 1'b0
) (
    input  logic       clk,
    input  logic       n_rst,
    input  logic       link_cs_n,
    input  logic       link_sclk,
    input  logic [7:0] link_to_sha,
    output logic [7:0] link_from_sha,
    output logic       link_done
);
    typedef enum logic [1:0] {WAIT_REQUEST, ASSERT_ACK, WAIT_RELEASE} state_t;
    typedef enum logic [1:0] {LENGTH_HIGH, LENGTH_LOW, MESSAGE, DIGEST} phase_t;
    state_t state;
    phase_t phase;

    (* async_reg = "true" *) logic cs_meta, cs_sync, sclk_meta, sclk_sync;
    logic transaction_n_rst, byte_pending;
    logic [15:0] bytes_left;
    logic input_valid, input_ready, output_valid, output_ready;
    logic [7:0] input_byte, digest_byte;
    logic [3:0] input_high, digest_low;
    logic have_high_nibble, have_low_nibble;

    // Releasing CS also aborts a partial request locally.
    assign transaction_n_rst = n_rst && !cs_sync;
    assign byte_pending = transaction_n_rst && sclk_sync && state == WAIT_REQUEST;
    assign input_valid = byte_pending && phase != DIGEST && (!NIBBLE_LINK || have_high_nibble);
    assign input_byte = NIBBLE_LINK ? {input_high, link_to_sha[3:0]} : link_to_sha;
    assign output_ready = byte_pending && phase == DIGEST && (!NIBBLE_LINK || !have_low_nibble);

    sha_byte_endpoint endpoint (
        .clk(clk),
        .n_rst(transaction_n_rst),
        .input_byte(input_byte),
        .input_valid(input_valid),
        .input_ready(input_ready),
        .output_byte(digest_byte),
        .output_valid(output_valid),
        .output_ready(output_ready)
    );

    always_ff @(posedge clk or negedge n_rst) begin
        if (!n_rst) begin
            cs_meta <= 1'b1;
            cs_sync <= 1'b1;
            sclk_meta <= 1'b0;
            sclk_sync <= 1'b0;
        end else begin
            cs_meta <= link_cs_n;
            cs_sync <= cs_meta;
            sclk_meta <= link_sclk;
            sclk_sync <= sclk_meta;
        end
    end

    always_ff @(posedge clk or negedge transaction_n_rst) begin
        if (!transaction_n_rst) begin
            state <= WAIT_REQUEST;
            phase <= LENGTH_HIGH;
            bytes_left <= '0;
            input_high <= '0;
            digest_low <= '0;
            have_high_nibble <= 1'b0;
            have_low_nibble <= 1'b0;
            link_from_sha <= '0;
            link_done <= 1'b0;
        end else begin
            case (state)
                WAIT_REQUEST: begin
                    if (NIBBLE_LINK && byte_pending && phase != DIGEST && !have_high_nibble) begin
                        // Hold the first nibble locally until the endpoint accepts the byte.
                        input_high <= link_to_sha[3:0];
                        have_high_nibble <= 1'b1;
                        state <= ASSERT_ACK;
                    end else if (input_valid && input_ready) begin
                        have_high_nibble <= 1'b0;
                        case (phase)
                            LENGTH_HIGH: begin
                                bytes_left[15:8] <= input_byte;
                                phase <= LENGTH_LOW;
                            end
                            LENGTH_LOW: begin
                                bytes_left[7:0] <= input_byte;
                                if ({bytes_left[15:8], input_byte} == 16'd0)
                                    phase <= DIGEST;
                                else
                                    phase <= MESSAGE;
                            end
                            MESSAGE: begin
                                bytes_left <= bytes_left - 1'b1;
                                if (bytes_left == 1)
                                    phase <= DIGEST;
                            end
                            default: ;
                        endcase
                        state <= ASSERT_ACK;
                    end else if (NIBBLE_LINK && byte_pending && phase == DIGEST && have_low_nibble) begin
                        link_from_sha <= {4'b0, digest_low};
                        have_low_nibble <= 1'b0;
                        state <= ASSERT_ACK;
                    end else if (output_ready && output_valid) begin
                        if (NIBBLE_LINK) begin
                            link_from_sha <= {4'b0, digest_byte[7:4]};
                            digest_low <= digest_byte[3:0];
                            have_low_nibble <= 1'b1;
                        end else begin
                            link_from_sha <= digest_byte;
                        end
                        state <= ASSERT_ACK;
                    end
                end
                ASSERT_ACK: begin
                    // Give the registered digest byte a head start across the board.
                    link_done <= 1'b1;
                    state <= WAIT_RELEASE;
                end
                WAIT_RELEASE: if (!sclk_sync) begin
                    link_done <= 1'b0;
                    state <= WAIT_REQUEST;
                end
                default: state <= WAIT_REQUEST;
            endcase
        end
    end
endmodule
