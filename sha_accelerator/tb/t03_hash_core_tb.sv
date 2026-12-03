`timescale 1ns/1ps

module t03_hash_core_tb;

logic clk = 1'b0;
logic n_rst, START_MESSAGE, DATA_VALID, DIGEST_READY;
logic MESSAGE_READY, DATA_READY, DIGEST_VALID;
logic [15:0] message_length;
logic [31:0] data_in;
logic [255:0] digest;

int checks = 0;

t03_hash_core dut (
	.clk(clk),
	.n_rst(n_rst),
	.START_MESSAGE(START_MESSAGE),
	.DIGEST_READY(DIGEST_READY),
	.message_length(message_length),
	.data_in(data_in),
	.DATA_VALID(DATA_VALID),
	.MESSAGE_READY(MESSAGE_READY),
	.DATA_READY(DATA_READY),
	.digest(digest),
	.DIGEST_VALID(DIGEST_VALID)
);

always #20 clk = ~clk;

//hold each word until accepted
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

//send a message and check its hash
task automatic hash_message(
	input string message,
	input logic [255:0] expected
);
	logic [31:0] word_data;
	begin
		@(negedge clk);
		if (MESSAGE_READY !== 1'b1)
			$fatal(1, "FAIL: preprocessing not ready");

		message_length = message.len();
		START_MESSAGE = 1'b1;
		@(negedge clk);
		START_MESSAGE = 1'b0;

		//allow INIT to clear the previous valid flag
		@(negedge clk);
		if (DIGEST_VALID !== 1'b0)
			$fatal(1, "FAIL: new message did not clear digest valid");

		for (int i = 0; i < message.len(); i += 4) begin
			word_data = 32'hffffffff;

			for (int b = 0; b < 4; b++) begin
				if (i + b < message.len())
					word_data[31 - 8*b -: 8] = message[i+b];
			end

			send_word(word_data);
		end

		// Preprocessing can become idle while the accelerator is still busy.
		wait (dut.pre_ready === 1'b1);
		@(negedge clk);
		if (MESSAGE_READY !== 1'b0 || DIGEST_VALID !== 1'b0)
			$fatal(1, "FAIL: core accepted another message while hashing");
		START_MESSAGE = 1'b1;
		@(negedge clk);
		START_MESSAGE = 1'b0;

		wait (DIGEST_VALID === 1'b1);
		@(negedge clk);

		if (digest !== expected) begin
			$display("Expected: %064h", expected);
			$display("Actual:   %064h", digest);
			$fatal(1, "FAIL: digest for %0d bytes", message.len());
		end

		repeat (2) begin
			@(negedge clk);
			if (DIGEST_VALID !== 1'b1 || digest !== expected || MESSAGE_READY !== 1'b0)
				$fatal(1, "FAIL: completed result changed");
		end
		DIGEST_READY = 1'b1;
		@(negedge clk);
		DIGEST_READY = 1'b0;
		if (DIGEST_VALID !== 1'b0 || MESSAGE_READY !== 1'b1)
			$fatal(1, "FAIL: digest handshake did not release core");

		checks++;
		$display("PASS: %0d-byte message matches expected hash",
		         message.len());
	end
endtask

initial begin
	n_rst = 1'b0;
	START_MESSAGE = 1'b0;
	DIGEST_READY = 1'b0;
	DATA_VALID = 1'b0;
	message_length = '0;
	data_in = '0;

	repeat (2) @(negedge clk);
	if (digest !== 256'b0 || DIGEST_VALID !== 1'b0)
		$fatal(1, "FAIL: reset outputs");
	n_rst = 1'b1;

	hash_message("abc",
		256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad);

	hash_message("",
		256'he3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855);

	//repeated lowercase a characters
	hash_message({55{"a"}},
		256'h9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318);

	hash_message({56{"a"}},
		256'hb35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a);

	hash_message({63{"a"}},
		256'h7d3e74a05d7db15bce4ad9ec0658ea98e3f06eeecf16b4c6fff2da457ddc2f34);

	hash_message({64{"a"}},
		256'hffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb);

	hash_message({65{"a"}},
		256'h635361c48bb9eab14198e76ea8ab7f1a41685d6ad62aa9146d301d4f17eb0ae0);

	hash_message({120{"a"}},
		256'h2f3d335432c70b580af0e8e1b3674a7c020d683aa5f73aaaedfdc55af904c21c);

	hash_message({128{"a"}},
		256'h6836cf13bac400e9105071cd6af47084dfacad4e5e302c94bfed24e013afb73e);

	//short message after several longer ones
	hash_message("abc",
		256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad);

	$display("PASS: %0d complete message hashes", checks);
	$finish;
end

initial begin
	#200000;
	$fatal(1, "TIMEOUT: message hash test did not finish");
end

endmodule
