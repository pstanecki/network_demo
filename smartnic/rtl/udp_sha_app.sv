// NSHA v1 application. All multibyte fields use network byte order.
module udp_sha_app #(
    parameter int MAX_DATAGRAM_BYTES = 1472,
    parameter bit MERKLE_ENABLED = 1'b0,
    parameter int MERKLE_DEPTH = 20,
    parameter logic [255:0] MERKLE_ROOT = '0
) (
    input  logic        clk,
    input  logic        reset,
    input  logic [7:0]  rx_data,
    input  logic        rx_valid,
    output logic        rx_ready,
    input  logic        rx_last,
    input  logic        rx_last_be,
    input  logic        rx_error,
    input  logic [15:0] rx_length,
    input  logic [31:0] rx_ip,
    input  logic [15:0] rx_src_port,
    input  logic [15:0] rx_dst_port,
    output logic [7:0]  tx_data,
    output logic        tx_valid,
    input  logic        tx_ready,
    output logic        tx_last,
    output logic        tx_last_be,
    output logic [15:0] tx_length,
    output logic [31:0] tx_ip,
    output logic [15:0] tx_src_port,
    output logic [15:0] tx_dst_port,
    output logic        link_cs_n,
    output logic        link_sclk,
    output logic [7:0]  link_to_sha,
    input  logic [7:0]  link_from_sha,
    input  logic        link_done
);
    localparam logic [7:0] PING = 8'h01, SHA256 = 8'h02, MERKLE = 8'h04;
    localparam logic [7:0] PASS = 0, MISMATCH = 1, BAD_REQUEST = 2, SHA_TIMEOUT = 3;
    localparam int HEADER_BYTES = 10;
    localparam int LEAF_START = HEADER_BYTES + 4;
    localparam int BLOCK_BYTES = 256;
    localparam int PROOF_BYTES = LEAF_START + BLOCK_BYTES + 32 * MERKLE_DEPTH;
    localparam int DIGEST_START = HEADER_BYTES + 6;
    localparam int REPLY_BYTES = DIGEST_START + 32;
    localparam int ADDR_WIDTH = $clog2(MAX_DATAGRAM_BYTES);
    localparam bit MERKLE_SUPPORTED = MERKLE_ENABLED && MERKLE_DEPTH >= 0 &&
                                     MERKLE_DEPTH <= 20 && PROOF_BYTES <= MAX_DATAGRAM_BYTES;

    typedef enum logic [3:0] {
        RECEIVE, DRAIN, VALIDATE, START_HASH, FETCH_BYTE, SEND_BYTE,
        WAIT_DIGEST, CHECK_ROOT, PREFETCH_REPLY, REPLY
    } state_t;
    state_t state;
    logic [7:0] packet [0:MAX_DATAGRAM_BYTES-1];
    logic [ADDR_WIDTH-1:0] index, read_addr, body_addr, hash_index;
    logic [7:0] ram_byte, opcode, status, hash_count;
    logic [15:0] request_length, hash_length;
    logic [31:0] block_index, processing_cycles;
    logic [4:0] tree_level;
    logic hashing_parent;
    logic [255:0] digest_shift;
    logic rx_transfer, tx_transfer, expected_last, bad_byte;
    logic command_ready, message_ready, result_valid, result_ready, result_error;
    logic [7:0] hash_byte;
    logic [255:0] result_digest;
    logic prefix_byte, digest_byte;

    assign rx_ready = !reset && (state == RECEIVE || state == DRAIN);
    assign rx_transfer = rx_valid && rx_ready;
    assign expected_last = (16'(index) + 16'd1 ==
                           (index == 0 ? rx_length : request_length));

    always_comb begin
        bad_byte = rx_error || rx_last != expected_last || (rx_last && !rx_last_be);
        case (index)
            0: bad_byte |= rx_data != "N" || rx_length < HEADER_BYTES ||
                           rx_length > MAX_DATAGRAM_BYTES;
            1: bad_byte |= rx_data != "S";
            2: bad_byte |= rx_data != "H";
            3: bad_byte |= rx_data != "A";
            4: bad_byte |= rx_data != 8'h01;
            5: bad_byte |= rx_data != PING && rx_data != SHA256 && rx_data != MERKLE;
            default: ;
        endcase
    end

    assign hash_length = opcode == MERKLE
                         ? (hashing_parent ? 16'd65 : 16'd257)
                         : request_length - 16'(HEADER_BYTES);
    assign prefix_byte = opcode == MERKLE && hash_index == 0;
    assign digest_byte = hashing_parent && !prefix_byte &&
                         ((hash_index <= 32) != block_index[0]);
    assign hash_byte = prefix_byte ? {7'b0, hashing_parent}
                     : digest_byte ? digest_shift[255:248] : ram_byte;
    // A timeout can arrive before the master accepts all message bytes.
    assign result_ready = !reset && (state == WAIT_DIGEST ||
                          (result_error && (state == FETCH_BYTE || state == SEND_BYTE)));

    sha_link_master link_master (
        .clk(clk), .n_rst(!reset),
        .command_length(hash_length), .command_valid(state == START_HASH && !reset),
        .command_ready(command_ready),
        .message_data(hash_byte), .message_valid(state == SEND_BYTE && !reset),
        .message_ready(message_ready),
        .result_digest(result_digest), .result_error(result_error),
        .result_valid(result_valid), .result_ready(result_ready),
        .link_cs_n(link_cs_n), .link_sclk(link_sclk),
        .link_to_sha(link_to_sha), .link_from_sha(link_from_sha), .link_done(link_done)
    );

    assign tx_valid = !reset && state == REPLY;
    assign tx_last = tx_valid && (16'(index) + 16'd1 == tx_length);
    assign tx_last_be = tx_last;
    assign tx_transfer = tx_valid && tx_ready;

    always_comb begin
        tx_data = ram_byte;
        if (index == 5)
            tx_data = opcode | 8'h80;
        else if (opcode != PING && index >= HEADER_BYTES) begin
            case (index)
                10: tx_data = status;
                11: tx_data = hash_count;
                12: tx_data = processing_cycles[31:24];
                13: tx_data = processing_cycles[23:16];
                14: tx_data = processing_cycles[15:8];
                15: tx_data = processing_cycles[7:0];
                default: tx_data = digest_shift[255:248];
            endcase
        end
    end

    assign read_addr = (state == FETCH_BYTE) ? body_addr
                     : (state == PREFETCH_REPLY) ? '0 : index + 1'b1;
    always_ff @(posedge clk) begin
        if (rx_transfer && state == RECEIVE && !bad_byte)
            packet[index] <= rx_data;
        if (state == FETCH_BYTE || state == PREFETCH_REPLY || (tx_transfer && !tx_last))
            ram_byte <= packet[read_addr];
    end

    always_ff @(posedge clk) begin
        if (reset) begin
            state <= RECEIVE;
            index <= '0;
            request_length <= '0;
            opcode <= '0;
            tx_length <= '0;
            tx_ip <= '0;
            tx_src_port <= '0;
            tx_dst_port <= '0;
            processing_cycles <= '0;
            block_index <= '0;
            body_addr <= '0;
            hash_index <= '0;
            tree_level <= '0;
            hashing_parent <= 1'b0;
            digest_shift <= '0;
            hash_count <= '0;
            status <= PASS;
        end else begin
            if (state == VALIDATE || state == START_HASH || state == FETCH_BYTE ||
                state == SEND_BYTE || state == WAIT_DIGEST || state == CHECK_ROOT)
                processing_cycles <= processing_cycles + 1'b1;

            if (result_valid && result_ready && result_error) begin
                digest_shift <= '0;
                status <= SHA_TIMEOUT;
                state <= PREFETCH_REPLY;
            end else case (state)
                RECEIVE: if (rx_transfer) begin
                    if (bad_byte) begin
                        index <= '0;
                        if (!rx_last)
                            state <= DRAIN;
                    end else begin
                        if (index == 0) begin
                            request_length <= rx_length;
                            tx_ip <= rx_ip;
                            tx_src_port <= rx_dst_port;
                            tx_dst_port <= rx_src_port;
                            block_index <= '0;
                        end
                        if (index == 5)
                            opcode <= rx_data;
                        if (index >= HEADER_BYTES && index < LEAF_START)
                            block_index <= {block_index[23:0], rx_data};
                        if (rx_last) begin
                            index <= '0;
                            processing_cycles <= '0;
                            state <= VALIDATE;
                        end else begin
                            index <= index + 1'b1;
                        end
                    end
                end
                DRAIN: if (rx_transfer && rx_last)
                    state <= RECEIVE;

                VALIDATE: begin
                    tx_length <= opcode == PING ? request_length : 16'(REPLY_BYTES);
                    status <= PASS;
                    hash_count <= '0;
                    digest_shift <= '0;
                    tree_level <= '0;
                    hashing_parent <= 1'b0;
                    body_addr <= opcode == MERKLE ? ADDR_WIDTH'(LEAF_START)
                                                  : ADDR_WIDTH'(HEADER_BYTES);
                    if (opcode == PING) begin
                        state <= PREFETCH_REPLY;
                    end else if (opcode == MERKLE &&
                                 (!MERKLE_SUPPORTED || request_length != PROOF_BYTES ||
                                  (block_index >> MERKLE_DEPTH) != 0)) begin
                        status <= BAD_REQUEST;
                        state <= PREFETCH_REPLY;
                    end else begin
                        state <= START_HASH;
                    end
                end
                START_HASH: if (command_ready) begin
                    hash_index <= '0;
                    if (hash_length == 0)
                        state <= WAIT_DIGEST;
                    else
                        state <= FETCH_BYTE;
                end
                FETCH_BYTE: state <= SEND_BYTE;
                SEND_BYTE: if (message_ready) begin
                    if (digest_byte)
                        digest_shift <= {digest_shift[247:0], 8'b0};
                    else if (!prefix_byte)
                        body_addr <= body_addr + 1'b1;

                    hash_index <= hash_index + 1'b1;
                    if (16'(hash_index) + 16'd1 == hash_length)
                        state <= WAIT_DIGEST;
                    else
                        state <= FETCH_BYTE;
                end
                WAIT_DIGEST: if (result_valid) begin
                    digest_shift <= result_digest;
                    hash_count <= hash_count + 1'b1;
                    if (opcode == SHA256) begin
                        state <= PREFETCH_REPLY;
                    end else if (tree_level == MERKLE_DEPTH) begin
                        state <= CHECK_ROOT;
                    end else begin
                        tree_level <= tree_level + 1'b1;
                        if (hashing_parent)
                            block_index <= block_index >> 1;
                        hashing_parent <= 1'b1;
                        state <= START_HASH;
                    end
                end
                CHECK_ROOT: begin
                    status <= digest_shift == MERKLE_ROOT ? PASS : MISMATCH;
                    state <= PREFETCH_REPLY;
                end
                PREFETCH_REPLY: state <= REPLY;
                REPLY: if (tx_transfer) begin
                    if (tx_last) begin
                        index <= '0;
                        state <= RECEIVE;
                    end else begin
                        index <= index + 1'b1;
                        if (opcode != PING && index >= DIGEST_START)
                            digest_shift <= {digest_shift[247:0], 8'b0};
                    end
                end
                default: state <= RECEIVE;
            endcase
        end
    end
endmodule
