// Logical top for the SmartNIC UDP application. The board top supplies the clocks and pins.
module smartnic_echo #(
    parameter bit MERKLE_ENABLED = 1'b0,
    parameter int MERKLE_DEPTH = 20,
    parameter logic [255:0] MERKLE_ROOT = '0
) (
    input  wire       sys_clock,
    input  wire       sys_reset,
    input  wire       rmii_ref_clk,
    inout  wire       rmii_crs_dv,
    inout  wire [1:0] rmii_rx_data,
    inout  wire [1:0] rmii_tx_data,
    inout  wire       rmii_tx_en,
    output wire       link_cs_n,
    output wire       link_sclk,
    output wire [7:0] link_to_sha,
    input  wire [7:0] link_from_sha,
    input  wire       link_done
);
    wire [7:0] rx_data, tx_data;
    wire [15:0] rx_length, rx_src_port, rx_dst_port;
    wire [15:0] tx_length, tx_src_port, tx_dst_port;
    wire [31:0] rx_ip, tx_ip;
    wire rx_valid, rx_ready, rx_last, rx_last_be, rx_error;
    wire tx_valid, tx_ready, tx_last, tx_last_be;

    liteeth_core ethernet (
        .sys_clock(sys_clock),
        .sys_reset(sys_reset),
        .rmii_clocks_ref_clk(rmii_ref_clk),
        .rmii_crs_dv(rmii_crs_dv),
        .rmii_rx_data(rmii_rx_data),
        .rmii_tx_data(rmii_tx_data),
        .rmii_tx_en(rmii_tx_en),
        .rmii_mdc(),
        .rmii_mdio(),
        .rmii_rst_n(),
        .app_source_data(rx_data),
        .app_source_valid(rx_valid),
        .app_source_ready(rx_ready),
        .app_source_last(rx_last),
        .app_source_last_be(rx_last_be),
        .app_source_error(rx_error),
        .app_source_length(rx_length),
        .app_source_ip_address(rx_ip),
        .app_source_src_port(rx_src_port),
        .app_source_dst_port(rx_dst_port),
        .app_sink_data(tx_data),
        .app_sink_valid(tx_valid),
        .app_sink_ready(tx_ready),
        .app_sink_last(tx_last),
        .app_sink_last_be(tx_last_be),
        .app_sink_length(tx_length),
        .app_sink_ip_address(tx_ip),
        .app_sink_src_port(tx_src_port),
        .app_sink_dst_port(tx_dst_port)
    );

    udp_sha_app #(
        .MERKLE_ENABLED(MERKLE_ENABLED),
        .MERKLE_DEPTH(MERKLE_DEPTH),
        .MERKLE_ROOT(MERKLE_ROOT)
    ) app (
        .clk(sys_clock),
        .reset(sys_reset),
        .rx_data(rx_data),
        .rx_valid(rx_valid),
        .rx_ready(rx_ready),
        .rx_last(rx_last),
        .rx_last_be(rx_last_be),
        .rx_error(rx_error),
        .rx_length(rx_length),
        .rx_ip(rx_ip),
        .rx_src_port(rx_src_port),
        .rx_dst_port(rx_dst_port),
        .tx_data(tx_data),
        .tx_valid(tx_valid),
        .tx_ready(tx_ready),
        .tx_last(tx_last),
        .tx_last_be(tx_last_be),
        .tx_length(tx_length),
        .tx_ip(tx_ip),
        .tx_src_port(tx_src_port),
        .tx_dst_port(tx_dst_port),
        .link_cs_n(link_cs_n),
        .link_sclk(link_sclk),
        .link_to_sha(link_to_sha),
        .link_from_sha(link_from_sha),
        .link_done(link_done)
    );
endmodule
