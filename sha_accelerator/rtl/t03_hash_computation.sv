module t03_hash_computation (
	input logic clk,
	input logic n_rst,
	input logic [511:0] padded_block,	
//	input logic LOAD_INIT, //1 block version: 2 variables bellow together
	input logic INIT_HASH, //once per message: initializes accunulated hash
	input logic LOAD_BLOCK, //once per block: prepare 64 round constants
	input logic ROUND_EN,
	input logic UPDATE_HASH,
	output logic PASS_DONE,
	output logic [255:0] digest
);

localparam logic [255:0] SHA256_IV = {
	32'h6a09e667,	//H0
	32'hbb67ae85,	//H1
	32'h3c6ef372,	//H2
	32'ha54ff53a,	//H3
	32'h510e527f,	//H4
	32'h9b05688c,	//H5
	32'h1f83d9ab,	//H6
	32'h5be0cd19	//H7
};

localparam logic [2047:0] SHA256_K = {
	32'h428a2f98, 32'h71374491, 32'hb5c0fbcf, 32'he9b5dba5,
    	32'h3956c25b, 32'h59f111f1, 32'h923f82a4, 32'hab1c5ed5,
    	32'hd807aa98, 32'h12835b01, 32'h243185be, 32'h550c7dc3,
    	32'h72be5d74, 32'h80deb1fe, 32'h9bdc06a7, 32'hc19bf174,
    	32'he49b69c1, 32'hefbe4786, 32'h0fc19dc6, 32'h240ca1cc,
    	32'h2de92c6f, 32'h4a7484aa, 32'h5cb0a9dc, 32'h76f988da,
    	32'h983e5152, 32'ha831c66d, 32'hb00327c8, 32'hbf597fc7,
    	32'hc6e00bf3, 32'hd5a79147, 32'h06ca6351, 32'h14292967,
    	32'h27b70a85, 32'h2e1b2138, 32'h4d2c6dfc, 32'h53380d13,
    	32'h650a7354, 32'h766a0abb, 32'h81c2c92e, 32'h92722c85,
    	32'ha2bfe8a1, 32'ha81a664b, 32'hc24b8b70, 32'hc76c51a3,
    	32'hd192e819, 32'hd6990624, 32'hf40e3585, 32'h106aa070,
    	32'h19a4c116, 32'h1e376c08, 32'h2748774c, 32'h34b0bcb5,
    	32'h391c0cb3, 32'h4ed8aa4a, 32'h5b9cca4f, 32'h682e6ff3,
    	32'h748f82ee, 32'h78a5636f, 32'h84c87814, 32'h8cc70208,
    	32'h90befffa, 32'ha4506ceb, 32'hbef9a3f7, 32'hc67178f2
};

logic [5:0] round_index;
logic [31:0] scheduler_w;
logic [31:0] selected_k;
logic [31:0] a, b, c, d, e, f, g , h;
logic [255:0] hash_state_reg;

//round counter and current round constant
always_ff @(posedge clk or negedge n_rst) begin
	if (!n_rst) begin
		round_index <= 6'd0;
		selected_k <= SHA256_K[2047 -: 32];
	end
	else if (LOAD_BLOCK) begin
		round_index <= 6'd0;
		selected_k <= SHA256_K[2047 -: 32];
	end
	else if (ROUND_EN && (round_index < 6'd63)) begin
		round_index <= round_index + 6'd1;
		selected_k <= SHA256_K[2047 - 32*(round_index + 6'd1) -: 32];
	end
end

//tell the external fsm that the current round is the last one
assign PASS_DONE = ROUND_EN && (round_index == 6'd63);

t03_message_scheduler u_message_scheduler (
	.clk		(clk),
	.n_rst		(n_rst),
	.LOAD_INIT	(LOAD_BLOCK),
	.ROUND_EN	(ROUND_EN),
	.padded_block	(padded_block),
	.w		(scheduler_w)
);

t03_data_compression u_data_compression (
	.clk		(clk),
	.n_rst		(n_rst),

	.hash_init	(hash_state_reg),
	.k		(selected_k),
	.w		(scheduler_w),

	.LOAD_INIT	(LOAD_BLOCK),
	.ROUND_EN	(ROUND_EN),

	.a		(a),
	.b		(b),
	.c		(c),
	.d		(d),
	.e		(e),
	.f		(f),
	.g		(g),
	.h		(h)
);

//preserve inital hash, and capture final hash

always_ff @(posedge clk or negedge n_rst) begin
	if (!n_rst) begin
		hash_state_reg <= '0;
	end
	else if (INIT_HASH) begin
		hash_state_reg <= SHA256_IV;
	end
	else if (UPDATE_HASH) begin
		hash_state_reg[255:224] <= hash_state_reg[255:224] + a;
		hash_state_reg[223:192] <= hash_state_reg[223:192] + b;
        	hash_state_reg[191:160] <= hash_state_reg[191:160] + c;
        	hash_state_reg[159:128] <= hash_state_reg[159:128] + d;
        	hash_state_reg[127:96]  <= hash_state_reg[127:96]  + e;
        	hash_state_reg[95:64]   <= hash_state_reg[95:64]   + f;
        	hash_state_reg[63:32]   <= hash_state_reg[63:32]   + g;
	        hash_state_reg[31:0]    <= hash_state_reg[31:0]    + h;
	end
end

assign digest = hash_state_reg;


endmodule
