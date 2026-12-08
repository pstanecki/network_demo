module sha_pico_hx8k (
    input  logic       hwclk,
    input  logic       cs_n,
    input  logic       req,
    input  logic [3:0] data_in,
    output logic [3:0] data_out,
    output logic       ack
);
    // The FPGA resets at startup. Releasing CS resets each SHA transaction.
    logic [1:0] startup = '0;
    logic [7:0] link_data;

    assign data_out = link_data[3:0];

    always_ff @(posedge hwclk)
        startup <= {startup[0], 1'b1};

    // The breakout inverts its pb inputs. Its left and right outputs are direct.
    sha_link_target #(.NIBBLE_LINK(1'b1)) target (
        .clk(hwclk),
        .n_rst(startup[1]),
        .link_cs_n(~cs_n),
        .link_sclk(~req),
        .link_to_sha({4'b0, ~data_in}),
        .link_from_sha(link_data),
        .link_done(ack)
    );
endmodule
