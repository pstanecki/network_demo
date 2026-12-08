// SHA-board end of the byte-wide link defined by sha_link_master.
// SCLK and CS cross into the local SHA clock domain as control signals.
// The sender holds the corresponding data bus stable across each handshake.
module sha_link_target (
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
    logic [7:0] digest_byte;

    // Releasing CS also aborts a partial request locally.
    assign transaction_n_rst = n_rst && !cs_sync;
    assign byte_pending = transaction_n_rst && sclk_sync && state == WAIT_REQUEST;
    assign input_valid = byte_pending && phase != DIGEST;
    assign output_ready = byte_pending && phase == DIGEST;

    sha_byte_endpoint endpoint (
        .clk(clk),
        .n_rst(transaction_n_rst),
        .input_byte(link_to_sha),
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
            link_from_sha <= '0;
            link_done <= 1'b0;
        end else begin
            case (state)
                WAIT_REQUEST: begin
                    if (input_valid && input_ready) begin
                        case (phase)
                            LENGTH_HIGH: begin
                                bytes_left[15:8] <= link_to_sha;
                                phase <= LENGTH_LOW;
                            end
                            LENGTH_LOW: begin
                                bytes_left[7:0] <= link_to_sha;
                                if ({bytes_left[15:8], link_to_sha} == 16'd0)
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
                    end else if (output_ready && output_valid) begin
                        link_from_sha <= digest_byte;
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
