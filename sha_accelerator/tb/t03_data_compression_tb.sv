`timescale 1ns/1ps

module t03_data_compression_tb;
//1. signals. testbench drives input
    logic clk = 1'b0;
    logic n_rst;
    logic [255:0] hash_init;
    logic [31:0] k, w;
    logic LOAD_INIT, ROUND_EN;
    logic [31:0] a, b, c, d, e, f, g, h;
    
    localparam logic [255:0] IV = {
        32'h6a09e667, 32'hbb67ae85, 32'h3c6ef372, 32'ha54ff53a,
        32'h510e527f, 32'h9b05688c, 32'h1f83d9ab, 32'h5be0cd19
    };
        
    // expected registers after round 0 of words a-h (NIST sha256 reference)
    
    localparam logic [255:0] AFTER_ROUND_0 = {
        32'h5d6aebcd, 32'h6a09e667, 32'hbb67ae85, 32'h3c6ef372,
        32'hfa2a4622, 32'h510e527f, 32'h9b05688c, 32'h1f83d9ab
    };
    
//2. instantiate 

t03_data_compression dut (
    .clk        (clk),
    .n_rst      (n_rst),
    .hash_init  (hash_init),
    .k          (k),
    .w          (w),
    .LOAD_INIT  (LOAD_INIT),
    .ROUND_EN   (ROUND_EN),
    .a          (a),
    .b          (b),
    .c          (c),
    .d          (d),
    .e          (e),
    .f          (f),
    .g          (g),
    .h          (h)
);

//3. clock @ 20ns low + 20ns high = 40ns period = ~25MHz                      
always #20 clk = ~clk;

//4. compare output with expected 

task automatic check_state(input logic [255:0] expected,
                           input string test_name);
    begin
        if ({a,b,c,d,e,f,g,h} !== expected) begin
            $display("FAIL: %s", test_name);
            $display("==> expected a-h: %064h", expected);
            $display("==> actual a-h:   %064h", {a,b,c,d,e,f,g,h});
            $fatal(1, "Test Failed");
        end
        $display("PASS: %s", test_name);
    end
endtask

//5, test sequence, drive on falling edges and check next falling edge
//   one rising edge, and its register update occurs between

initial begin
    $dumpfile("t03_data_compression.vcd");
    $dumpvars(0, t03_data_compression_tb);

    n_rst = 1'b0;
    hash_init = IV;
    k = '0;
    w = '0;
    LOAD_INIT = 1'b0;
    ROUND_EN = 1'b0;
    #1;
    check_state('0, "initial reset clears a-h");

    @(negedge clk);
    n_rst = 1'b1;
    LOAD_INIT = 1'b1;
    @(negedge clk);
    LOAD_INIT = 1'b0;
    check_state(IV, "LOAD_INIT loads hash_init");

    // change inputs while both controls are low; registers should hold
    hash_init = '0;
    k = 32'hffffffff;
    w = 32'hffffffff;
    @(negedge clk);
    check_state(IV, "disabled registers hold despite changed inputs");

    // First SHA-256 round (numbered 0): W0 contains abc and padding.
    k = 32'h428a2f98;
    w = 32'h61626380;
    ROUND_EN = 1'b1;
    @(negedge clk);
    ROUND_EN = 1'b0;
    check_state(AFTER_ROUND_0, "abc round 0 updates all eight registers");
        
    // Pause after useful work, with different k and w values.
    k = '0;
    w = '0;
    @(negedge clk);
    check_state(AFTER_ROUND_0, "pause preserves the working state");
    // The next round must use the state produced by round 0
//    k = 32'h71374491;
//    w = 32'h00000000;
//    ROUND_EN = 1'b1;
//    @(negedge clk);
//    ROUND_EN = 1'b0;
//    check_state(AFTER_ROUND_1, "abc round 1 uses the updated state");
    
    // A different initial value also checks that hash_init is ok    
    // When both controls are high, LOAD_INIT should win
    hash_init = ~IV;
    LOAD_INIT = 1'b1;
    ROUND_EN = 1'b1;
    @(negedge clk);
    LOAD_INIT = 1'b0;
    ROUND_EN = 1'b0;
    check_state(~IV, "LOAD_INIT takes priority over ROUND_EN");

    // reset a nonzero state betwee clock edges. Check before rising
    // testing asynchronous reset
    #5;
    n_rst = 1'b0;
    #1;
    check_state('0, "asynchronous reset clears a nonzero state");
    $display("ALL 7 CHECKS PASSED.");
    $finish;
end

//6. timeout

initial begin
    #5000;
    $fatal(1, "TIMEOUT: starter test did not finish within 5 us");
end

endmodule