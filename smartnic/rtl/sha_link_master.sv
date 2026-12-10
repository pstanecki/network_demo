// One request per active-low CS window. Send a big-endian 16-bit byte count,
// then the message bytes. Read back 32 digest bytes, most significant first.
//
// SCLK is a strobe for one byte. Starting with SCLK and DONE low, the master
// raises SCLK and holds it until DONE goes high. It then lowers SCLK and waits
// for DONE to go low. For a write, DONE means the SHA endpoint took the byte.
// For a read, the target drives the digest byte before raising DONE.
module sha_link_master #(
    parameter int LINK_TIMEOUT_CYCLES = 4096,
    // Allow at least three target clock cycles for CS to cross between requests.
    parameter int CS_IDLE_CYCLES = 8
) (
    input  logic         clk,
    input  logic         n_rst,

    input  logic [15:0]  command_length,
    input  logic         command_valid,
    output logic         command_ready,
    input  logic [7:0]   message_data,
    input  logic         message_valid,
    output logic         message_ready,
    output logic [255:0] result_digest,
    output logic         result_error,
    output logic         result_valid,
    input  logic         result_ready,

    output logic         link_cs_n,
    output logic         link_sclk,
    output logic [7:0]   link_to_sha,
    input  logic [7:0]   link_from_sha,
    input  logic         link_done
);
    localparam int TIMEOUT_WIDTH = LINK_TIMEOUT_CYCLES > 1 ? $clog2(LINK_TIMEOUT_CYCLES) : 1;
    localparam int IDLE_WIDTH = CS_IDLE_CYCLES > 1 ? $clog2(CS_IDLE_CYCLES) : 1;

    typedef enum logic [2:0] {
        INTERFRAME, IDLE, SELECT, WAIT_MESSAGE, STROBE, WAIT_ACK, WAIT_RELEASE, RESULT
    } state_t;
    typedef enum logic [1:0] {LENGTH_HIGH, LENGTH_LOW, MESSAGE, DIGEST} phase_t;
    state_t state;
    phase_t phase;

    (* async_reg = "true" *) logic done_meta, done_sync;
    logic [1:0] done_history;
    logic done_stable;
    logic [TIMEOUT_WIDTH-1:0] timeout_count;
    logic [IDLE_WIDTH-1:0] idle_count;
    logic [15:0] bytes_left;
    logic [4:0] digest_index;
    logic waiting_for_link;

    assign command_ready = n_rst && state == IDLE;
    assign message_ready = n_rst && state == WAIT_MESSAGE;
    assign result_valid = n_rst && state == RESULT;
    assign waiting_for_link = ((state == SELECT || state == WAIT_RELEASE) && done_stable)
                           || (state == WAIT_ACK && !done_stable);

    always_ff @(posedge clk or negedge n_rst) begin
        if (!n_rst) begin
            done_meta <= 1'b0;
            done_sync <= 1'b0;
            done_history <= '0;
            done_stable <= 1'b0;
        end else begin
            done_meta <= link_done;
            done_sync <= done_meta;
            // Ignore brief pulses on the external ACK line. A real ACK is
            // held by the target until the master changes the strobe.
            done_history <= {done_history[0], done_sync};
            if (&{done_history, done_sync})
                done_stable <= 1'b1;
            else if (!(|{done_history, done_sync}))
                done_stable <= 1'b0;
        end
    end

    always_ff @(posedge clk or negedge n_rst) begin
        if (!n_rst) begin
            state <= INTERFRAME;
            phase <= LENGTH_HIGH;
            timeout_count <= '0;
            idle_count <= '0;
            bytes_left <= '0;
            digest_index <= '0;
            result_digest <= '0;
            result_error <= 1'b0;
            link_cs_n <= 1'b1;
            link_sclk <= 1'b0;
            link_to_sha <= '0;
        end else begin
            timeout_count <= waiting_for_link ? timeout_count + 1'b1 : '0;
            if (waiting_for_link && timeout_count == TIMEOUT_WIDTH'(LINK_TIMEOUT_CYCLES-1)) begin
                link_cs_n <= 1'b1;
                link_sclk <= 1'b0;
                result_digest <= '0;
                result_error <= 1'b1;
                state <= RESULT;
            end else begin
                case (state)
                    // Keep CS inactive long enough for the target to see it and reset.
                    INTERFRAME: begin
                        if (idle_count == IDLE_WIDTH'(CS_IDLE_CYCLES-1)) begin
                            idle_count <= '0;
                            state <= IDLE;
                        end else begin
                            idle_count <= idle_count + 1'b1;
                        end
                    end
                    IDLE: if (command_valid) begin
                        bytes_left <= command_length;
                        link_to_sha <= command_length[15:8];
                        result_digest <= '0;
                        result_error <= 1'b0;
                        digest_index <= '0;
                        phase <= LENGTH_HIGH;
                        state <= SELECT;
                    end
                    SELECT: if (!done_stable) begin
                        link_cs_n <= 1'b0;
                        state <= STROBE;
                    end
                    WAIT_MESSAGE: if (message_valid) begin
                        link_to_sha <= message_data;
                        state <= STROBE;
                    end
                    STROBE: begin
                        // The data bus was set before this edge and is held through ACK.
                        link_sclk <= 1'b1;
                        state <= WAIT_ACK;
                    end
                    WAIT_ACK: if (done_stable) begin
                        if (phase == DIGEST)
                            result_digest <= {result_digest[247:0], link_from_sha};
                        link_sclk <= 1'b0;
                        state <= WAIT_RELEASE;
                    end
                    WAIT_RELEASE: if (!done_stable) begin
                        case (phase)
                            LENGTH_HIGH: begin
                                link_to_sha <= bytes_left[7:0];
                                phase <= LENGTH_LOW;
                                state <= STROBE;
                            end
                            LENGTH_LOW: begin
                                if (bytes_left == 0) begin
                                    phase <= DIGEST;
                                    state <= STROBE;
                                end else begin
                                    phase <= MESSAGE;
                                    state <= WAIT_MESSAGE;
                                end
                            end
                            MESSAGE: begin
                                bytes_left <= bytes_left - 1'b1;
                                if (bytes_left == 1) begin
                                    phase <= DIGEST;
                                    state <= STROBE;
                                end else begin
                                    state <= WAIT_MESSAGE;
                                end
                            end
                            DIGEST: begin
                                if (digest_index == 31) begin
                                    link_cs_n <= 1'b1;
                                    state <= RESULT;
                                end else begin
                                    digest_index <= digest_index + 1'b1;
                                    state <= STROBE;
                                end
                            end
                        endcase
                    end
                    RESULT: if (result_ready)
                        state <= INTERFRAME;
                endcase
            end
        end
    end
endmodule
