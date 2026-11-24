module proj_forwardingUnit (

	output logic [1:0] 	fuFwdMuxA, 	//ALUsrcA
	// 00 ALUresult
	// 01 MEMresult
	// 10 SrcA
	// 11 PC

	output logic [1:0] 	fuFwdMuxB, 	//ALUsrcB
	// 00 ALUresult
	// 01 MEMresult
	// 10 SrcB
	// 11 Imm
	
	output logic [1:0] 	fuFwdMuxC, 	//Data Mem Data In
	// 00 RF Data Out 2
	// 01 ALUresult
	// 10 MEMresult
	// 11 DontCare
	
	output logic [1:0] 	fuFwdMuxD,	//Branch comparator In1
	// 00 ALUresult
	// 01 MEMresult
	// 10 rfDataOut1
	// 11 DontCare
	
	output logic [1:0] 	fuFwdMuxE,	//Branch comparator In2
	// 00 ALUresult
	// 01 MEMresult
	// 10 rfDataOut2
	// 11 DontCare
	
	output logic 		fuFwdMuxF,	//Pumping mux 1
	//0 Rf dataout1
	//1 MEM Result
	
	output logic 		fuFwdMuxG,	//Pumping Mux 2
	//0 Rf dataout2
	//1 MEM Result

	input logic 		fuAsel,
	input logic 		fuBsel,
	input logic 		fuRegWEnMem,
	input logic 		fuRegWEnWb,
	input logic [31:0] 	fuInstId,
	input logic [31:0] 	fuInstEx,
	input logic [31:0] 	fuInstMem,
	input logic [31:0] 	fuInstWb

);
	
	logic [4:0] rdWb, rdMem, rs1Ex, rs2Ex, rs1Id, rs2Id;
	logic [6:0] opCodeEx;
	
	assign opCodeEx = fuInstEx[6:0];		// current instruction being executed

	assign rdMem = fuInstMem[11:7];			// To forward from memory
	assign rdWb  = fuInstWb[11:7];			// To forward from write back
	assign rs1Ex = fuInstEx[19:15];
	assign rs2Ex = fuInstEx[24:20];

	assign rs1Id = fuInstId[19:15];			//For double pumping, compare rdMem with rs1 and 2 of decode instrudction
	assign rs2Id = fuInstId[24:20];

	always_comb
	begin

		//=============
		//ALU Src1 MUX
		//=============
		
		/* 
		opCodeEx != 7'b1100011
		added because in branch instructions ALU src 1 must be PC
		No forwaring required for ALU
		Must goto else block
		*/

		if ((rdMem == rs1Ex) && (rdMem != 5'b00000)  && fuRegWEnMem && opCodeEx != 7'b1100011)			
			fuFwdMuxA = 2'b00; 		//Mem Fwd
		else if ((rdWb == rs1Ex) && (rdWb != 5'b00000) && fuRegWEnWb && opCodeEx != 7'b1100011) 
			fuFwdMuxA = 2'b01;		//Wb Fwd
		else
			fuFwdMuxA = {1'b1, fuAsel};			//else use Asel from main controller
		
		//=============
		//ALU Src2 MUX
		//=============

		/* 
		opCodeEx != 7'b0010011
		added because for all I type instructions, Immediate must be selected as RS2 of ALU
		No forwaring of rs2 is required for ALU
		Must goto else block
		*/

		//jalr is also i type
		//lw is also i type
		//store and branch needs immediate

										//I type 						//jalr
		if ((rdMem == rs2Ex) && (rdMem != 5'b00000) && fuRegWEnMem && opCodeEx != 7'b0100011  && opCodeEx != 7'b1100011 && opCodeEx != 7'b0000011 && opCodeEx != 7'b0010011 && opCodeEx != 7'b1100111)
			fuFwdMuxB = 2'b00;	//Mem Fwd
		else if ((rdWb == rs2Ex) && (rdWb != 5'b00000) && fuRegWEnWb && opCodeEx != 7'b0100011  && opCodeEx != 7'b1100011  && opCodeEx != 7'b0000011 && opCodeEx != 7'b0010011 && opCodeEx != 7'b1100111) 
			fuFwdMuxB = 2'b01; 	//Wb Fwd
		else
			fuFwdMuxB = {1'b1, fuBsel}; 		//else use Bsel from main controller

		//==========
		//SW MUX
		//==========

		if ((rdMem == rs2Ex) && (rdMem != 5'b00000) && fuRegWEnMem) 
			fuFwdMuxC = 2'b01;		//Mem Fwd
		else if ((rdWb == rs2Ex) && (rdWb != 5'b00000) && fuRegWEnWb) 
			fuFwdMuxC = 2'b10;		//Wb Fwd
		else
			fuFwdMuxC = 2'b00;		//RF Data out 2

		//==========================
		//Branch comparator In1 MUX
		//==========================

		if ((rdMem == rs1Ex) && (rdMem != 5'b00000)  && fuRegWEnMem)
			fuFwdMuxD = 2'b00; 		//Mem Fwd
		else if ((rdWb == rs1Ex) && (rdWb != 5'b00000) && fuRegWEnWb) 
			fuFwdMuxD = 2'b01;		//Wb Fwd
		else
			fuFwdMuxD = 2'b10;		//rfDataout1

		//==========================
		//Branch comparator In2 MUX
		//==========================

		if ((rdMem == rs2Ex) && (rdMem != 5'b00000)  && fuRegWEnMem)
			fuFwdMuxE = 2'b00; 		//Mem Fwd
		else if ((rdWb == rs2Ex) && (rdWb != 5'b00000) && fuRegWEnWb) 
			fuFwdMuxE = 2'b01;		//Wb Fwd
		else
			fuFwdMuxE = 2'b10;		//rfDataout2

		//==========================
		//Double Pumping Mux 1
		//==========================

		if ((rdWb == rs1Id) && (rdWb != 5'b00000) && fuRegWEnWb) 
			fuFwdMuxF = 1'b1;		//Wb Fwd
		else			
			fuFwdMuxF = 1'b0;		//rfDataout1

		//==========================
		//Double Pumping Mux 2
		//==========================

		if ((rdWb == rs2Id) && (rdWb != 5'b00000) && fuRegWEnWb) 
			fuFwdMuxG = 1'b1;		//Wb Fwd
		else
			fuFwdMuxG = 1'b0;		//rfDataout2
	end

endmodule
