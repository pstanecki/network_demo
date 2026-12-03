// one padded block / operation
module t03_accelerator (
    input  logic         clk,
    input  logic         n_rst,
    input  logic         START_HASH,
    input  logic         BLOCK_VALID,
    input  logic	 BLOCK_LAST,
    input  logic [511:0] padded_text,

    output logic [255:0] digest,
    output logic         BLOCK_READY,
    output logic         DIGEST_VALID
);

logic INIT_HASH, LOAD_BLOCK, ROUND_EN, UPDATE_HASH;
logic PASS_DONE, HASH_DONE;

t03_round_fsm fsm (
	.clk         (clk),
	.n_rst       (n_rst),
	.START_HASH  (START_HASH),
	.BLOCK_VALID (BLOCK_VALID),
	.BLOCK_LAST  (BLOCK_LAST),
	.PASS_DONE   (PASS_DONE),
	.INIT_HASH   (INIT_HASH),
	.LOAD_BLOCK  (LOAD_BLOCK),
	.ROUND_EN    (ROUND_EN),
	.UPDATE_HASH (UPDATE_HASH),
	.BLOCK_READY (BLOCK_READY),
	.HASH_DONE   (HASH_DONE)
);

t03_hash_computation hc (
	.clk          (clk),
	.n_rst        (n_rst),
	.padded_block (padded_text),
	.INIT_HASH    (INIT_HASH),
	.LOAD_BLOCK   (LOAD_BLOCK),
        .ROUND_EN     (ROUND_EN),
        .UPDATE_HASH  (UPDATE_HASH),
	.PASS_DONE    (PASS_DONE),
	.digest       (digest)
);

// clears previous result when new operation is accepted
always_ff @(posedge clk or negedge n_rst) begin
	if (!n_rst)
		DIGEST_VALID <= 1'b0;
	else if (START_HASH)
		DIGEST_VALID <= 1'b0;
	else if (HASH_DONE)
		DIGEST_VALID <= 1'b1;

end

endmodule
