module t03_data_compression (
	input logic clk, n_rst,
	input logic [255:0] hash_init,
	input logic [31:0] k,
	input logic [31:0] w,
	input logic LOAD_INIT, ROUND_EN,
	output logic [31:0] a, b, c, d, 
			    e, f, g, h
	);

	logic [31:0] sigma1,
		     temp1, temp2,
		     ch, maj, sigma0; // SHA-256 algorithm variables
//RH. changed S0 to sigma0
	
	// packed struct for next/registered variables
	//
	// !!
	// might want to reorder depending on how hash_init enters
	// !!
	typedef struct packed {
		logic [31:0] a;
		logic [31:0] b;
		logic [31:0] c;
		logic [31:0] d;
		logic [31:0] e;
		logic [31:0] f;
		logic [31:0] g;
		logic [31:0] h;
	} variables;

	variables var_reg, var_next;

	// right rotate function for cleaner math
	function automatic logic [31:0] r_rot(
		input logic [31:0] x,
		input integer n
		);
		r_rot = (x >> n) | (x << (32 - n));
	endfunction

	
	// combinational math/logic for the next letter assignments
	always_comb begin
		sigma1 = r_rot(var_reg.e,  6) ^ 
			 r_rot(var_reg.e, 11) ^ 
			 r_rot(var_reg.e, 25);

		ch = (  var_reg.e  & var_reg.f) ^
		     ((~var_reg.e) & var_reg.g);

		temp1 = var_reg.h + sigma1 + ch + k + w;

		sigma0 = r_rot(var_reg.a,  2) ^
		         r_rot(var_reg.a, 13) ^
		         r_rot(var_reg.a, 22);

		maj = (var_reg.a & var_reg.b) ^
		      (var_reg.a & var_reg.c) ^
		      (var_reg.b & var_reg.c);

		temp2 = sigma0 + maj;	
	end
	
	// a-h next state logic assignments
	always_comb begin
		var_next.h = var_reg.g;
		var_next.g = var_reg.f;
		var_next.f = var_reg.e;
		var_next.e = var_reg.d + temp1;
		var_next.d = var_reg.c;
		var_next.c = var_reg.b;
		var_next.b = var_reg.a;
		var_next.a = temp1 + temp2;
	end
	
	// register at the end of the loop
	// initially, we load the hardcoded hash values,
	// afterwards, we use next state logic
	always_ff @(posedge clk, negedge n_rst) begin
		if (!n_rst) begin
			var_reg <= '0;
		end
		else if (LOAD_INIT) begin
			var_reg <= hash_init;
		end
		else if (ROUND_EN) begin
			var_reg <= var_next;
		end 
	//RH. removed hanging "end" here
	end

	// outputs
	assign a = var_reg.a;
	assign b = var_reg.b;
	assign c = var_reg.c;
	assign d = var_reg.d;
	assign e = var_reg.e;
	assign f = var_reg.f;
	assign g = var_reg.g;
	assign h = var_reg.h;

endmodule
