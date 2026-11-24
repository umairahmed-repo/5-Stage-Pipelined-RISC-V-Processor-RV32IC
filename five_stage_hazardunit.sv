module proj_hazardDetUnit (

	output logic 		hdStall,
	output logic 		hdFlush,
	input  logic 		hdPcSel,
	input  logic [31:0] 	hdInstId,
	input  logic [31:0] 	hdInstEx

);

	logic [4:0] rdEx, rs1Id, rs2Id;
	logic [6:0] opCodeEx;

	assign opCodeEx = hdInstEx[6:0];
	assign rdEx  = hdInstEx[11:7];
	assign rs1Id = hdInstId[19:15];
	assign rs2Id = hdInstId[24:20];

	always_comb begin

		//nessary stall if lw instruction has a dependency in followind instruction
		if (((rdEx == rs1Id) || (rdEx == rs2Id)) && (rdEx != 5'b00000) && (opCodeEx == 7'b0000011)) 
			hdStall = 1'b1;
		else
			hdStall = 1'b0;

		//Flush in case of jump and if branch is taken
		if (hdPcSel) 
			hdFlush = 1'b1;
		else
			hdFlush = 1'b0;

	end

endmodule
