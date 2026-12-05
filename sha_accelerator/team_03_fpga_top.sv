// Alex Weyer
// 9/6/2026

// FPGA top module for Team 03

// ==============================================
// uncomment these defines based on what you need
// ask your PM about preprocessor directives
// `define WB_SRAM
// `define LA_PORTS
// `define WB_MASTER_PORTS
// ==============================================

`ifdef WB_SRAM
    `ifndef WB_MASTER_PORTS
        `define WB_MASTER_PORTS
    `endif
`endif

`default_nettype none

module top (
    // I/O ports
    input  logic hwclk, reset,
    input  logic [20:0] pb,
    output logic [7:0] left, right,
           ss7, ss6, ss5, ss4, ss3, ss2, ss1, ss0,
    output logic red, green, blue,

    // UART ports
    output logic [7:0] txdata,
    input  logic [7:0] rxdata,
    output logic txclk, rxclk,
    input  logic txready, rxready
);

    // GPIOs
    // Don't forget to wire these up to the FPGA I/Os above
    logic [33:0] gpio_in, gpio_out, gpio_oeb;

`ifdef LA_PORTS
    // Logic Analyzer signals
    logic [31:0] la_data_in;
    logic [31:0] la_data_out;
    logic [31:0] la_data_oenb;
`endif
`ifdef WB_MASTER_PORTS
    // Wishbone Master signals
    logic [31:0] wb_adr;
    logic [31:0] wb_dat_m2s; // Master out / Slave in
    logic [31:0] wb_dat_s2m; // Slave out / Master in
    logic [3:0] wb_sel;
    logic wb_we;
    logic wb_stb;
    logic wb_cyc;
    logic wb_ack;
`endif

    // ============================
    // EXTRA INTERNAL SIGNALS BELOW
    // ============================




    // ============================
    // EXTRA INTERNAL SIGNALS ABOVE
    // ============================
  
    // Team 03 Design Instance
    team_03 team_03_inst (
`ifdef LA_PORTS
        //LA ports
        .la_data_in(la_data_in),
        .la_data_out(la_data_out),
        .la_oenb(la_data_oenb),
`endif
`ifdef WB_MASTER_PORTS
        // WB Master Ports (i.e., CPU teams)
        // You could also instantiate RAM below if using SRAM
        .ADR_O(wb_adr),
        .DAT_O(wb_dat_m2s),
        .SEL_O(wb_sel),
        .WE_O(wb_we),
        .STB_O(wb_stb),
        .CYC_O(wb_cyc),
        .ACK_I(wb_ack),
        .DAT_I(wb_dat_s2m),
`endif
        .clk(hwclk),
        .nrst(~reset),
        .en(1'b1),

        .gpio_in(gpio_in),
        .gpio_out(gpio_out),
        .gpio_oeb(gpio_oeb)

        // =========================================
        // Add other WB register ports below if used
        // =========================================



    );
    // ==========================
    // ADD EXTRA FPGA LOGIC BELOW
    // ==========================





    // ==========================
    // ADD EXTRA FPGA LOGIC ABOVE
    // ==========================

`ifdef WB_SRAM
    // logic sram_sel, sram_ack;
    // logic [31:0] sram_dat_s2m;
    // // Match top 20 bits for 0x3300_0xxx range
    // assign sram_sel = (wb_adr[31:12] == 20'h33000);
    // // Gate STB to SRAM only when address matches
    // logic sram_stb;
    // assign sram_stb = wb_stb && sram_sel;
    // // Fallback response for unmapped/out-of-bounds addresses
    // logic unmapped_access, unmapped_ack;
    // assign unmapped_access = wb_cyc && wb_stb && !sram_sel;
    // // Single-cycle ACK generation for out-of-bounds accesses
    // always_ff @(posedge sclk, posedge reset) begin
    //     if (reset) begin
    //         unmapped_ack <= 1'b0;
    //     end else begin
    //         // Pulse ACK for 1 cycle on unmapped access, then drop it to prevent repeat ACKs
    //         unmapped_ack <= unmapped_access && !unmapped_ack;
    //     end
    // end
    // // Route ACK and DAT back to master
    // assign wb_ack     = sram_sel ? sram_ack : unmapped_ack;
    // assign wb_dat_s2m = sram_sel ? sram_dat_s2m : 32'hDEAD_BEEF; // Read back DEADBEEF on illegal read
    // // SRAM instantiation
    // CF_SRAM_1024x32_wb_wrapper sram (
    //     .wb_clk_i(sclk),
    //     .wb_rst_i(reset),
    //     // Wishbone Slave Interface
    //     .wbs_stb_i(sram_stb),
    //     .wbs_cyc_i(wb_cyc),
    //     .wbs_we_i(wb_we),
    //     .wbs_sel_i(wb_sel),
    //     .wbs_dat_i(wb_dat_m2s),
    //     .wbs_adr_i(wb_adr),
    //     .wbs_ack_o(sram_ack),
    //     .wbs_dat_o(sram_dat_s2m)
    // );

    logic sram_sel, sram_ack;
    logic [31:0] sram_dat_s2m;
    // Match top 18 bits for 0x3300_Xxxx range
    assign sram_sel = (wb_adr[31:14] == (32'h3300_0000 >> 14));
    // Gate STB to SRAM only when address matches
    logic sram_stb;
    assign sram_stb = wb_stb && sram_sel;
    // Fallback response for unmapped/out-of-bounds addresses
    logic unmapped_access, unmapped_ack;
    assign unmapped_access = wb_cyc && wb_stb && !sram_sel;
    // Single-cycle ACK generation for out-of-bounds accesses
    always_ff @(posedge sclk, posedge reset) begin
        if (reset) begin
            unmapped_ack <= 1'b0;
        end else begin
            // Pulse ACK for 1 cycle on unmapped access, then drop it to prevent repeat ACKs
            unmapped_ack <= unmapped_access && !unmapped_ack;
        end
    end
    // Route ACK and DAT back to master
    assign wb_ack     = sram_sel ? sram_ack : unmapped_ack;
    assign wb_dat_s2m = sram_sel ? sram_dat_s2m : 32'hDEAD_BEEF; // Read back DEADBEEF on illegal read
    // SRAM instantiation
    CF_SRAM_4096x32 sram (
        .wb_clk_i(sclk),
        .wb_rst_i(reset),
        // Wishbone Slave Interface
        .wbs_stb_i(sram_stb),
        .wbs_cyc_i(wb_cyc),
        .wbs_we_i(wb_we),
        .wbs_sel_i(wb_sel),
        .wbs_dat_i(wb_dat_m2s),
        .wbs_adr_i(wb_adr),
        .wbs_ack_o(sram_ack),
        .wbs_dat_o(sram_dat_s2m)
    );
`endif

endmodule
