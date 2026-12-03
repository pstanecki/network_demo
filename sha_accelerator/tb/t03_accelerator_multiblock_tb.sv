`timescale 1ns/1ps

module t03_accelerator_multiblock_tb;

logic clk = 1'b0;
logic n_rst;
logic START_HASH, BLOCK_VALID, BLOCK_LAST;
logic BLOCK_READY, DIGEST_VALID;
logic [511:0] padded_text;
logic [255:0] digest;
logic [255:0] saved_hash;

//SHA256 of 64 lowercase a characters
localparam logic [255:0] EXPECTED =
	256'hffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb;

t03_accelerator dut (
	.clk(clk),
	.n_rst(n_rst),
	.START_HASH(START_HASH),
	.BLOCK_VALID(BLOCK_VALID),
	.BLOCK_LAST(BLOCK_LAST),
	.padded_text(padded_text),
	.digest(digest),
	.BLOCK_READY(BLOCK_READY),
	.DIGEST_VALID(DIGEST_VALID)
);

always #20 clk = ~clk;

//hold block until accepted on a rising edge
task automatic send_block(
	input logic [511:0] block_data,
	input logic last
);
	begin
		@(negedge clk);
		padded_text = block_data;
		BLOCK_LAST = last;
		BLOCK_VALID = 1'b1;

		do begin
			@(posedge clk);
		end while (BLOCK_READY !== 1'b1);

		@(negedge clk);
		BLOCK_VALID = 1'b0;
		BLOCK_LAST = 1'b0;
		padded_text = '0;
	end
endtask

initial begin
	$dumpfile("t03_accelerator_multiblock.vcd");
	$dumpvars(0, t03_accelerator_multiblock_tb);

	n_rst = 1'b0;
	START_HASH = 1'b0;
	BLOCK_VALID = 1'b0;
	BLOCK_LAST = 1'b0;
	padded_text = '0;

	repeat (2) @(negedge clk);

	if (digest !== 256'b0 || DIGEST_VALID !== 1'b0)
		$fatal(1, "FAIL: reset outputs");

	$display("PASS: reset clears digest and valid");

	n_rst = 1'b1;
	@(negedge clk);

	//one start request for the entire message
	START_HASH = 1'b1;
	@(negedge clk);
	START_HASH = 1'b0;

	//first block: 64 message bytes, no padding yet
	send_block({64{8'h61}}, 1'b0);

	//wait for first block to finis. message is not done
	while (BLOCK_READY !== 1'b1) begin
		if (DIGEST_VALID !== 1'b0)
			$fatal(1, "FAIL: message completed before final block");

		@(negedge clk);
	end

	if (DIGEST_VALID !== 1'b0)
		$fatal(1, "FAIL: nonfinal block marked digest valid");

	$display("PASS: first block finishes without completing message");

	//delay the second block; accumulated hash must hold
	saved_hash = digest;

	repeat (3) begin
		@(negedge clk);

		if (BLOCK_READY !== 1'b1 || DIGEST_VALID !== 1'b0)
			$fatal(1, "FAIL: incorrect controls while waiting");

		if (digest !== saved_hash)
			$fatal(1, "FAIL: saved hash changed while waiting");
	end

	$display("PASS: saved hash holds while waiting for second block");

	//second block: padding and total message length of 512 bits
	send_block({8'h80, 440'b0, 64'd512}, 1'b1);

	wait (DIGEST_VALID === 1'b1);
	@(negedge clk);

	$display("Expected: %064h", EXPECTED);
	$display("Actual:   %064h", digest);

	if (digest !== EXPECTED)
		$fatal(1, "FAIL: two-block digest mismatch");

	$display("PASS: FSM-controlled two-block digest matches");

	//completed result is ok
	repeat (3) begin
		@(negedge clk);

		if (DIGEST_VALID !== 1'b1 || digest !== EXPECTED)
			$fatal(1, "FAIL: completed result did not hold");
	end

	$display("PASS: completed digest and valid stay high");
	$finish;
end

initial begin
	#10000;
	$fatal(1, "TIMEOUT: accelerator did not finish");
end

endmodule
