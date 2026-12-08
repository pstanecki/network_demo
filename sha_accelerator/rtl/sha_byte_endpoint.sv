// SHA-256 endpoint for the FPGA link. Each request is a big-endian
// 16-bit byte count and that many message bytes. The reply is 32 digest
// bytes, most significant first. Transfers occur when valid and ready are high.
module sha_byte_endpoint (
    input  logic       clk,
    input  logic       n_rst,
    input  logic [7:0] input_byte,
    input  logic       input_valid,
    output logic       input_ready,
    output logic [7:0] output_byte,
    output logic       output_valid,
    input  logic       output_ready
);
    logic [15:0] message_length;
    logic start_valid, start_ready;
    logic [31:0] data_word;
    logic data_valid, data_ready;
    logic [255:0] digest;
    logic digest_valid, digest_ready;

    t03_spi_interface byte_interface (
        .clk(clk),
        .n_rst(n_rst),
        .input_byte(input_byte),
        .input_valid(input_valid),
        .input_ready(input_ready),
        .output_byte(output_byte),
        .output_valid(output_valid),
        .output_ready(output_ready),
        .message_length(message_length),
        .start_valid(start_valid),
        .start_ready(start_ready),
        .data_out(data_word),
        .data_valid(data_valid),
        .data_ready(data_ready),
        .digest(digest),
        .digest_valid(digest_valid),
        .digest_ready(digest_ready)
    );

    t03_hash_core hash_core (
        .clk(clk),
        .n_rst(n_rst),
        .START_MESSAGE(start_valid),
        .message_length(message_length),
        .data_in(data_word),
        .DATA_VALID(data_valid),
        .DIGEST_READY(digest_ready),
        .MESSAGE_READY(start_ready),
        .DATA_READY(data_ready),
        .digest(digest),
        .DIGEST_VALID(digest_valid)
    );
endmodule
