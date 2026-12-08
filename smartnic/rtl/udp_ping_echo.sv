module udp_ping_echo #(
    parameter int MAX_DATAGRAM_BYTES = 1472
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
    output logic [15:0] tx_dst_port
);
    localparam int INDEX_WIDTH = $clog2(MAX_DATAGRAM_BYTES);
    localparam logic [15:0] HEADER_BYTES = 16'd10;
    localparam logic [15:0] MAX_LENGTH = 16'(MAX_DATAGRAM_BYTES);

    typedef enum logic [1:0] {RECEIVE, DRAIN, PREFETCH, REPLY} state_t;
    state_t state;

    // One complete datagram at a time. The synchronous read allows block RAM.
    logic [7:0] packet [0:MAX_DATAGRAM_BYTES-1];
    logic [INDEX_WIDTH-1:0] index;
    logic [INDEX_WIDTH-1:0] read_index;
    logic [7:0] read_data;
    logic [15:0] expected_length;
    logic expected_last, bad_byte, rx_transfer, tx_transfer;

    assign rx_ready = !reset && (state == RECEIVE || state == DRAIN);
    assign rx_transfer = rx_valid && rx_ready;
    assign expected_length = (index == 0) ? rx_length : tx_length;
    assign expected_last = (16'(index) + 16'd1 == expected_length);

    always_comb begin
        bad_byte = rx_error || rx_last != expected_last || (rx_last && !rx_last_be);
        case (index)
            0: bad_byte |= rx_data != "N" || rx_length < HEADER_BYTES || rx_length > MAX_LENGTH;
            1: bad_byte |= rx_data != "S";
            2: bad_byte |= rx_data != "H";
            3: bad_byte |= rx_data != "A";
            4: bad_byte |= rx_data != 8'h01;
            5: bad_byte |= rx_data != 8'h01;
            default: ;
        endcase
    end

    assign tx_valid = !reset && state == REPLY;
    assign tx_last = tx_valid && (16'(index) + 16'd1 == tx_length);
    assign tx_last_be = tx_last;
    assign tx_transfer = tx_valid && tx_ready;
    assign tx_data = read_data;
    assign read_index = (state == PREFETCH) ? '0 : index + 1'b1;

    always_ff @(posedge clk) begin
        if (rx_transfer && state == RECEIVE && !bad_byte)
            packet[index] <= (index == 5) ? 8'h81 : rx_data;
        if (state == PREFETCH || (tx_transfer && !tx_last))
            read_data <= packet[read_index];
    end

    always_ff @(posedge clk) begin
        if (reset) begin
            state <= RECEIVE;
            index <= '0;
            tx_length <= '0;
            tx_ip <= '0;
            tx_src_port <= '0;
            tx_dst_port <= '0;
        end else begin
            case (state)
                RECEIVE: if (rx_transfer) begin
                    if (bad_byte) begin
                        index <= '0;
                        if (!rx_last)
                            state <= DRAIN;
                    end else begin
                        if (index == 0) begin
                            tx_length <= rx_length;
                            tx_ip <= rx_ip;
                            tx_src_port <= rx_dst_port;
                            tx_dst_port <= rx_src_port;
                        end
                        if (rx_last) begin
                            index <= '0;
                            state <= PREFETCH;
                        end else begin
                            index <= index + 1'b1;
                        end
                    end
                end
                DRAIN: if (rx_transfer && rx_last)
                    state <= RECEIVE;
                PREFETCH: state <= REPLY;
                REPLY: if (tx_transfer) begin
                    if (tx_last) begin
                        index <= '0;
                        state <= RECEIVE;
                    end else begin
                        index <= index + 1'b1;
                    end
                end
            endcase
        end
    end
endmodule
