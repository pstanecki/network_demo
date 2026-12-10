module smartnic_echo_hx8k #(
    parameter bit MERKLE_ENABLED = 1'b0,
    parameter int MERKLE_DEPTH = 20,
    parameter logic [255:0] MERKLE_ROOT = '0
) (
    input  wire       hwclk,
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
    wire sys_clock, pll_locked;
    (* async_reg = "true" *) logic [7:0] reset_pipe = '1;

    // icepll -i 12 -o 40 selects 12 MHz * 53 / 16 = 39.75 MHz.
    SB_PLL40_CORE #(
        .FEEDBACK_PATH("SIMPLE"),
        .DIVR(4'd0),
        .DIVF(7'd52),
        .DIVQ(3'd4),
        .FILTER_RANGE(3'd1)
    ) pll (
        .REFERENCECLK(hwclk),
        .PLLOUTGLOBAL(sys_clock),
        .RESETB(1'b1),
        .BYPASS(1'b0),
        .LOCK(pll_locked)
    );

    // Assert reset if the PLL unlocks and release it on the system clock.
    always_ff @(posedge sys_clock or negedge pll_locked) begin
        if (!pll_locked)
            reset_pipe <= '1;
        else
            reset_pipe <= {reset_pipe[6:0], 1'b0};
    end

    smartnic_echo #(
        .MERKLE_ENABLED(MERKLE_ENABLED),
        .MERKLE_DEPTH(MERKLE_DEPTH),
        .MERKLE_ROOT(MERKLE_ROOT)
    ) smartnic (
        .sys_clock(sys_clock),
        .sys_reset(reset_pipe[7]),
        .rmii_ref_clk(rmii_ref_clk),
        .rmii_crs_dv(rmii_crs_dv),
        .rmii_rx_data(rmii_rx_data),
        .rmii_tx_data(rmii_tx_data),
        .rmii_tx_en(rmii_tx_en),
        .link_cs_n(link_cs_n),
        .link_sclk(link_sclk),
        .link_to_sha(link_to_sha),
        .link_from_sha(link_from_sha),
        .link_done(link_done)
    );
endmodule
