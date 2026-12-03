//replaces old "t03_top" block. 
//preprocessing + accelerator for synthesis


module t03_hash_core (
	input logic clk,
	input logic n_rst,
	input logic START_MESSAGE,
	input logic [15:0] message_length,
	input logic [31:0] data_in,
	input logic DATA_VALID,
	input logic DIGEST_READY,

	output logic MESSAGE_READY,
	output logic DATA_READY,
	output logic [255:0] digest,
	output logic DIGEST_VALID
);

logic [511:0] padded_text;
logic BLOCK_VALID, BLOCK_READY, BLOCK_LAST;
logic pre_ready, busy, accelerator_digest_valid;
wire accept_message = START_MESSAGE && MESSAGE_READY;

assign MESSAGE_READY = n_rst && pre_ready && !busy;
assign DIGEST_VALID = busy && accelerator_digest_valid;

always_ff @(posedge clk or negedge n_rst) begin
	if (!n_rst)
		busy <= 1'b0;
	else if (accept_message)
		busy <= 1'b1;
	else if (DIGEST_VALID && DIGEST_READY)
		busy <= 1'b0;
end

//preprocessing sends padded blocks to the accelerator
t03_pre_processing pre (
	.clk(clk),
	.n_rst(n_rst),
	.START_MESSAGE(accept_message),
	.message_length(message_length),
	.MESSAGE_READY(pre_ready),
	.data_in(data_in),
	.DATA_VALID(DATA_VALID),
	.DATA_READY(DATA_READY),
	.padded_text(padded_text),
	.BLOCK_VALID(BLOCK_VALID),
	.BLOCK_LAST(BLOCK_LAST),
	.BLOCK_READY(BLOCK_READY)
);

t03_accelerator acc (
	.clk(clk),
	.n_rst(n_rst),
	.START_HASH(accept_message),
	.BLOCK_VALID(BLOCK_VALID),
	.BLOCK_LAST(BLOCK_LAST),
	.padded_text(padded_text),
	.BLOCK_READY(BLOCK_READY),
	.digest(digest),
	.DIGEST_VALID(accelerator_digest_valid)
);

endmodule
