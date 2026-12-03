`timescale 1ns/1ps

module t03_hash_computation_tb;
    
    logic clk = 1'b0;
    logic n_rst;
    logic [511:0] padded_block;
    logic INIT_HASH, LOAD_BLOCK, ROUND_EN, UPDATE_HASH;
    logic PASS_DONE;
    logic [255:0] digest;
    logic [255:0] saved_hash;
      
localparam logic [255:0] EXPECTED_IV = {
    32'h6a09e667, 32'hbb67ae85,
    32'h3c6ef372, 32'ha54ff53a,
    32'h510e527f, 32'h9b05688c,
    32'h1f83d9ab, 32'h5be0cd19
};
    
t03_hash_computation dut (
    .clk          (clk),
    .n_rst        (n_rst),
    .padded_block (padded_block),
    .INIT_HASH	  (INIT_HASH),
    .LOAD_BLOCK   (LOAD_BLOCK),
    .ROUND_EN     (ROUND_EN),
    .UPDATE_HASH  (UPDATE_HASH),
    .PASS_DONE    (PASS_DONE),
    .digest       (digest)
);

//toggle every 20ns, one full clock period is 40ns

always #20 clk = ~clk;

initial begin
    n_rst        = 1'b0;
    padded_block = '0;
    INIT_HASH	 = 1'b0;
    LOAD_BLOCK	 = 1'b0;
    ROUND_EN     = 1'b0;
    UPDATE_HASH  = 1'b0;
    
    repeat (2) @(negedge clk);
    
    if (digest !== 256'b0 || PASS_DONE !== 1'b0)
	    $fatal(1, "FAIL: reset outputs");

    $display("PASS: reset clear digest and PASS_DONE");
    
    // start new message: initalize accumulated hash
    
    n_rst	= 1'b1;
    INIT_HASH	= 1'b1;
    
    @(negedge clk);
    INIT_HASH	= 1'b0;
    
    //check for hash-state register through digest output
    if (digest !== EXPECTED_IV)
        $fatal(1, "FAIL: INIT_HASH did not initialize saved hash");

    //check compression working values (8)
    if ({dut.a, dut.b, dut.c, dut.d,
	 dut.e, dut.f, dut.g, dut.h} !== 256'b0)
	 $fatal(1, "FAIL: working registers changed before LOAD_BLOCK");
    
    $display("PASS: INIT_HASH initializes only the saved hash");

    //abc  = 3 bytes, padding includes 0x80 and 24bit message lenght
    padded_block	= {32'h61626380, 416'b0, 64'd24};
    LOAD_BLOCK		= 1'b1;

    @(negedge clk);
    LOAD_BLOCK = 1'b0;

    if (digest !== EXPECTED_IV)
	    $fatal(1, "FAIL: LOAD_BLOCK changed the saved hash");
    
    if ({dut.a, dut.b, dut.c, dut.d,
         dut.e, dut.f, dut.g, dut.h} !== EXPECTED_IV)
        $fatal(1, "FAIL: LOAD_BLOCK did not seed working registers");

    if (dut.round_index !== 6'd0)
	$fatal(1, "FAIL: LOAD_BLOCK did not reset round counter");

    $display("PASS: LOAD_BLOCK seeds a-h and preserves saved hash");

    ROUND_EN = 1'b1;

    //execute rounds 0-62: 63 rising edges
    
    repeat (63) @(negedge clk);

    // Round 63 is now selected, but has not executed yet
    if (PASS_DONE !== 1'b1)
	    $fatal(1, "FAIL: PASS_DONE not asserted for round 63");

    //allow the final round to execute
    @(negedge clk);
    ROUND_EN = 1'b0;

    //the saved hash waits for UPDATE_HASH
    if (digest !== EXPECTED_IV)
	    $fatal(1, "FAIL: saved hash changed during rounds");

    UPDATE_HASH = 1'b1;
    @(negedge clk);
    UPDATE_HASH = 1'b0;

    $display("abc digest: %064h", digest);

    if (digest !==
        256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad)
	$fatal(1, "FAIL: abc digest mismatch");

    $display("PASS: abc digest matches after separate INIT_HASH and LOAD_BLOCK");

    //test 2 blocks from 1 message
    
    INIT_HASH = 1'b1;
    @(negedge clk);
    INIT_HASH = 1'b0;

    if (digest !== EXPECTED_IV)
        $fatal(1, "FAIL: new message did not restart from IV");

    for (int block_num = 0; block_num < 2; block_num++) begin

        //before block 1: saved_hash contains IV
        //before block 2: it contains block A accumulated result
        saved_hash = digest;

        if (block_num == 0)
		padded_block = {64{8'h61}};
        else
		padded_block = {8'h80, 440'b0, 64'd512};

        LOAD_BLOCK = 1'b1;
        @(negedge clk);
        LOAD_BLOCK = 1'b0;

        //loading a block preserves the accumulated hash
        if (digest !== saved_hash)
           	 $fatal(1, "FAIL: block %0d load changed saved hash", block_num + 1);

        //working registers start from that accumulated hash
        if ({dut.a, dut.b, dut.c, dut.d,
             dut.e, dut.f, dut.g, dut.h} !== saved_hash)
	     $fatal(1, "FAIL: block %0d loaded incorrect a-h", block_num + 1);

        if (dut.round_index !== 6'd0)
		$fatal(1, "FAIL: block did not restart at round 0");

        $display("PASS: block %0d loads a-h from saved hash", block_num + 1);

        ROUND_EN = 1'b1;
        repeat (63) @(negedge clk);

        if (PASS_DONE !== 1'b1)
		$fatal(1, "FAIL: last-round indication missing");

        //execute round 63 before disabling rounds
        @(negedge clk);
        ROUND_EN = 1'b0;

        if (digest !== saved_hash)
            	$fatal(1, "FAIL: saved hash changed during rounds");

        //accmulate this blocks final working values
        UPDATE_HASH = 1'b1;
        @(negedge clk);
        UPDATE_HASH = 1'b0;

    end

    $display("64 a characters digest: %064h", digest);

    if (digest !==
        256'hffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb)
        $fatal(1, "FAIL: two-block digest mismatch");

    $display("PASS: two-block digest matches");


    $finish;
    
end

//clean

initial begin
	#10000;
	$fatal(1, "TIMEOUT");
end


endmodule       
