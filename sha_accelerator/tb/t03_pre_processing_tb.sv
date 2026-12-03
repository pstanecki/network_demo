`timescale 1ns/1ps

module t03_pre_processing_tb;

logic clk = 1'b0;
logic n_rst;
logic START_MESSAGE, MESSAGE_READY;
logic [15:0] message_length;
logic [31:0] data_in;
logic DATA_VALID, DATA_READY;
logic [511:0] padded_text;
logic BLOCK_VALID, BLOCK_LAST, BLOCK_READY;

int checks = 0;

t03_pre_processing dut (
	.clk(clk),
	.n_rst(n_rst),
	.START_MESSAGE(START_MESSAGE),
	.message_length(message_length),
	.MESSAGE_READY(MESSAGE_READY),
	.data_in(data_in),
	.DATA_VALID(DATA_VALID),
	.DATA_READY(DATA_READY),
	.padded_text(padded_text),
	.BLOCK_VALID(BLOCK_VALID),
	.BLOCK_LAST(BLOCK_LAST),
	.BLOCK_READY(BLOCK_READY)
);

always #20 clk = ~clk;

//hold each input word until accepted
task automatic send_word(input logic [31:0] word_data);
	begin
		@(negedge clk);
		data_in = word_data;
		DATA_VALID = 1'b1;

		do begin
			@(posedge clk);
		end while (DATA_READY !== 1'b1);

		@(negedge clk);
		DATA_VALID = 1'b0;
	end
endtask

//check block, delay acceptance
task automatic check_block(
	input logic [511:0] expected,
	input logic last
);
	begin
		wait (BLOCK_VALID === 1'b1);
		@(negedge clk);

		repeat (3) begin
			if (BLOCK_VALID !== 1'b1 || padded_text !== expected ||
			    BLOCK_LAST !== last)
				$fatal(1, "FAIL: block or last flag, length=%0d",
				       message_length);

			if (DATA_READY !== 1'b0)
				$fatal(1, "FAIL: accepting data while holding block");

			@(negedge clk);
		end

		BLOCK_READY = 1'b1;
		@(negedge clk);
		BLOCK_READY = 1'b0;
		checks++;
	end
endtask

//message bytes follow sequence
task automatic test_message(input int length);
	int block_count;
	logic [31:0] word_data;
	logic [511:0] expected;

	begin
		@(negedge clk);
		if (MESSAGE_READY !== 1'b1)
			$fatal(1, "FAIL: not ready for a new message");

		message_length = length;
		START_MESSAGE = 1'b1;
		@(negedge clk);
		START_MESSAGE = 1'b0;

		block_count = (length + 72) / 64;

		//send input and receive output @ same time
		fork
			begin
				for (int i = 0; i < length; i += 4) begin
					word_data = 32'hffffffff;

					for (int b = 0; b < 4; b++) begin
						if (i + b < length)
							word_data[31 - 8*b -: 8] = (i + b) % 256;
					end

					send_word(word_data);
				end
			end

			begin
				for (int block_num = 0; block_num < block_count; block_num++) begin
					expected = '0;

					for (int b = 0; b < 64; b++) begin
						if (64*block_num + b < length)
							expected[511 - 8*b -: 8] = (64*block_num + b) % 256;
						else if (64*block_num + b == length)
							expected[511 - 8*b -: 8] = 8'h80;
					end

					if (block_num == block_count - 1)
						expected[63:0] = 64'd8 * length;

					check_block(expected, block_num == block_count - 1);
				end
			end
		join

		if (BLOCK_VALID !== 1'b0 || MESSAGE_READY !== 1'b1)
			$fatal(1, "FAIL: did not finish message cleanly");

		$display("PASS: %0d bytes, %0d padded blocks", length, block_count);
	end
endtask

initial begin
	n_rst = 1'b0;
	START_MESSAGE = 1'b0;
	message_length = '0;
	data_in = '0;
	DATA_VALID = 1'b0;
	BLOCK_READY = 1'b0;

	repeat (2) @(negedge clk);

	if ({MESSAGE_READY, DATA_READY, BLOCK_VALID} !== 3'b000)
		$fatal(1, "FAIL: reset handshakes");

	n_rst = 1'b1;

	test_message(0);
	test_message(1);
	test_message(2);
	test_message(3);
	test_message(4);
	test_message(55);
	test_message(56);
	test_message(63);
	test_message(64);
	test_message(65);
	test_message(119);
	test_message(120);
	test_message(128);
	test_message(55);

	$display("PASS: 14 messages, %0d blocks checked", checks);
	$finish;
end

initial begin
	#200000;
	$fatal(1, "TIMEOUT: preprocessing test did not finish");
end

endmodule
