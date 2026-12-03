`timescale 1ns/1ps

module t03_round_fsm_tb;

	//testbench inputs
	logic clk = 1'b0;
	logic n_rst;
	logic START_HASH, BLOCK_VALID, BLOCK_LAST, PASS_DONE;
	
	//FSM outputs
	logic INIT_HASH, LOAD_BLOCK, ROUND_EN, UPDATE_HASH;
	logic BLOCK_READY, HASH_DONE;

	//device under test
	
	t03_round_fsm dut (
	.clk		(clk),
	.n_rst		(n_rst),
	.START_HASH	(START_HASH),
	.BLOCK_VALID	(BLOCK_VALID),
	.BLOCK_LAST	(BLOCK_LAST),
	.PASS_DONE	(PASS_DONE),
	.INIT_HASH	(INIT_HASH),
	.LOAD_BLOCK	(LOAD_BLOCK),
	.ROUND_EN	(ROUND_EN),
	.UPDATE_HASH	(UPDATE_HASH),
	.BLOCK_READY	(BLOCK_READY),
	.HASH_DONE	(HASH_DONE));

// 40 ns period = 25MHz
	
always #20 clk = ~clk;

//test

int checks = 0;

//bit order: INIT, LOAD, UPDATE, ROUND, READY, DONE
localparam logic [5:0] IDLE_OUTPUTS   = 6'b000000;
localparam logic [5:0] INIT_OUTPUTS   = 6'b100000;
localparam logic [5:0] WAIT_OUTPUTS   = 6'b000010;
localparam logic [5:0] ACCEPT_OUTPUTS = 6'b010010;
localparam logic [5:0] ROUND_OUTPUTS  = 6'b000100;
localparam logic [5:0] UPDATE_OUTPUTS = 6'b001000;
localparam logic [5:0] DONE_OUTPUTS   = 6'b000001;

task automatic check_controls(
	input logic [5:0] expected,
	input string test_name
);
	logic [5:0] actual;
	begin
		//let outputs settle after changing inputs
		#1;
		actual = {INIT_HASH, LOAD_BLOCK, UPDATE_HASH,
		          ROUND_EN, BLOCK_READY, HASH_DONE};

		if (actual !== expected) begin
			$display("FAIL: %s", test_name);
			$display("expected: %b", expected);
			$display("actual:   %b", actual);
			$fatal(1, "FSM test failed");
		end

		checks++;
		$display("PASS: %s", test_name);
	end
endtask

initial begin
	$dumpfile("t03_round_fsm.vcd");
	$dumpvars(0, t03_round_fsm_tb);

	//reset with requests low
	n_rst = 1'b0;
	START_HASH = 1'b0;
	BLOCK_VALID = 1'b0;
	BLOCK_LAST = 1'b0;
	PASS_DONE = 1'b0;

	check_controls(IDLE_OUTPUTS, "reset clears outputs");

	@(negedge clk);
	n_rst = 1'b1;

	@(negedge clk);
	check_controls(IDLE_OUTPUTS, "IDLE holds with no request");

	//start one message
	START_HASH = 1'b1;
	@(negedge clk);
	START_HASH = 1'b0;
	check_controls(INIT_OUTPUTS, "start enters INIT");

	@(negedge clk);
	check_controls(WAIT_OUTPUTS, "INIT ends, waiting for block");

	repeat (2) begin
		@(negedge clk);
		check_controls(WAIT_OUTPUTS, "LOAD waits without loading");
	end

	//first block, not the last
	BLOCK_LAST = 1'b0;
	BLOCK_VALID = 1'b1;
	check_controls(ACCEPT_OUTPUTS, "valid block enables load");

	@(negedge clk);
	BLOCK_VALID = 1'b0;

	//change marker after acceptance, saved marker must stay zero
	BLOCK_LAST = 1'b1;
	check_controls(ROUND_OUTPUTS, "first block enters ROUND");

	START_HASH = 1'b1;
	repeat (2) begin
		@(negedge clk);
		check_controls(ROUND_OUTPUTS, "ROUND ignores start and waits");
	end
	START_HASH = 1'b0;

	PASS_DONE = 1'b1;
	@(negedge clk);
	PASS_DONE = 1'b0;
	check_controls(UPDATE_OUTPUTS, "first block enters UPDATE");

	@(negedge clk);
	check_controls(WAIT_OUTPUTS, "nonfinal block returns to LOAD");

	//second block, last in this message
	BLOCK_LAST = 1'b1;
	BLOCK_VALID = 1'b1;
	check_controls(ACCEPT_OUTPUTS, "second block enables load");

	@(negedge clk);
	BLOCK_VALID = 1'b0;

	//saved marker must stay one this time
	BLOCK_LAST = 1'b0;
	check_controls(ROUND_OUTPUTS, "second block enters ROUND");

	@(negedge clk);
	check_controls(ROUND_OUTPUTS, "ROUND waits for PASS_DONE");

	PASS_DONE = 1'b1;
	@(negedge clk);
	PASS_DONE = 1'b0;
	check_controls(UPDATE_OUTPUTS, "last block updates before DONE");

	@(negedge clk);
	check_controls(DONE_OUTPUTS, "last block finishes message");

	@(negedge clk);
	check_controls(IDLE_OUTPUTS, "DONE lasts one cycle");

	//new message must initialize again
	START_HASH = 1'b1;
	@(negedge clk);
	START_HASH = 1'b0;
	check_controls(INIT_OUTPUTS, "new message enters INIT");

	@(negedge clk);
	check_controls(WAIT_OUTPUTS, "new message waits for block");

	BLOCK_VALID = 1'b1;
	BLOCK_LAST = 1'b1;
	@(negedge clk);
	BLOCK_VALID = 1'b0;
	check_controls(ROUND_OUTPUTS, "new message enters ROUND");

	//reset during processing, between clock edges
	#5;
	n_rst = 1'b0;
	START_HASH = 1'b1;
	BLOCK_VALID = 1'b1;
	PASS_DONE = 1'b1;
	check_controls(IDLE_OUTPUTS, "async reset stops processing");

	@(negedge clk);
	check_controls(IDLE_OUTPUTS, "reset overrides requests");

	START_HASH = 1'b0;
	BLOCK_VALID = 1'b0;
	BLOCK_LAST = 1'b0;
	PASS_DONE = 1'b0;
	n_rst = 1'b1;

	@(negedge clk);
	check_controls(IDLE_OUTPUTS, "reset release leaves FSM idle");

	$display("Completed %0d FSM checks", checks);
	$finish;
end

initial begin
  	#5000;
  	$fatal(1, "TIMEOUT: FSM test did not finish within 5 us");
end

endmodule


